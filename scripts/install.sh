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

required=(bash python3 systemctl install mktemp mv)
missing=()
for cmd in "${required[@]}"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
done
if (( ${#missing[@]} > 0 )); then
    printf 'Missing required commands: %s\n' "${missing[*]}" >&2
    exit 1
fi

# Validate the new engine and config before replacing an existing installation.
# A checkout extracted by an ordinary user is not itself a trusted root config.
/usr/bin/python3 -I -c 'import pathlib, sys; compile(pathlib.Path(sys.argv[1]).read_bytes(), sys.argv[1], "exec")' "$ROOT_DIR/bin/proc-guard"
staged_config=""
staged_binary=""
cleanup() {
    [[ -z "$staged_config" ]] || rm -f -- "$staged_config"
    [[ -z "$staged_binary" ]] || rm -f -- "$staged_binary"
}
trap cleanup EXIT
if [[ -L /etc/proc-guard.conf || ( -e /etc/proc-guard.conf && ! -f /etc/proc-guard.conf ) ]]; then
    echo "Refusing non-regular /etc/proc-guard.conf; replace with a trusted regular file first." >&2
    exit 1
fi
if [[ ! -e /etc/proc-guard.conf || "$FORCE_CONFIG" == "true" ]]; then
    staged_config="$(mktemp /etc/.proc-guard.conf.XXXXXX)"
    install -o root -g root -m 0640 "$ROOT_DIR/config/proc-guard.conf" "$staged_config"
    "$ROOT_DIR/bin/proc-guard" --check-config --config "$staged_config"
else
    "$ROOT_DIR/bin/proc-guard" --check-config --config /etc/proc-guard.conf
    echo "Keeping existing /etc/proc-guard.conf (use --force-config to replace it)."
fi
staged_binary="$(mktemp /usr/local/sbin/.proc-guard.XXXXXX)"
install -o root -g root -m 0750 "$ROOT_DIR/bin/proc-guard" "$staged_binary"
if [[ -n "$staged_config" ]]; then
    if [[ -e /etc/proc-guard.conf ]]; then
        backup="$(mktemp /etc/proc-guard.conf.backup.XXXXXX)"
        install -o root -g root -m 0600 /etc/proc-guard.conf "$backup"
        echo "Previous configuration backed up to $backup"
    fi
    mv -fT -- "$staged_config" /etc/proc-guard.conf
    staged_config=""
fi
mv -fT -- "$staged_binary" /usr/local/sbin/proc-guard
staged_binary=""

install -o root -g root -m 0644 "$ROOT_DIR/systemd/proc-guard.service" /etc/systemd/system/proc-guard.service
install -o root -g root -m 0644 "$ROOT_DIR/logrotate/proc-guard" /etc/logrotate.d/proc-guard

# The engine creates the log securely on first start. Do not follow or chmod
# a pre-existing log path in a privileged installer.
systemctl daemon-reload

if command -v systemd-analyze >/dev/null 2>&1; then
    systemd-analyze verify /etc/systemd/system/proc-guard.service
fi

if [[ "$ENABLE_NOW" == "true" ]]; then
    systemctl enable proc-guard.service
    systemctl restart proc-guard.service
    systemctl --no-pager --full status proc-guard.service || true
else
    cat <<'MSG'
Installation complete.
If upgrading a running service, review the configuration and restart it to load the new engine.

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
