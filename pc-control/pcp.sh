#!/bin/bash
# pc-pilot: manual control of your PC's physical screen.
# Frames come from the xdg-desktop-portal ScreenCast API (PipeWire)
# via ~/pc-pilot/portal_frame.py on the PC (restore token saved there
# after your one-time consent; frames are silent afterwards); input goes
# through ydotool/ydotoold (uinput, works on Wayland). Transport is SSH
# to the PC; set PC_SSH_CONFIG to your SSH config for reaching it
# (see HANDOFF.md for the shape of that config).
#
# Usage:
#   pcp.sh frame                 grab a frame to /tmp/pcp-frame.png
#   pcp.sh move X Y              absolute mouse move (frame is 1366x768)
#   pcp.sh click [X Y]           left click, optionally after moving
#   pcp.sh type TEXT             type text
#   pcp.sh key CODES...          raw ydotool key spec, e.g. 125:1 125:0
#   pcp.sh raw SSH_COMMAND...    run an arbitrary command on the PC
set -euo pipefail

SSHCFG="${PC_SSH_CONFIG:-$HOME/.ssh/pc-config}"
# The SSH config must define host `pc` with HostName, User, IdentityFile
# and UserKnownHostsFile. Create it yourself; never commit it to a repo.

ENV="DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus XDG_RUNTIME_DIR=/run/user/1000"
# ydotoold socket lives at /run/ydotool.sock (NOT /run/user/1000: that
# tmpfs is torn down and recreated across logouts, which orphaned the
# socket while the daemon kept running). Self-heal: if the socket file
# is missing, restart the daemon once.
YDO='YDOTOOL_SOCKET=/run/ydotool.sock ydotool'
HEAL='[ -S /run/ydotool.sock ] || sudo -n systemctl restart ydotoold.service; sleep 0.5;'

case "${1:-}" in
  frame)
    ssh -F "$SSHCFG" pc "$ENV timeout 60 python3 ~/pc-pilot/portal_frame.py" >/dev/null
    scp -q -F "$SSHCFG" pc:pc-pilot/frame.png /tmp/pcp-frame.png
    echo /tmp/pcp-frame.png
    ;;
  move)
    ssh -F "$SSHCFG" pc "$HEAL $YDO mousemove --absolute -x $2 -y $3"
    ;;
  click)
    if [ $# -ge 3 ]; then
      ssh -F "$SSHCFG" pc "$HEAL $YDO mousemove --absolute -x $2 -y $3"
      sleep 0.3
    fi
    # ydotool 1.0.4 click encoding: 0x00=LEFT, 0x40=down, 0x80=up, so a left
    # click is 0xC0. The old 0x01 meant "right button, neither down nor up"
    # and emitted NOTHING, which is why clicks never registered.
    ssh -F "$SSHCFG" pc "$YDO click 0xC0"
    ;;
  type)
    shift
    ssh -F "$SSHCFG" pc "$HEAL $YDO type --key-delay 12 $(printf '%q' "$*")"
    ;;
  key)
    shift
    ssh -F "$SSHCFG" pc "$HEAL $YDO key $*"
    ;;
  raw)
    shift
    ssh -F "$SSHCFG" pc "$*"
    ;;
  *)
    echo "usage: pcp.sh frame|move X Y|click [X Y]|type TEXT|key CODES...|raw CMD" >&2
    exit 2
    ;;
esac
