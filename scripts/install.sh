#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
FORCE_CONFIG=false
ENABLE_NOW=false

usage() {
    cat <<'USAGE'
Usage: sudo ./scripts/install.sh [OPTIONS]

Options:
  --force-config   Replace /etc/proc-guard.conf even if it already exists.
  --enable-now     Enable and start proc-guard immediately after installation.
  -h, --help       Show this help.

The packaged configuration defaults to DRY_RUN=true.
USAGE
}

while (( $# > 0 )); do
    case "$1" in
        --force-config) FORCE_CONFIG=true; shift ;;
        --enable-now) ENABLE_NOW=true; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

if (( EUID != 0 )); then
    echo "Run this installer as root (for example: sudo ./scripts/install.sh)." >&2
    exit 1
fi

required=(bash flock nproc getconf awk date systemctl install touch chown chmod)
missing=()
for cmd in "${required[@]}"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
done
if (( ${#missing[@]} > 0 )); then
    printf 'Missing required commands: %s\n' "${missing[*]}" >&2
    echo "On Ubuntu, install the packages that provide these commands before continuing." >&2
    exit 1
fi

bash -n "$ROOT_DIR/bin/proc-guard"

install -o root -g root -m 0750 "$ROOT_DIR/bin/proc-guard" /usr/local/sbin/proc-guard

if [[ ! -e /etc/proc-guard.conf || "$FORCE_CONFIG" == "true" ]]; then
    if [[ -e /etc/proc-guard.conf && "$FORCE_CONFIG" == "true" ]]; then
        cp -a /etc/proc-guard.conf "/etc/proc-guard.conf.backup.$(date +%Y%m%d%H%M%S)"
    fi
    install -o root -g root -m 0640 "$ROOT_DIR/config/proc-guard.conf" /etc/proc-guard.conf
else
    echo "Keeping existing /etc/proc-guard.conf (use --force-config to replace it)."
fi

/usr/local/sbin/proc-guard --check-config

install -o root -g root -m 0644 "$ROOT_DIR/systemd/proc-guard.service" /etc/systemd/system/proc-guard.service
install -o root -g root -m 0644 "$ROOT_DIR/logrotate/proc-guard" /etc/logrotate.d/proc-guard

touch /var/log/proc-guard.log
chown root:root /var/log/proc-guard.log
chmod 0640 /var/log/proc-guard.log

systemctl daemon-reload

if command -v systemd-analyze >/dev/null 2>&1; then
    systemd-analyze verify /etc/systemd/system/proc-guard.service
fi

if [[ "$ENABLE_NOW" == "true" ]]; then
    systemctl enable --now proc-guard.service
    systemctl --no-pager --full status proc-guard.service || true
else
    cat <<'MSG'
Installation complete.

Recommended next steps:
  1. Review /etc/proc-guard.conf and keep DRY_RUN=true.
  2. Manual test:
       sudo /usr/local/sbin/proc-guard
     Stop with Ctrl+C.
  3. Then start the service:
       sudo systemctl start proc-guard.service
  4. Watch logs:
       sudo tail -f /var/log/proc-guard.log
  5. When satisfied:
       sudo systemctl enable proc-guard.service
MSG
fi
