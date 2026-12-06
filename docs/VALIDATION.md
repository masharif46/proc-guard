# Release validation: 1.0.2

The following were run against the revised repository in an isolated Debian 13 Linux environment with Python 3.13:

- `make check`: Python compilation, all Bash script syntax checks, and packaged configuration validation passed.
- `make test`: all 26 regression tests passed. These cover invalid and missing configuration, decimal parsing, unsafe ownership/modes, symlinks/FIFOs, non-execution of config, critical process/cgroup protection, CPU calculation, precise pressure boundaries, emergency selection and priority, independent cooldowns, PSS/RSS selection, strike reset, Docker timeouts, dry-run, identity mismatch, and actual pidfd SIGTERM, SIGKILL, escalation, and exemption rechecks on test-owned children, plus legacy config defaults, independent report ranking/flags, excluded processes, missing CPU baselines, report cadence and disabled reporting.
- `scripts/smoke-test.sh`: passed; generated CPU and RAM resource reports, detected the generated CPU burner and logged a dry-run action. The monitor did not signal the CPU burner.
- `systemd-analyze verify`: passed with a temporary unit pointing at the repository executable (no installation or service start).

## Validation limitations

ShellCheck was not installed in the test environment; the Ubuntu 24.04 CI workflow installs and runs it. Full installation, service start/restart, Docker daemon integration, actual host OOM handling, and workload behavior on a production Ubuntu 24.04 server were not exercised. Emergency pressure and Docker timeout were tested using synthetic inputs/mocks, not actual memory exhaustion or a stalled Docker daemon. Real signal tests were restricted to child processes explicitly spawned by the tests. PID reuse was tested with a mismatched identity, not by forcing kernel PID reuse.

Keep `DRY_RUN=true` until the configuration and actual workloads have been reviewed. The guard does not guarantee data integrity or host availability. It still selects individual processes; aggregate workloads need cgroup limits. PSS is an estimate. A process may change its executable or cgroup between the final protection check and signal. Use a narrow workload allowlist and validate on a disposable Ubuntu 24.04 VM before deployment.
