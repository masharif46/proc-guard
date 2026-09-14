# Security policy

## Privilege model

`proc-guard` normally runs as root because it may need to signal processes owned by different users. Treat changes to the script, systemd unit, and configuration as privileged changes.

The configuration file is sourced by Bash. It must be writable only by trusted administrators. The provided installer sets `/etc/proc-guard.conf` to owner `root:root` and mode `0640`.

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
