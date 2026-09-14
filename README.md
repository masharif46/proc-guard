# proc-guard

`proc-guard` is a lightweight Bash daemon for Ubuntu 24.04+ that protects a Linux host or VM from runaway processes consuming excessive CPU and memory.

It was designed for servers where the offender is not known in advance. A workload may be ClickHouse, Java, Node.js/Next.js, PHP, Python, a Dockerized application, or another process. `proc-guard` watches processes directly through `/proc` and can take action when configured thresholds are sustained.

> **Safety first:** the default configuration uses `DRY_RUN=true`. Keep dry-run enabled until you have reviewed logs under your real workload. Automatic process termination can interrupt applications and cause data loss if thresholds are configured poorly.

## What it does

`proc-guard` has two independent protection paths:

1. **Normal CPU + RAM rule** - a process must exceed both the configured CPU and memory thresholds for several consecutive samples.
2. **Emergency low-memory rule** - when the whole machine is close to running out of available RAM, CPU no longer matters; the largest eligible memory consumer can be acted on.

Additional protections include:

- consecutive-sample checks to ignore short spikes;
- a minimum process age;
- a protected process regex for SSH, systemd, networking, and container runtimes;
- PID reuse protection before signals are sent;
- SIGTERM followed by SIGKILL escalation when `ACTION="terminate"`;
- a global cooldown to reduce restart/kill loops;
- best-effort Docker/container identification in action logs;
- dedicated file logging plus journald/syslog output;
- a single-instance lock;
- systemd integration and OOM protection for the guard itself;
- a safe dry-run smoke test.

## Default policy

The packaged defaults are intentionally conservative:

```ini
CPU_LIMIT_PCT=150
MEM_LIMIT_PCT=15
RSS_LIMIT_MB=0
SAMPLE_INTERVAL=5
CONSECUTIVE_LIMIT=4
MIN_AGE_SECONDS=60
ACTION="terminate"
GRACE_SECONDS=5

EMERGENCY_MEM_AVAILABLE_PCT=7
EMERGENCY_CONSECUTIVE=2
EMERGENCY_PROCESS_RSS_MB=512
EMERGENCY_ACTION="terminate"
EMERGENCY_GRACE_SECONDS=2

ACTION_COOLDOWN_SECONDS=30
DRY_RUN=true
```

Under the normal rule, a process must use at least about **150% CPU** (roughly 1.5 CPU cores) and at least **15% of total RAM** for four consecutive 5-second samples (about 20 seconds).

Under the emergency rule, when `MemAvailable` is at or below 7% for two samples, `proc-guard` can select the largest eligible process using at least 512 MiB RSS. CPU usage is intentionally ignored in emergency mode because memory exhaustion can make SSH, systemd, networking, journald, and the QEMU guest agent unresponsive even when the offender is not CPU-bound.

## CPU percentage semantics

CPU usage follows `top`-style per-process semantics:

- `100%` ~= one fully busy CPU core
- `200%` ~= two fully busy CPU cores
- `400%` ~= four fully busy CPU cores

A multithreaded process can therefore exceed 100%.

## Docker support

Processes inside Docker containers are still normal Linux processes on the host/VM and appear under `/proc`. `proc-guard` can detect and signal those processes.

When possible, action logs include the Docker/container ID and container name. Container identification is best-effort and informational. `proc-guard` signals the selected Linux PID; it does not call `docker stop`.

If a container has a restart policy such as `always` or `unless-stopped`, Docker may restart the application after its process exits. The global cooldown helps prevent rapid repeated actions.

## Requirements

Designed for Ubuntu 24.04+ with:

- Bash 5+
- systemd
- `/proc`
- `flock` (util-linux)
- `awk`
- `nproc`
- `getconf`
- `logger` (optional; file logging still works without it)
- Docker CLI (optional; only used to resolve container names in logs)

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
/var/log/proc-guard.log
```

If `/etc/proc-guard.conf` already exists, the installer preserves it. Use `--force-config` only when you intentionally want to replace the existing config; the installer creates a timestamped backup first.

You can install and immediately enable/start the dry-run service with:

```bash
sudo ./scripts/install.sh --enable-now
```

## Recommended first start: manual test

Before using systemd, validate syntax and configuration:

```bash
sudo bash -n /usr/local/sbin/proc-guard
sudo /usr/local/sbin/proc-guard --check-config
```

Run it in the foreground:

```bash
sudo /usr/local/sbin/proc-guard
```

A successful startup prints a line similar to:

```text
2026-09-14 12:00:00 [notice] Started version=1.0.0 cpu_limit=150% mem_limit=15% ... dry_run=true
```

In another terminal:

```bash
pgrep -a -f '/usr/local/sbin/proc-guard'
sudo tail -f /var/log/proc-guard.log
```

Stop the foreground process with `Ctrl+C` before starting the systemd service. The daemon uses a lock file and intentionally refuses to run two copies at the same time.

## Safe functional smoke test

The repository contains an isolated dry-run test. It does **not** modify `/etc/proc-guard.conf` and does **not** kill the generated test process.

```bash
./scripts/smoke-test.sh
```

Expected result:

```text
PASS: proc-guard detected PID ... and reached the DRY-RUN action path.
```

The test temporarily runs a `yes` process, uses an isolated temporary config/log/lock, and verifies that the guard reaches the `DRY-RUN reason=cpu+ram` path.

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

With `ACTION="terminate"`, the guard sends SIGTERM first and waits for the configured grace period. If the exact same process is still alive, it escalates to SIGKILL. PID identity is rechecked to reduce PID-reuse risk.

## Protected processes

The default protected list is:

```bash
EXEMPT_COMM_REGEX='^(systemd|systemd-journald|systemd-udevd|systemd-logind|systemd-resolved|systemd-networkd|NetworkManager|dbus-daemon|sshd|cron|rsyslogd|dockerd|containerd|containerd-shim|runc)$'
```

Do not casually add workload processes to this list. If `clickhouse-server`, `java`, `node`, `php`, etc. are exempted, they cannot be selected even during emergency memory pressure.

Linux `/proc/PID/comm` is limited to 15 characters. For example, `clickhouse-server` may appear as `clickhouse-serv` in logs.

## Emergency mode considerations

`EMERGENCY_MEM_AVAILABLE_PCT=7` is intended as a last-resort safety net before a full OOM storm. It can act even if the selected process has low CPU usage.

Set this value to `0` to disable emergency mode:

```ini
EMERGENCY_MEM_AVAILABLE_PCT=0
```

The emergency rule only considers eligible processes using at least `EMERGENCY_PROCESS_RSS_MB` MiB of RSS.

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

The configuration file is sourced by Bash and therefore must be writable only by trusted administrators. The installer sets it to `root:root` mode `0640`.

See [SECURITY.md](SECURITY.md) for vulnerability reporting guidance.

## License

MIT License. See [LICENSE](LICENSE).

## Publishing on GitHub

See [docs/GITHUB_SETUP.md](docs/GITHUB_SETUP.md) for suggested repository metadata, first-push commands, GitHub settings, and release tagging.
