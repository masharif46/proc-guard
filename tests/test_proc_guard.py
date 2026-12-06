"""Regression tests; real signal tests only target this test's own children."""
import dataclasses
import importlib.machinery
import importlib.util
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / "bin" / "proc-guard"
loader = importlib.machinery.SourceFileLoader("proc_guard", str(BIN))
spec = importlib.util.spec_from_loader(loader.name, loader)
pg = importlib.util.module_from_spec(spec)
sys.modules[loader.name] = pg
loader.exec_module(pg)


def process(pid=500000, **kwargs):
    props = dict(pid=pid, start=123, inode=456, ticks=100, timestamp_ns=1_000_000_000,
                 age=120, rss_kb=1024 * 600, uid=1000, comm="workload", exe="workload",
                 cgroup="0::/apps/workload.service", ppid=1)
    props.update(kwargs)
    return pg.Process(**props)


class ConfigurationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / "config"

    def write(self, text):
        self.path.write_text(text)
        self.path.chmod(0o600)

    def cli(self):
        return subprocess.run([str(BIN), "--check-config", "--config", str(self.path)], capture_output=True, text=True)

    def test_missing(self):
        self.assertNotEqual(self.cli().returncode, 0)

    def test_decimal_and_quotes(self):
        self.write('MEM_LIMIT_PCT=08\nCPU_LIMIT_PCT=010\nACTION="terminate" # comment\nEXEMPT_COMM_REGEX=\'^foo$\'\n')
        c = pg.load_config(self.path)
        self.assertEqual(c["MEM_LIMIT_PCT"], 8)
        self.assertEqual(c["CPU_LIMIT_PCT"], 10)
        self.assertEqual(self.cli().returncode, 0)

    def test_invalid_values(self):
        for text in ("not shell syntax\n", "MEM_LIMIT_PCT=101\n", "MEM_LIMIT_PCT=999999999999999999\n",
                     "SAMPLE_INTERVAL=0\n", "DRY_RUN=yes\n", "ACTION=stop\n", "EMERGENCY_ACTION=stop\n",
                     "CPU_LIMIT_PCT=1\nCPU_LIMIT_PCT=2\n", "UNKNOWN=1\n", "EXEMPT_COMM_REGEX='['\n",
                     "EXEMPT_COMM_REGEX='[[:digit:]]'\n", "DRY_RUN='true\n", "EMERGENCY_FALLBACK_RSS_MB=512\n"):
            with self.subTest(text=text):
                self.write(text)
                self.assertNotEqual(self.cli().returncode, 0)

    def test_never_executes_config(self):
        marker = Path(self.temp.name) / "executed"
        self.write(f"DRY_RUN=$(touch {marker})\n")
        self.assertNotEqual(self.cli().returncode, 0)
        self.assertFalse(marker.exists())

    def test_unsafe_file(self):
        self.write("DRY_RUN=true\n")
        self.path.chmod(0o666)
        self.assertNotEqual(self.cli().returncode, 0)
        self.path.chmod(0o600)
        if os.geteuid() == 0:
            os.chown(self.path, 65534, 65534)
            self.assertNotEqual(self.cli().returncode, 0)

    def test_symlink_and_fifo(self):
        target = self.path.with_name("target")
        target.write_text("DRY_RUN=true\n")
        self.path.symlink_to(target)
        self.assertNotEqual(self.cli().returncode, 0)
        self.path.unlink()
        os.mkfifo(self.path, 0o600)
        self.assertNotEqual(self.cli().returncode, 0)


class PolicyTests(unittest.TestCase):
    def guard(self, **overrides):
        return pg.Guard(dict(pg.DEFAULTS, **overrides))

    def test_core_names_and_cgroup(self):
        guard = self.guard(EXEMPT_COMM_REGEX="^other$")
        for comm in ("systemd-journal", "systemd-resolve", "systemd-network", "containerd-shim", "qemu-ga"):
            self.assertTrue(guard.exempt(process(comm=comm)))
        self.assertTrue(guard.exempt(process(exe="systemd-journald")))
        self.assertTrue(guard.exempt(process(cgroup="0::/system.slice/ssh.service")))
        self.assertTrue(guard.exempt(process(pid=1)))
        self.assertTrue(guard.exempt(process(pid=os.getpid())))
        self.assertFalse(guard.exempt(process()))

    def test_cgroup_scope(self):
        guard = self.guard(TARGET_CGROUP_REGEX=r"/apps/", EXEMPT_CGROUP_REGEX=r"/protected/")
        self.assertFalse(guard.exempt(process()))
        self.assertTrue(guard.exempt(process(cgroup="0::/other/")))
        self.assertTrue(guard.exempt(process(cgroup="0::/apps/protected/")))

    def test_cpu_elapsed_not_nproc(self):
        p = process()
        q = dataclasses.replace(p, ticks=p.ticks + 2 * pg.CLK_TCK, timestamp_ns=p.timestamp_ns + 1_000_000_000)
        self.assertEqual(pg.cpu_percent(p, q), 200.0)
        self.assertIsNone(pg.cpu_percent(p, dataclasses.replace(q, start=124)))
        self.assertIsNone(pg.cpu_percent(p, dataclasses.replace(q, inode=999)))

    def test_pressure_boundary(self):
        self.assertTrue(pg.low_memory(10000, 700, 7))
        self.assertFalse(pg.low_memory(10000, 701, 7))
        self.assertFalse(pg.low_memory(10000, 799, 7))
        self.assertFalse(pg.low_memory(10000, 0, 0))

    def test_priority_and_new_process(self):
        guard = self.guard(CONSECUTIVE_LIMIT=1, EMERGENCY_CONSECUTIVE=1, MIN_AGE_SECONDS=60, CPU_LIMIT_PCT=50, MEM_LIMIT_PCT=0)
        p = process()
        guard.sample([p], 10_000_000, 9_000_000)
        q = dataclasses.replace(p, ticks=p.ticks + pg.CLK_TCK, timestamp_ns=p.timestamp_ns + 1_000_000_000)
        new = process(pid=500001, age=1, rss_kb=1024 * 700)
        with patch.object(guard, "take_action", return_value=True) as action, patch.object(pg, "pss_kb", return_value=None):
            guard.sample([q, new], 10_000_000, 600_000)
        action.assert_called_once()
        self.assertTrue(action.call_args.args[1])
        self.assertEqual(action.call_args.args[0].process.pid, new.pid)

    def test_cooldowns_independent(self):
        guard = self.guard()
        guard.last_action = 100
        self.assertTrue(guard.cooldown_active(False, 101))
        self.assertFalse(guard.cooldown_active(True, 101))
        guard.last_emergency = 100
        self.assertTrue(guard.cooldown_active(True, 104))
        self.assertFalse(guard.cooldown_active(True, 105))

    def test_fallback_and_pss(self):
        small = pg.Candidate(process(rss_kb=1024 * 100), 0, 1)
        self.assertIsNone(self.guard().emergency_candidate([small]))
        self.assertEqual(self.guard(EMERGENCY_FALLBACK_RSS_MB=64).emergency_candidate([small]), small)
        big = pg.Candidate(process(pid=500001, rss_kb=1024 * 800), 0, 2)
        other = pg.Candidate(process(pid=500002, rss_kb=1024 * 700), 0, 2)
        with patch.object(pg, "pss_kb", side_effect=[1000, 2000]):
            self.assertEqual(self.guard().emergency_candidate([big, other]), other)
        with patch.object(pg, "pss_kb", side_effect=[1000, None]):
            self.assertEqual(self.guard().emergency_candidate([big, other]), big)

    def test_strikes_reset_on_missing_sample(self):
        guard = self.guard(CONSECUTIVE_LIMIT=2, CPU_LIMIT_PCT=0, MEM_LIMIT_PCT=0)
        p = process()
        guard.sample([p], 10_000_000, 9_000_000)
        q = dataclasses.replace(p, timestamp_ns=p.timestamp_ns + 1_000_000_000)
        guard.sample([q], 10_000_000, 9_000_000)
        self.assertEqual(guard.strikes[p.identity], 1)
        guard.sample([], 10_000_000, 9_000_000)
        self.assertEqual(guard.strikes, {})
        guard.sample([q], 10_000_000, 9_000_000)
        self.assertEqual(guard.strikes, {})

    def test_docker_timeout(self):
        p = process(cgroup="0::/docker-" + "a" * 64 + ".scope")
        with patch.object(pg.subprocess, "run", side_effect=subprocess.TimeoutExpired("docker", 2)) as run:
            self.assertEqual(pg.container_info(p), "container:aaaaaaaaaaaa")
            self.assertEqual(run.call_args.kwargs["timeout"], 2)


class SignalTests(unittest.TestCase):
    def setUp(self):
        try:
            pg.verify_pidfd()
        except (pg.ConfigError, OSError) as exc:
            self.skipTest(f"pidfd not available: {exc}")

    def child(self, ignore_term=False):
        code = ("import signal,time; signal.signal(signal.SIGTERM, signal.SIG_IGN); " if ignore_term else "import time; ") + "print('ready', flush=True); time.sleep(60)"
        child = subprocess.Popen([sys.executable, "-c", code], stdout=subprocess.PIPE, text=True)
        self.addCleanup(self.cleanup_child, child)
        self.assertEqual(child.stdout.readline().strip(), "ready")
        p = pg.read_process(child.pid)
        self.assertIsNotNone(p)
        return child, p

    @staticmethod
    def cleanup_child(child):
        if child.poll() is None:
            child.kill()
        child.wait(timeout=5)
        child.stdout.close()

    def test_dry_run_does_not_signal(self):
        child, p = self.child()
        guard = pg.Guard(pg.DEFAULTS.copy())
        self.assertTrue(guard.take_action(pg.Candidate(p, 100, 1), False))
        self.assertIsNone(child.poll())

    def test_reused_identity_is_rejected(self):
        child, p = self.child()
        guard = pg.Guard(dict(pg.DEFAULTS, DRY_RUN=False))
        self.assertFalse(guard.take_action(pg.Candidate(dataclasses.replace(p, start=p.start + 1), 100, 1), False))
        self.assertIsNone(child.poll())

    def test_real_term(self):
        child, p = self.child()
        guard = pg.Guard(dict(pg.DEFAULTS, DRY_RUN=False, GRACE_SECONDS=1))
        self.assertTrue(guard.take_action(pg.Candidate(p, 100, 1), False))
        self.assertEqual(child.wait(timeout=5), -signal.SIGTERM)

    def test_real_escalation(self):
        child, p = self.child(ignore_term=True)
        guard = pg.Guard(dict(pg.DEFAULTS, DRY_RUN=False, GRACE_SECONDS=1))
        self.assertTrue(guard.take_action(pg.Candidate(p, 100, 1), False))
        self.assertEqual(child.wait(timeout=5), -signal.SIGKILL)

    def test_real_kill(self):
        child, p = self.child()
        guard = pg.Guard(dict(pg.DEFAULTS, DRY_RUN=False, ACTION="kill"))
        self.assertTrue(guard.take_action(pg.Candidate(p, 100, 1), False))
        self.assertEqual(child.wait(timeout=5), -signal.SIGKILL)

    def test_escalation_rechecks_exemption(self):
        child, p = self.child(ignore_term=True)
        guard = pg.Guard(dict(pg.DEFAULTS, DRY_RUN=False, GRACE_SECONDS=0))
        with patch.object(guard, "same_eligible", side_effect=[True, True, False]):
            self.assertTrue(guard.take_action(pg.Candidate(p, 100, 1), False))
        self.assertIsNone(child.poll())


if __name__ == "__main__":
    unittest.main()
