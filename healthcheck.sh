#!/usr/bin/env bash
set -euo pipefail

# 1. Verify WireGuard tunnel is active
if ! wg show 2>/dev/null | grep -q 'interface:'; then
    echo "HEALTHCHECK ERROR: WireGuard tunnel is down" >&2
    exit 1
fi

# 2. Check the status of the most recent sync run in LOG_FILE
if [ -f /app/container.env ]; then
    # shellcheck disable=SC1091
    . /app/container.env
fi
LOG_FILE="${LOG_FILE:-/logs/sync.csv}"
LOCK_FILE="${LOCK_FILE:-/tmp/sync.lock}"
MAX_SYNC_MINUTES="${MAX_SYNC_MINUTES:-180}"

# 2. Check for stale sync lock (e.g., stuck run)
if [ -f "$LOCK_FILE" ] && [ -n "$(find "$LOCK_FILE" -mmin +"$MAX_SYNC_MINUTES" 2>/dev/null)" ]; then
    echo "HEALTHCHECK ERROR: Sync lock $LOCK_FILE has been held for over ${MAX_SYNC_MINUTES}m" >&2
    exit 1
fi

if [ -f "$LOG_FILE" ]; then
    python3 - "$LOG_FILE" <<'EOF'
import csv
import sys

log_file = sys.argv[1]
try:
    with open(log_file, "r", newline="") as f:
        rows = [row for row in csv.reader(f) if row]
    if len(rows) > 1:
        last_row = rows[-1]
        status = last_row[1] if len(last_row) > 1 else ""
        if status != "success":
            err = last_row[4] if len(last_row) > 4 else "unknown error"
            sys.stderr.write(f"HEALTHCHECK ERROR: Last sync run failed ({status}): {err}\n")
            sys.exit(1)
except Exception as e:
    sys.stderr.write(f"HEALTHCHECK ERROR: Could not parse log file {log_file}: {e}\n")
    sys.exit(1)
EOF
fi

exit 0
