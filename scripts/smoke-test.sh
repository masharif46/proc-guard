#!/usr/bin/env bash
# Safe functional test. It runs an isolated proc-guard instance in DRY_RUN mode
# with temporary low thresholds and verifies that a CPU burner is detected.
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
TEST_PID=""
GUARD_PID=""

# cleanup is invoked indirectly by trap.
# shellcheck disable=SC2317
cleanup() {
    if [[ -n "$GUARD_PID" ]]; then
        kill "$GUARD_PID" 2>/dev/null || true
        wait "$GUARD_PID" 2>/dev/null || true
    fi
    if [[ -n "$TEST_PID" ]]; then
        kill "$TEST_PID" 2>/dev/null || true
        wait "$TEST_PID" 2>/dev/null || true
    fi
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

cat > "$TMP_DIR/proc-guard.conf" <<'CONF'
CPU_LIMIT_PCT=50
MEM_LIMIT_PCT=0
RSS_LIMIT_MB=0
SAMPLE_INTERVAL=2
REPORT_INTERVAL_SECONDS=2
REPORT_TOP_N=5
REPORT_CPU_PCT=50
REPORT_RSS_MB=1024
CONSECUTIVE_LIMIT=2
MIN_AGE_SECONDS=0
ACTION="terminate"
GRACE_SECONDS=1
EMERGENCY_MEM_AVAILABLE_PCT=0
EMERGENCY_CONSECUTIVE=2
EMERGENCY_PROCESS_RSS_MB=512
EMERGENCY_ACTION="terminate"
EMERGENCY_GRACE_SECONDS=1
ACTION_COOLDOWN_SECONDS=0
DRY_RUN=true
EXEMPT_COMM_REGEX='^(systemd|sshd|dockerd|containerd)$'
CONF

"$ROOT_DIR/bin/proc-guard" --check-config --config "$TMP_DIR/proc-guard.conf"

# Start a harmless one-core CPU burner.
yes > /dev/null &
TEST_PID=$!

echo "Test process PID: $TEST_PID"

PROC_GUARD_CONFIG="$TMP_DIR/proc-guard.conf" \
PROC_GUARD_LOG="$TMP_DIR/proc-guard.log" \
PROC_GUARD_LOCK="$TMP_DIR/proc-guard.lock" \
    "$ROOT_DIR/bin/proc-guard" >"$TMP_DIR/stdout.log" 2>"$TMP_DIR/stderr.log" &
GUARD_PID=$!

# Allow enough samples for 2/2 and a DRY-RUN action.
for (( attempt=0; attempt<20; attempt++ )); do
    if grep -Eq "DRY-RUN reason=cpu\+ram .*pid=${TEST_PID} .*comm=yes" "$TMP_DIR/proc-guard.log" 2>/dev/null; then
        break
    fi
    sleep 1
done

if grep -Eq "DRY-RUN reason=cpu\+ram .*pid=${TEST_PID} .*comm=yes" "$TMP_DIR/proc-guard.log"; then
    if ! grep -q 'RESOURCE SUMMARY' "$TMP_DIR/proc-guard.log" ||
       ! grep -q 'TOP CPU rank=1' "$TMP_DIR/proc-guard.log" ||
       ! grep -q 'TOP RAM rank=1' "$TMP_DIR/proc-guard.log"; then
        echo "FAIL: expected resource reports were not found." >&2
        exit 1
    fi
    echo "PASS: independent CPU and RAM resource reports generated."
    echo "PASS: proc-guard detected PID $TEST_PID and reached the DRY-RUN action path."
    grep "pid=${TEST_PID}" "$TMP_DIR/proc-guard.log" || true
    exit 0
fi

echo "FAIL: expected DRY-RUN action was not found." >&2
echo "--- proc-guard log ---" >&2
cat "$TMP_DIR/proc-guard.log" >&2 || true
exit 1
