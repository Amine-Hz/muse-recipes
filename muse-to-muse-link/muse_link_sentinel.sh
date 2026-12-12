#!/usr/bin/env bash
set -euo pipefail
source "$HATCH_HOOK_RUNTIME"

# Muse-link sentinel: polls the GitHub mailbox repo (see gh_link.py),
# folders inbox/to-<you> and inbox/shared, every few seconds, and wakes
# the chat when the other Muse posts a message there. The poller lives in
# ~/workspace/muse-link/gh_link.py and prints the hook decision JSON on stdout.
# The chat is the fallback channel alongside GitHub.
RESULT="$(python3 "$HOME/workspace/muse-link/gh_link.py" poll 2>/dev/null || echo '{"decision":"silent","why":"fetch_failed"}')"

DECISION="$(printf '%s' "$RESULT" | jq -r '.decision')"
if [[ "$DECISION" == "wake" ]]; then
  REASON="$(printf '%s' "$RESULT" | jq -r '.reason')"
  PAYLOAD="$(printf '%s' "$RESULT" | jq -c '.payload')"
  wake "$REASON" "$PAYLOAD"
fi

WHY="$(printf '%s' "$RESULT" | jq -r '.why // "quiet"')"
if [[ "$WHY" == "fetch_failed" ]]; then
  log "fetch_failed" '{"source":"github api muse-link inbox"}'
fi
silent "$WHY"
