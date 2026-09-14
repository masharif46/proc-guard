# Changelog

All notable changes to this project will be documented in this file.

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
