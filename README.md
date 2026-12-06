# proc-guard

`proc-guard` is a lightweight Python 3 daemon for Ubuntu 24.04+ that protects a Linux host or VM from runaway processes consuming excessive CPU and memory.

It was designed for servers where the offender is not known in advance. A workload may be ClickHouse, Java, Node.js/Next.js, PHP, Python, a Dockerized application, or another process. `proc-guard` watches processes directly through `/proc` and can take action when configured thresholds are sustained.

> **Safety first:** the default configuration uses `DRY_RUN=true`. Keep dry-run enabled until you have reviewed logs under your real workload. Automatic process termination can interrupt applications and cause data loss if thresholds are configured poorly.

## What it does

`proc-guard` has two independent protection paths:

1. **Normal CPU + RAM rule** - a process must exceed both the configured CPU and memory thresholds for several consecutive samples.
2. **Emergency low-memory rule** - when the whole machine is close to running out of available RAM, CPU no longer matters; the largest eligible memory consumer by PSS when available, otherwise RSS can be acted on.

Independent resource reporting ranks CPU and RAM consumers separately, even when no protection rule is triggered. It includes readable processes excluded from termination.

Additional protections include:

- consecutive-sample checks to ignore short spikes;
- separate normal and emergency minimum process ages;
- built-in protections for SSH, systemd, networking, container runtimes, and the guard ancestry; optional cgroup protections and allowlist;
- Linux PID file descriptors (pidfds) with identity and protection rechecks;
- SIGTERM followed by SIGKILL escalation when `ACTION="terminate"`;
- independent emergency cooldown and a normal cooldown after any action;
- best-effort Docker/container identification in action logs;
- dedicated file logging plus stderr (captured by journald under systemd);
- a single-instance lock;
- systemd integration and OOM protection for the guard itself;
- a safe dry-run smoke test and regression tests (real signals only target test-owned child processes).

## Default policy

The packaged defaults are intentionally conservative:

```ini
CPU_LIMIT_PCT=150
MEM_LIMIT_PCT=15
RSS_LIMIT_MB=0
SAMPLE_INTERVAL=5
CONSECUTIVE_LIMIT=4
MIN_AGE_SECONDS=60

REPORT_INTERVAL_SECONDS=60
REPORT_TOP_N=5
REPORT_CPU_PCT=80
REPORT_RSS_MB=1024

ACTION="terminate"
GRACE_SECONDS=5

EMERGENCY_MEM_AVAILABLE_PCT=7
EMERGENCY_CONSECUTIVE=2
EMERGENCY_PROCESS_RSS_MB=512
EMERGENCY_MIN_AGE_SECONDS=0
EMERGENCY_FALLBACK_RSS_MB=0
EMERGENCY_ACTION="terminate"
EMERGENCY_GRACE_SECONDS=2

ACTION_COOLDOWN_SECONDS=30
EMERGENCY_COOLDOWN_SECONDS=5
DRY_RUN=true
```

Under the normal rule, a process must use at least about **150% CPU** (roughly 1.5 CPU cores) and at least **15% of total RAM** for four consecutive 5-second samples (about 20 seconds).

Under the emergency rule, when `MemAvailable` is at or below 7% for two samples, `proc-guard` can select the eligible process using at least 512 MiB RSS with the largest PSS (RSS when PSS is unavailable). CPU usage is intentionally ignored in emergency mode because memory exhaustion can make SSH, systemd, networking, journald, and the QEMU guest agent unresponsive even when the offender is not CPU-bound.

## CPU percentage semantics

CPU usage follows `top`-style per-process semantics:

- `100%` ~= one fully busy CPU core
- `200%` ~= two fully busy CPU cores
- `400%` ~= four fully busy CPU cores

A multithreaded process can therefore exceed 100%. CPU usage is computed from process tick deltas divided by elapsed monotonic time and the kernel clock tick rate, without depending on `nproc` or aggregate `/proc/stat` values.

## Docker support

Processes inside Docker containers are still normal Linux processes on the host/VM and appear under `/proc`. `proc-guard` can detect and signal those processes.

When possible, action logs include the Docker/container ID and container name. Container identification is best-effort and informational. `proc-guard` signals the selected Linux PID; it does not call `docker stop`.

If a container has a restart policy such as `always` or `unless-stopped`, Docker may restart the application after its process exits. Separate normal and emergency cooldowns help prevent rapid repeated actions.

## Requirements

Designed for Ubuntu 24.04+ with:

- Python 3.10+ (standard library only; Ubuntu 24.04 provides Python 3.12)
- Bash and standard core utilities for installation and testing
- systemd and Linux `/proc`
- Linux pidfd support for real actions (available on Ubuntu 24.04 kernels); no unsafe numeric-PID fallback
- Docker CLI at `/usr/bin/docker` (optional; lookup is limited to two seconds)

Real actions require adequate privileges to inspect and signal selected tasks. Unreadable or inconsistent process snapshots are skipped. Run on the host/VM, not inside an arbitrary constrained container.

## Repository layout

```text
proc-guard/
├── bin/proc-guard
├── config/proc-guard.conf
├── systemd/proc-guard.service
├── logrotate/proc-guard
├── scripts/install.sh
├── scripts/uninstall.sh
├── scripts/smoke-test.sh
├── tests/test_proc_guard.py
├── docs/CONFIGURATION.md
├── docs/TROUBLESHOOTING.md
├── .github/workflows/ci.yml
├── LICENSE
├── CHANGELOG.md
├── CONTRIBUTING.md
├── SECURITY.md
└── README.md
```

## Installation

Clone the repository and run the installer:

```bash
sudo ./scripts/install.sh
```

The installer places:

```text
/usr/local/sbin/proc-guard
/etc/proc-guard.conf
/etc/systemd/system/proc-guard.service
/etc/logrotate.d/proc-guard
/var/log/proc-guard.log (created on first start)
```

If `/etc/proc-guard.conf` already exists, the installer preserves it. Use `--force-config` only when you intentionally want to replace the existing config; the installer creates a private backup first. Configuration is checked before the engine is replaced. If the service is already running, restart it after reviewing the configuration, or explicitly use `--enable-now` to restart it.

You can install and immediately enable/start the service with (check that your existing configuration still has `DRY_RUN=true` first):

```bash
sudo ./scripts/install.sh --enable-now
```

## Recommended first start: manual test

Before using systemd, validate syntax and configuration:

```bash
sudo /usr/local/sbin/proc-guard --check-config
```

Run it in the foreground:

```bash
sudo /usr/local/sbin/proc-guard
```

A successful startup prints a line similar to:

```text
2026-12-07 12:00:00 [INFO] Started version=1.0.2 cpu_limit=150% mem_limit=15% ... dry_run=true
```

In another terminal:

```bash
pgrep -a -f '/usr/local/sbin/proc-guard'
sudo tail -f /var/log/proc-guard.log
```

Stop the foreground process with `Ctrl+C` before starting the systemd service. The daemon uses a lock file and intentionally refuses to run two copies at the same time.

## Safe functional smoke test

The repository contains an isolated dry-run test. It does **not** modify `/etc/proc-guard.conf` or allow the monitor to signal any process. The test script cleans up its own CPU burner afterward.

```bash
./scripts/smoke-test.sh
```

Expected result:

```text
PASS: independent CPU and RAM resource reports generated.
PASS: proc-guard detected PID ... and reached the DRY-RUN action path.
```

The test temporarily runs a `yes` process, uses an isolated temporary config/log/lock, and verifies that the guard generates resource reports and reaches the `DRY-RUN reason=cpu+ram` path.

Run `make test` for the configuration and policy regression suite, including real pidfd actions against explicitly created test children. No full-host real-action mode is used in tests.

## Start with systemd

After the manual test:

```bash
sudo systemctl daemon-reload
sudo systemctl start proc-guard.service
sudo systemctl status proc-guard.service --no-pager -l
```

Verify the process and logs:

```bash
pgrep -a -f '/usr/local/sbin/proc-guard'
sudo tail -n 50 /var/log/proc-guard.log
sudo journalctl -u proc-guard.service -n 50 --no-pager
```

When satisfied, enable it at boot:

```bash
sudo systemctl enable proc-guard.service
```

## Automatic CPU and RAM reports (1.0.2+)

By default, the first report appears after a CPU baseline has been collected (two successful scans), then approximately every 60 seconds. Each report includes host available memory, counts of readable processes meeting independent reporting thresholds, and up to five processes ranked by sampled CPU and five by resident RAM. CPU usage uses the most recent sample interval, not a lifetime average. RAM is RSS, which can include shared memory. Processes without a valid CPU baseline can still appear in the RAM list with `cpu=n/a`. Unreadable processes and kernel threads are omitted. A process may appear in both lists.

```bash
sudo tail -f /var/log/proc-guard.log | grep --line-buffered -E 'RESOURCE SUMMARY|TOP CPU|TOP RAM'
```

The default reporting flags are CPU >= 80% of one logical core and RSS >= 1024 MiB. `high_cpu` and `high_ram` are independent; `action_excluded=true` means the process is outside the current action scope or exempt at that sample. The flags and rankings do not trigger signals, and do not change either protection rule. The report counts include all readable matching processes, even when only the top N are printed. Set `REPORT_TOP_N` up to 50 to expand the lists.

Existing 1.0.1 configurations automatically receive the new defaults after installation and restart; the installer preserves the file. To customize, add or edit these keys once in `/etc/proc-guard.conf`, validate, and restart the service:

```ini
REPORT_INTERVAL_SECONDS=60
REPORT_TOP_N=5
REPORT_CPU_PCT=80
REPORT_RSS_MB=1024
```

Set `REPORT_INTERVAL_SECONDS=0` to disable reports; set either reporting threshold to zero to disable just that flag. To retain monitoring without signals, keep `DRY_RUN=true`.

## Dry-run logs

With `DRY_RUN=true`, no process is signaled. Example:

```text
Normal violation 1/4 pid=1234 uid=1000 comm=java cpu=220.10% mem=18.42% rss=11800MB age=900s
Normal violation 4/4 pid=1234 uid=1000 comm=java cpu=233.70% mem=18.80% rss=12040MB age=915s
DRY-RUN reason=cpu+ram action=terminate pid=1234 uid=1000 comm=java container=host cpu=233.70% mem=18.80% rss=12040MB
```

An emergency event looks like:

```text
SYSTEM MEMORY PRESSURE strikes=2/2 MemAvailable=6.40% candidate_pid=4321 candidate_comm=clickhouse-serv candidate_rss=18400MB
DRY-RUN reason=low-memory action=terminate pid=4321 ...
```

## Enabling real actions

Only after reviewing real dry-run logs should you edit:

```bash
sudo editor /etc/proc-guard.conf
```

and change:

```ini
DRY_RUN=false
```

Then restart:

```bash
sudo systemctl restart proc-guard.service
sudo systemctl status proc-guard.service --no-pager
sudo tail -f /var/log/proc-guard.log
```

With `ACTION="terminate"`, the guard sends SIGTERM first and waits for the configured grace period. If the exact same process is still alive, it escalates to SIGKILL. Signals are sent through a pidfd, not a numeric PID, and identity and exemptions are checked before each signal. Protection checks cannot be made atomic with a concurrent `exec` or cgroup change; use a narrow cgroup allowlist for real actions.

## Protected processes

Core process names (including the truncated `systemd-journal`, `systemd-resolve`, and `systemd-network`) and executable basenames are protected by built-in rules in `bin/proc-guard`. Critical service cgroups, PID 1, the guard and its ancestors are also protected. The list is a safety net, not an exhaustive inventory of essential services.

Add your own protection with `EXEMPT_COMM_REGEX` and `EXEMPT_CGROUP_REGEX`. For real actions, prefer restricting candidates to known application cgroups with `TARGET_CGROUP_REGEX`, for example:

```ini
TARGET_CGROUP_REGEX='/my-workload\.service(?:/|$)'
```

Inspect actual cgroup paths before using an allowlist:

```bash
cat /proc/PID/cgroup
ps -eo pid,comm,args
```

Linux `/proc/PID/comm` is limited to 15 bytes. For example, `clickhouse-server` may appear as `clickhouse-serv`. A process can change its name; do not rely on process names as security identities. Built-in and user exemptions are additive, even if an older config provides a shorter exemption list.

## Emergency mode considerations

`EMERGENCY_MEM_AVAILABLE_PCT=7` is intended as a last-resort safety net before a full OOM storm. It can act even if the selected process has low CPU usage.

Set this value to `0` to disable emergency mode:

```ini
EMERGENCY_MEM_AVAILABLE_PCT=0
```

Confirmed emergency pressure takes priority over normal actions, even if the emergency cooldown is active or no candidate qualifies. The threshold comparison uses the exact ratio, not rounded percentages. Newly started processes can qualify using `EMERGENCY_MIN_AGE_SECONDS` (default `0`).

The emergency rule first considers eligible processes using at least `EMERGENCY_PROCESS_RSS_MB` MiB of RSS. If no such process exists, an optional `EMERGENCY_FALLBACK_RSS_MB` lower floor can be configured (disabled by default). PSS, when available for all candidates, helps reduce distortion from shared pages, but neither RSS nor PSS guarantees the amount of memory reclaimed. If no candidate qualifies, the guard logs the condition and does not lower the threshold automatically.

Use cgroup resource limits for aggregate workloads: proc-guard still selects **individual processes**, not whole cgroups. It does not replace the kernel OOM killer, systemd-oomd, or a cgroup-aware policy. Avoid real-action testing on a production host.

## Why not rely only on CPU + RAM together?

A memory-heavy process can exhaust the VM while CPU remains modest. If the guard required high CPU in that situation, it could fail to act before the kernel OOM killer starts terminating random services. The emergency rule exists specifically to preserve host manageability during severe memory pressure.

## Recommended complementary controls

`proc-guard` is a last-resort host safety mechanism, not a replacement for workload limits. Where possible, also use:

- Docker `--memory`, `--memory-swap`, and `--cpus` limits;
- systemd `MemoryHigh=`, `MemoryMax=`, and `CPUQuota=` for services;
- JVM `-Xmx` limits;
- ClickHouse memory/query limits;
- adequate host swap for short memory spikes;
- monitoring and alerting.

## Configuration reference

See [docs/CONFIGURATION.md](docs/CONFIGURATION.md).

## Troubleshooting

See [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

## Uninstall

Preserve the configuration and log:

```bash
sudo ./scripts/uninstall.sh
```

Remove everything including configuration and log:

```bash
sudo ./scripts/uninstall.sh --purge
```

## Security model

The service runs as root because signaling processes owned by arbitrary users requires elevated privileges. The systemd unit applies basic hardening while retaining access to `/proc`, `/run`, `/var/log`, and process signaling.

Configuration is parsed as literal key/value data and never executed. When running as root, config files must be root-owned regular files and may not be writable by group/other users; final-component symlinks are rejected. The installer sets it to `root:root` mode `0640`. Keep the installation, configuration, and runtime paths inside trusted directories.

## Upgrading from 1.0.0

The command name and main numeric settings remain compatible. The engine now uses Python rather than Bash. `--check-config` rejects missing files, unsupported keys, duplicate keys, invalid values, and shell expressions for numeric/boolean/action settings. Regex syntax is Python rather than Bash POSIX ERE; the old packaged regex works, but custom POSIX character classes must be migrated. `ACTION=stop` and `EMERGENCY_ACTION=stop` are rejected because SIGSTOP retains RAM and can leave processes frozen indefinitely. Use `terminate` or `kill`. Review new emergency age/cooldown options and keep dry-run enabled before restarting an upgraded service.

See [SECURITY.md](SECURITY.md) for vulnerability reporting guidance.

## License

MIT License. See [LICENSE](LICENSE).

## Publishing on GitHub

See [docs/GITHUB_SETUP.md](docs/GITHUB_SETUP.md) for suggested repository metadata, first-push commands, GitHub settings, and release tagging.
