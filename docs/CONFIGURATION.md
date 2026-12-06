# Configuration reference (1.0.2)

Default path: `/etc/proc-guard.conf`. Validate without monitoring:

```bash
sudo /usr/local/sbin/proc-guard --check-config
/usr/local/sbin/proc-guard --config /path/to/proc-guard.conf --check-config
```

The file must exist and be a trusted regular file. When running as root, it must be root-owned; group/other write permissions and final-component symlinks are rejected. Keep it in trusted directories. The installer uses `root:root` mode `0640`.

## Format

One literal `KEY=value` per line. Blank lines and `#` comments are accepted; values may have matching single or double quotes, optionally followed by a comment. No shell execution, interpolation, environment variables, command substitution, escape expansion, `export`, or shell functions. Unknown keys, duplicates, malformed values and unsupported options fail validation. Numeric values are nonnegative decimal integers (leading zeros are decimal; maximum 2,147,483,647). Booleans use lowercase `true` or `false`. Unspecified settings use the defaults below.

## Normal rule

| Setting | Default | Meaning |
|---|---:|---|
| `CPU_LIMIT_PCT` | 150 | CPU threshold; 100% is about one busy CPU core. May exceed 100. |
| `MEM_LIMIT_PCT` | 15 | RAM threshold as a percentage of host MemTotal (0–100). |
| `RSS_LIMIT_MB` | 0 | Optional alternate memory threshold in MiB; 0 disables the alternate trigger. |
| `SAMPLE_INTERVAL` | 5 | Seconds between scans; minimum 1. |
| `CONSECUTIVE_LIMIT` | 4 | Consecutive violating samples required; minimum 1. |
| `MIN_AGE_SECONDS` | 60 | Minimum process age for the normal rule. |
| `ACTION` | terminate | `terminate` sends SIGTERM and escalates if necessary; `kill` sends SIGKILL. |
| `GRACE_SECONDS` | 5 | SIGTERM grace period. 0 means immediate revalidation and escalation if still alive. |

Both CPU and the memory condition must be high. CPU uses tick deltas divided by actual elapsed monotonic time. Missed process samples and identity changes reset the normal strike count. The first observation provides a baseline. One action at most is taken per scan. If several normal candidates qualify, higher CPU usage is preferred, then RSS.

## Independent resource reporting

| Setting | Default | Meaning |
|---|---:|---|
| `REPORT_INTERVAL_SECONDS` | 60 | Minimum seconds between periodic reports, 0 disables reporting. First report follows the initial CPU baseline. |
| `REPORT_TOP_N` | 5 | Maximum entries per CPU ranking and RSS ranking (1–50). |
| `REPORT_CPU_PCT` | 80 | Independent CPU reporting flag threshold, 0 disables the flag. |
| `REPORT_RSS_MB` | 1024 | Independent RSS reporting flag threshold in MiB, 0 disables the flag. |

Reports include readable process snapshots regardless of exemptions, target scope, minimum age and termination thresholds. CPU rankings use measured CPU deltas from consecutive samples; RAM rankings use RSS. Missing or invalid CPU baselines are shown as `n/a` in RAM entries and excluded from CPU rankings. Report thresholds mark rows independently and contribute to summary counts; they never affect actions. Only the top N rows are logged per ranking, not every process meeting a reporting threshold. `action_excluded` describes action scope at the sampled instant; it is not a promise of future eligibility. Excluded processes are still reported. The interval is checked on scan boundaries, so reporting is not an exact wall-clock schedule. Existing configs without these settings use the new defaults.

## Emergency memory rule

| Setting | Default | Meaning |
|---|---:|---|
| `EMERGENCY_MEM_AVAILABLE_PCT` | 7 | Exact MemAvailable/MemTotal threshold (0–100); 0 disables emergency mode. |
| `EMERGENCY_CONSECUTIVE` | 2 | Consecutive pressure samples; minimum 1. |
| `EMERGENCY_PROCESS_RSS_MB` | 512 | Minimum primary candidate RSS in MiB. |
| `EMERGENCY_MIN_AGE_SECONDS` | 0 | Independent age limit; 0 allows new processes. |
| `EMERGENCY_FALLBACK_RSS_MB` | 0 | Optional smaller RSS floor if no primary candidate exists. Must be lower than the primary floor; 0 disables fallback. |
| `EMERGENCY_ACTION` | terminate | `terminate` or `kill`. |
| `EMERGENCY_GRACE_SECONDS` | 2 | Emergency SIGTERM grace period. |

Once pressure is confirmed, emergency actions take priority. Normal actions are suppressed during confirmed pressure, including when no emergency candidate qualifies. CPU is not required, and a new process can qualify before a normal CPU baseline exists. PSS ranks eligible candidates when readable for all; otherwise RSS ranks them. PSS is an estimate, not guaranteed reclaimed memory. Emergency strikes reset after a successful real or simulated action or when pressure subsides. No actual host OOM is required to test this policy; the unit tests use synthetic pressure data.

`stop` is no longer supported for either rule: SIGSTOP does not free RAM and can leave tasks frozen. Use `terminate` or `kill` and consider workload limits.

## Cooldowns

| Setting | Default | Meaning |
|---|---:|---|
| `ACTION_COOLDOWN_SECONDS` | 30 | Wait after any real or simulated action before another normal action. |
| `EMERGENCY_COOLDOWN_SECONDS` | 5 | Wait after an emergency action before another emergency action; a recent normal action does not block an emergency. |

Cooldowns use monotonic time and are in-memory (reset when the guard restarts). Grace periods and scan duration can extend the interval between actions.

## Safety and scope

| Setting | Default | Meaning |
|---|---|---|
| `DRY_RUN` | true | Log actions without signaling. |
| `EXEMPT_COMM_REGEX` | empty | Additional Python regex matched against process comm and executable basename. |
| `EXEMPT_CGROUP_REGEX` | empty | Additional Python regex matched against raw `/proc/PID/cgroup` content. |
| `TARGET_CGROUP_REGEX` | empty | Optional allowlist: only processes whose cgroup matches can be targeted. |

Built-in exemptions always apply to PID 1, the guard, its ancestors, essential OS process names/executables and critical service cgroups. The built-in set is not exhaustive. User exemptions add protections and override target eligibility. The kernel comm field is limited to 15 bytes; executable basenames and cgroups provide additional checks. Python regex syntax differs from POSIX ERE; POSIX bracket classes are rejected rather than silently reinterpreted. Use e.g. `[0-9]` instead of `[[:digit:]]`.

Example, after reviewing `cat /proc/PID/cgroup` for the intended application:

```ini
EXEMPT_COMM_REGEX='^(backup-agent|my-critical-app)$'
EXEMPT_CGROUP_REGEX='/critical\.service(?:/|$)'
TARGET_CGROUP_REGEX='/my-workload\.service(?:/|$)'
```

Dry-run first and confirm the target scope. Real signals use Linux pidfds with no numeric-PID fallback. The guard still targets individual processes; use systemd `MemoryMax=`, `MemoryHigh=`, `CPUQuota=` or container resource limits to constrain aggregate workloads. Even pidfds cannot make executable/cgroup protection checks atomic with changes by the same live process. No automatic action policy guarantees availability or data integrity.

## Runtime path overrides

`PROC_GUARD_CONFIG`, `PROC_GUARD_LOCK` and `PROC_GUARD_LOG` may override paths (mostly useful for tests). `--config` takes precedence over the config environment variable. Use trusted directories and regular files. The lock and log reject symlinks, multiply linked files, and unsafe ownership or writable permissions. File logging failures are reported on stderr; systemd captures stderr in journald. Do not remove a lock file while any guard instance may hold it.
