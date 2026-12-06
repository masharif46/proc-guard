# Changelog

All notable changes to this project will be documented in this file.

## 1.0.2 - 2026-12-07

### Added

- Periodic independent CPU and RAM rankings, including readable action-excluded processes, with host memory availability and separate high-usage counts and flags.
- Configurable report cadence, top-list length, CPU threshold and RSS threshold. Existing configs get the defaults without replacement.
- Added reporting regression tests and report checks to the isolated smoke test.

### Compatibility

- Normal and emergency termination thresholds, exclusions, cooldowns and PID safety rules are unchanged. Reporting is observational only; dry-run remains the packaged default.

## 1.0.1 - 2026-12-07

### Fixed and hardened

- Replaced shell-sourced config with strict literal key/value parsing, trusted file ownership/permissions checks, decimal integer validation, and nonzero exit status on errors.
- Corrected truncated systemd exemptions and made critical name, executable, cgroup, and ancestor protections additive. Added optional workload cgroup allowlist and exemptions.
- Replaced numeric PID signaling with pidfds and revalidation before both initial signals and escalation; no unsafe fallback.
- Computed CPU utilization from process tick deltas and elapsed monotonic time. Reset strikes for missed samples and changed process identities.
- Used exact memory-pressure threshold comparisons, prioritized confirmed emergencies, added independent age and cooldown settings and an opt-in smaller RSS fallback floor.
- Ranked eligible emergency candidates by PSS when available for all, otherwise RSS. Capped Docker name lookup at two seconds.
- Removed duplicate syslog emission under systemd, protected lock/log files, and corrected installer and uninstaller executable modes.
- Expanded CI and tests to cover configuration, policy and controlled child-process signal handling.

### Compatibility

- Python 3.10+ standard library replaces the Bash monitoring engine; the CLI, default paths and main settings remain. Ubuntu 24.04 is the supported deployment target.
- `stop` actions are rejected because they do not free RAM; use `terminate` or `kill`.
- Custom exemption patterns use Python regex syntax. Existing Bash config files must be literal assignments, not executable code.
- Emergency minimum age defaults to zero, emergency cooldown to five seconds, and optional smaller-candidate fallback remains disabled. Dry-run stays enabled by default.
- Aggregate cgroup limits remain the responsibility of workload configuration; the guard acts on individuals, not groups.

## 1.0.0 - 2026-09-14

### Added

- Per-process CPU sampling using `/proc` with `top`-style percentages.
- Normal rule requiring both high CPU and high RAM for consecutive samples.
- Emergency low-memory rule based on system `MemAvailable`.
- Protected process regex for essential OS, SSH, networking, and container-runtime processes.
- PID reuse verification before signal escalation.
- `terminate`, `kill`, and `stop` action modes.
- SIGTERM to SIGKILL escalation with configurable grace periods.
- Global action cooldown.
- Dry-run mode enabled by default.
- Dedicated file logging and journald/syslog output.
- Best-effort Docker/container identification in action logs.
- systemd service, logrotate configuration, installer, uninstaller, and isolated smoke test.
- `--config`, `--check-config`, `--version`, and `--help` command-line options.
