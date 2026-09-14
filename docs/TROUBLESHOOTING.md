# Troubleshooting

## `bash -n` succeeds but the daemon is not running

`bash -n` only checks shell syntax. It does not execute the script.

Test the daemon manually:

```bash
sudo /usr/bin/bash /usr/local/sbin/proc-guard
```

A successful startup prints a `Started ...` line and remains in the foreground.

In another shell:

```bash
pgrep -a -f '/usr/local/sbin/proc-guard'
sudo tail -f /var/log/proc-guard.log
```

## `Another proc-guard instance is already running`

The daemon uses `flock` on `/run/proc-guard.lock` to prevent duplicate instances.

Check:

```bash
pgrep -a -f '/usr/local/sbin/proc-guard'
sudo systemctl status proc-guard.service --no-pager -l
```

Stop the manual copy before starting the systemd service.

## systemd service is inactive

Run:

```bash
sudo systemctl start proc-guard.service
sudo systemctl status proc-guard.service --no-pager -l
sudo journalctl -u proc-guard.service -n 100 --no-pager
```

Validate the unit:

```bash
sudo systemd-analyze verify /etc/systemd/system/proc-guard.service
```

## `/var/log/proc-guard.log` does not exist

The script creates the log on its first successful `log_msg` call. The packaged systemd unit also touches the file before start.

If the file is still missing, test the script in the foreground and inspect the startup error:

```bash
sudo /usr/bin/bash -x /usr/local/sbin/proc-guard
```

## Service cannot communicate with systemd: `Transport endpoint is not connected`

This is not a proc-guard error. It indicates systemd/PID 1 or its IPC path is unhealthy. On a severely memory-starved VM, system services can become unresponsive after the kernel OOM killer starts terminating critical processes.

If SSH is unavailable, use the hypervisor or cloud console. For KVM/libvirt guests, a guest that does not respond to graceful shutdown or the QEMU guest agent may require hypervisor-level recovery.

After reboot, investigate previous-boot OOM events:

```bash
journalctl -k -b -1 --no-pager | grep -Ei 'oom|out of memory|killed process'
```

## Dockerized process appears by process name

This is expected. Container workloads are still Linux processes visible under `/proc`.

For example, ClickHouse may appear as:

```text
clickhouse-serv
```

because `/proc/PID/comm` is limited to 15 characters.

## A process has high RAM but low CPU and is not selected by the normal rule

That is expected. The normal rule requires both CPU and RAM to be high.

If the whole machine approaches OOM, the emergency rule ignores CPU and can select the largest eligible RAM consumer.

## Dry-run keeps logging the same offender

Dry-run actions also update the global cooldown. When the cooldown expires, a still-offending process can be logged again. This is intentional and helps demonstrate how often real actions would occur.

## Service starts but Docker container name shows as `container:<id>` or `host`

Container name resolution is best-effort. The Docker CLI must exist and be able to inspect the container from the host namespace. Detection failure does not affect CPU/RAM monitoring or signal delivery.

## Check current thresholds

```bash
grep -E '^(CPU_LIMIT|MEM_LIMIT|RSS_LIMIT|SAMPLE_INTERVAL|CONSECUTIVE|MIN_AGE|EMERGENCY|ACTION|DRY_RUN)' /etc/proc-guard.conf
```

## Check current largest resource consumers

CPU:

```bash
ps -eo pid,ppid,user,stat,%cpu,%mem,rss,comm,args --sort=-%cpu | head -25
```

RAM:

```bash
ps -eo pid,ppid,user,stat,%cpu,%mem,rss,comm,args --sort=-rss | head -25
```
