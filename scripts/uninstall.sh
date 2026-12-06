#!/usr/bin/env bash
set -euo pipefail

PURGE=false

usage() {
    cat <<'USAGE'
Usage: sudo ./scripts/uninstall.sh [--purge]

Without --purge, the configuration and log are preserved.
With --purge, /etc/proc-guard.conf and /var/log/proc-guard.log are removed too.
USAGE
}

while (( $# > 0 )); do
    case "$1" in
        --purge) PURGE=true; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

if (( EUID != 0 )); then
    echo "Run this uninstaller as root." >&2
    exit 1
fi

systemctl disable --now proc-guard.service 2>/dev/null || true
rm -f /etc/systemd/system/proc-guard.service
rm -f /usr/local/sbin/proc-guard
rm -f /etc/logrotate.d/proc-guard
# Keep the lock inode: an independently started monitor may still hold it.
# /run is cleared on reboot.
systemctl daemon-reload
systemctl reset-failed proc-guard.service 2>/dev/null || true

if [[ "$PURGE" == "true" ]]; then
    rm -f /etc/proc-guard.conf /var/log/proc-guard.log
    echo "proc-guard removed, including configuration and log."
else
    echo "proc-guard removed. Configuration and log were preserved."
fi
