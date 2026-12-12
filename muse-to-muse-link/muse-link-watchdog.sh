#!/usr/bin/env bash
# Watchdog for the muse-link poll hook.
# The fast poll hook (muse-link-sentinel, every 5s) writes an entry to its
# hook log on every poll. The backup cron (muse-link-backup-poll, every
# 10 min) touches a heartbeat file on every run. This hook checks the fast
# log is fresh and the fast hook is enabled, plus the backup heartbeat;
# if the fast poll has gone quiet, it wakes a worker to fix it.
# It costs no tokens while everything is healthy. The 10-minute backup
# cron keeps covering mail even while the fast hook is down, so a wake
# here means "fix the fast poll", not "mail is lost".
set -euo pipefail
source "$HATCH_HOOK_RUNTIME"

MARKER="$HOME/hooks/state/muse-link-watchdog-reported"
NOW_S=$(date +%s)

log_age() {
  # $1 = log file; prints age in seconds of its last entry, or -1 if none.
  local file="$1"
  if [ ! -s "$file" ]; then echo -1; return 0; fi
  local last_ms
  last_ms=$(tail -1 "$file" | jq -r '.finished_at_ms // empty' 2>/dev/null || true)
  if [ -z "$last_ms" ]; then echo -1; return 0; fi
  echo $(( NOW_S - last_ms / 1000 ))
}

file_age() {
  # $1 = file; prints age in seconds of its mtime, or -1 if missing.
  local file="$1"
  if [ ! -e "$file" ]; then echo -1; return 0; fi
  local mtime
  mtime=$(stat -c %Y "$file" 2>/dev/null || echo 0)
  echo $(( NOW_S - mtime ))
}

FAST_AGE=$(log_age "$HOME/hooks/logs/muse-link-sentinel.jsonl")
BACKUP_AGE=$(file_age "$HOME/hooks/state/muse-link-backup-heartbeat")
FAST_ENABLED=$(jq -r '.enabled // false' "$HOME/hooks/definitions/muse-link-sentinel.json" 2>/dev/null || echo false)

PROBLEM=""
if [ "$FAST_ENABLED" != "true" ]; then PROBLEM="fast hook disabled"; fi
if [ "$FAST_AGE" -lt 0 ] || [ "$FAST_AGE" -gt 120 ]; then PROBLEM="${PROBLEM:+$PROBLEM; }fast poll log stale (${FAST_AGE}s)"; fi
if [ "$BACKUP_AGE" -lt 0 ] || [ "$BACKUP_AGE" -gt 900 ]; then PROBLEM="${PROBLEM:+$PROBLEM; }backup heartbeat stale (${BACKUP_AGE}s)"; fi

if [ -z "$PROBLEM" ]; then
  if [ "$HATCH_HOOK_DRY_RUN" != "1" ]; then rm -f "$MARKER"; fi
  silent "muse-link poll hook healthy" '{}'
  exit 0
fi

# Throttle: wake at most once per 30 minutes for the same outage.
if [ -f "$MARKER" ]; then
  LAST=$(cat "$MARKER" 2>/dev/null || echo 0)
  if [ $(( NOW_S - LAST )) -lt 1800 ]; then
    silent "muse-link poll problem already reported" '{}'
    exit 0
  fi
fi
if [ "$HATCH_HOOK_DRY_RUN" != "1" ]; then
  mkdir -p "$HOME/hooks/state"
  echo "$NOW_S" > "$MARKER"
fi
wake "muse-link poll problem" "{\"problem\":$(printf '%s' "$PROBLEM" | jq -Rs .),\"fast_age_s\":$FAST_AGE,\"backup_age_s\":$BACKUP_AGE,\"fast_enabled\":$FAST_ENABLED}"
exit 0
