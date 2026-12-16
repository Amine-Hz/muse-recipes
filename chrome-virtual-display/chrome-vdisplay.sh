#!/usr/bin/env bash
# Canonical Chrome on a virtual display: start, stop, status, frame.
# Adapt the placeholders to your box. CDP stays on localhost only.
set -euo pipefail

DISPLAY_NUM="${VDISPLAY:-:20}"                 # virtual display, e.g. CRD session
CDP_PORT="${CDP_PORT:-<cdp-port>}"             # localhost CDP port
USER_DATA_DIR="${USER_DATA_DIR:-$HOME/<chrome-user-data-dir>}"
PROFILE="${PROFILE:-Default}"                  # pinned profile, always
PROXY="${PROXY:-}"                             # e.g. socks5://127.0.0.1:<egress-port>
CHROME="${CHROME:-google-chrome}"
FRAME="/tmp/chrome-vdisplay-frame${DISPLAY_NUM//:/-}.png"

cdp_up() { curl -fsS "http://127.0.0.1:${CDP_PORT}/json/version" >/dev/null 2>&1; }

case "${1:-status}" in
  start)
    if cdp_up; then echo "already up on CDP ${CDP_PORT}"; exit 0; fi
    args=(
      --user-data-dir="$USER_DATA_DIR"
      --profile-directory="$PROFILE"
      --remote-debugging-address=127.0.0.1
      --remote-debugging-port="$CDP_PORT"
      --mute-audio
      --no-first-run
    )
    [ -n "$PROXY" ] && args+=(--proxy-server="$PROXY")
    DISPLAY="$DISPLAY_NUM" nohup "$CHROME" "${args[@]}" about:blank \
      >/tmp/chrome-vdisplay.log 2>&1 &
    for _ in $(seq 1 30); do cdp_up && { echo "up: CDP ${CDP_PORT}, display ${DISPLAY_NUM}, profile ${PROFILE}"; exit 0; }; sleep 1; done
    echo "Chrome did not answer CDP; see /tmp/chrome-vdisplay.log" >&2; exit 1
    ;;
  stop)
    # Close via CDP so Chrome exits cleanly and releases the profile lock.
    curl -fsS "http://127.0.0.1:${CDP_PORT}/json/close" >/dev/null 2>&1 || true
    pkill -f "remote-debugging-port=${CDP_PORT}" || true
    echo "stopped"
    ;;
  status)
    if cdp_up; then
      curl -fsS "http://127.0.0.1:${CDP_PORT}/json/version"
      echo
      echo "tabs:"
      curl -fsS "http://127.0.0.1:${CDP_PORT}/json/list" \
        | python3 -c 'import json,sys; [print(" ", t.get("type"), t.get("url","")[:100]) for t in json.load(sys.stdin)]'
    else
      echo "down (no CDP answer on ${CDP_PORT})"; exit 1
    fi
    ;;
  frame)
    # One frame file per display, so concurrent captures never collide.
    DISPLAY="$DISPLAY_NUM" scrot -o "$FRAME"
    echo "$FRAME"
    ;;
  *)
    echo "usage: $0 {start|stop|status|frame}" >&2; exit 2
    ;;
esac
