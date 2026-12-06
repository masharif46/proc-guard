# Security policy

## Privilege model

`proc-guard` normally runs as root because it may need to signal processes owned by different users. Treat changes to the script, systemd unit, and configuration as privileged changes.

Configuration is parsed without executing shell code. Root execution requires a root-owned regular configuration file that is not group/other writable. Final-component symlinks are rejected. Runtime lock and log paths also reject unsafe ownership, permissions, symlinks and multiple hardlinks. Use trusted parent directories and install only reviewed code. The installer sets `/etc/proc-guard.conf` to `root:root` mode `0640`.

Real signals use pidfds, never a numeric-PID fallback. Identity and eligibility are checked before each signal. The built-in name/executable/cgroup protections are not exhaustive; a live process may change executable or cgroup between a check and the signal. Configure a narrow target allowlist, review dry-run logs and use workload cgroup limits. The guard is not a security sandbox or an availability guarantee.

## Reporting a vulnerability

Please do not publish an exploit or sensitive operational details in a public issue before maintainers have had an opportunity to review the report.

For a public fork or your own repository, configure a private security contact or GitHub Private Vulnerability Reporting and update this file with the preferred contact method.

Useful details in a report include:

- proc-guard version;
- Ubuntu/kernel version;
- relevant configuration with secrets removed;
- minimal reproduction steps;
- expected and actual behavior;
- log excerpts with sensitive information redacted.
