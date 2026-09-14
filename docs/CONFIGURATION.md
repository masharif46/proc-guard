# Configuration reference

The default configuration path is `/etc/proc-guard.conf`.

You can validate a configuration without starting the monitor:

```bash
sudo /usr/local/sbin/proc-guard --check-config
```

An alternate configuration can be checked with:

```bash
/usr/local/sbin/proc-guard --config /path/to/proc-guard.conf --check-config
```

## Normal rule

### `CPU_LIMIT_PCT`

Per-process CPU threshold using `top`-style semantics. `100` is approximately one fully busy CPU core. Values greater than 100 are valid.

Default: `150`

### `MEM_LIMIT_PCT`

Percentage of total system RAM used by one process. The normal rule requires this memory condition and the CPU condition at the same time.

Default: `15`

### `RSS_LIMIT_MB`

Optional absolute RSS threshold in MiB. When non-zero, the memory side of the normal rule is considered high when either `MEM_LIMIT_PCT` or `RSS_LIMIT_MB` is reached.

Default: `0` (disabled)

### `SAMPLE_INTERVAL`

Seconds between samples.

Default: `5`

### `CONSECUTIVE_LIMIT`

Number of consecutive normal-rule violations required before action.

Default: `4`

With the default 5-second interval, four consecutive samples represent roughly 20 seconds of sustained pressure.

### `MIN_AGE_SECONDS`

Processes younger than this are ignored. This applies before both normal action evaluation and emergency candidate selection.

Default: `60`

## Action handling

### `ACTION`

Action for the normal CPU + RAM rule.

Supported values:

- `terminate` - SIGTERM, then SIGKILL if still alive after `GRACE_SECONDS`;
- `kill` - immediate SIGKILL;
- `stop` - SIGSTOP.

Default: `terminate`

For memory exhaustion, `stop` is usually inappropriate because a stopped process still holds RAM.

### `GRACE_SECONDS`

Seconds to wait after SIGTERM before escalating to SIGKILL.

Default: `5`

## Emergency low-memory rule

### `EMERGENCY_MEM_AVAILABLE_PCT`

Emergency mode threshold based on `/proc/meminfo` `MemAvailable` as a percentage of total RAM.

Default: `7`

Set to `0` to disable emergency mode.

### `EMERGENCY_CONSECUTIVE`

Number of consecutive low-memory samples required before emergency action.

Default: `2`

### `EMERGENCY_PROCESS_RSS_MB`

Minimum RSS in MiB for a process to be eligible as the emergency memory offender.

Default: `512`

### `EMERGENCY_ACTION`

Action used during emergency memory pressure. Same values as `ACTION`.

Default: `terminate`

### `EMERGENCY_GRACE_SECONDS`

SIGTERM grace period for emergency actions.

Default: `2`

## Cooldown

### `ACTION_COOLDOWN_SECONDS`

After a real or dry-run action, the guard waits this many seconds before another action can succeed. This reduces rapid repeated actions when applications automatically restart.

Default: `30`

## Safety

### `DRY_RUN`

When `true`, the guard logs the action it would take but does not signal the process.

Default: `true`

Recommended workflow:

1. run with `DRY_RUN=true`;
2. observe normal production workload;
3. tune thresholds;
4. verify protected processes;
5. only then set `DRY_RUN=false`.

## Exempt processes

### `EXEMPT_COMM_REGEX`

Bash regular expression matched against `/proc/PID/comm`.

The kernel `comm` field is limited to 15 characters, so use the value shown by:

```bash
cat /proc/PID/comm
```

or:

```bash
ps -eo pid,comm,args
```

Core OS, SSH, networking, and container runtime processes should remain protected. Application workloads should generally not be exempted if the guard is expected to protect the machine from them.

## Runtime path overrides

These are mostly useful for testing:

```text
PROC_GUARD_CONFIG
PROC_GUARD_LOCK
PROC_GUARD_LOG
```

Example:

```bash
PROC_GUARD_CONFIG=/tmp/test.conf \
PROC_GUARD_LOCK=/tmp/proc-guard.lock \
PROC_GUARD_LOG=/tmp/proc-guard.log \
/usr/local/sbin/proc-guard
```
