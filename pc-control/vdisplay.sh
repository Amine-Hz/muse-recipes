#!/bin/bash
# vdisplay.sh — control your PC's virtual display :99 (Xvnc) from this VM.
#
# The :99 stack on the PC (see ~/pc-pilot/vdisplay-start-disp.sh there):
#   Xvnc :99 -geometry 1920x1080 -depth 24 -localhost yes
#   x99-proxy.py  (bridges /tmp/.X11-unix/X99 to Xvnc's abstract socket;
#                  TigerVNC only creates the abstract socket for :99)
#   openbox --sm-disable  (window manager on :99)
#   Firefox: snap, profile auto-ff, launched via ~/pc-pilot/ff-vdisplay.sh
#
# Gotchas baked in here:
# - snapd forces GDK_BACKEND=wayland inside the snap, so snap Firefox can
#   only open :99 when GDK_BACKEND=x11 is exported INSIDE the snap shell
#   (ff-vdisplay.sh does that via `snap run --shell firefox`).
# - Xvnc :99 needs `xhost +` (access control disabled) for snap clients.
# - Always windowactivate the Firefox window on :99 before sending keys:
#   focus otherwise sits on the openbox frame and keystrokes go nowhere.
# - NEVER use ydotool for :99 work (it injects into the physical seat).
#   All :99 input is `DISPLAY=:99 xdotool ...`; the physical display :0
#   is only ever read (getmouselocation / window list), never driven.
# - The physical pointer must stay at its baseline; verify with `status`.
#
# Usage: vdisplay.sh start|stop|status|frame|ff [firefox args]|restart
#   frame  saves a :99 screenshot to ~/workspace/pc-pilot/frames/
#   ff     launches (or opens a URL in) the :99 auto-ff Firefox, detached

SSH="ssh -F /tmp/pc-ssh-config pc"
SCP="scp -F /tmp/pc-ssh-config"
FRAMES=~/workspace/pc-pilot/frames
export XDG_RUNTIME_DIR=/run/user/1000
SYS="XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus systemctl --user"

case "$1" in
  start)
    $SSH "$SYS start vdisplay.service && $SYS is-active vdisplay.service"
    ;;
  stop)
    $SSH "$SYS stop vdisplay.service && $SYS is-active vdisplay.service || true"
    ;;
  restart)
    $SSH "$SYS restart vdisplay.service && $SYS is-active vdisplay.service"
    ;;
  status)
    $SSH 'echo "--- service:"; '"$SYS"' is-active vdisplay.service; echo "--- xdpyinfo :99:"; xdpyinfo -display :99 2>&1 | head -3; echo "--- stack:"; ps aux | grep -E "[X]vnc :99|[o]penbox|[x]99-proxy|[f]irefox.*auto-ff" | awk "{print \$2, \$11, \$12, \$13, \$14}"; echo "--- :99 windows:"; DISPLAY=:99 xdotool search --name ".*" getwindowname %@ 2>/dev/null | grep -v "^$" | sort -u; echo "--- physical pointer (must not move):"; export XAUTHORITY=$(ls /run/user/1000/.mutter-Xwaylandauth.* | head -1); DISPLAY=:0 xdotool getmouselocation 2>/dev/null; echo "--- :99 pointer:"; DISPLAY=:99 xdotool getmouselocation'
    ;;
  frame|shot)
    mkdir -p "$FRAMES"
    F="$FRAMES/vdisplay-$(date +%Y%m%d-%H%M%S).png"
    # Per-display temp file (12 Dec 2026): /tmp/vdisplay-frame.png was shared by
    # every display, so a concurrent frame on another display overwrote it
    # (race seen twice). Use a per-display temp file; delete stale ones for
    # this display only, and never a bare /tmp/vdisplay-frame.png again.
    $SSH 'rm -f /tmp/vdisplay-frame-99.png; DISPLAY=:99 scrot /tmp/vdisplay-frame-99.png' && $SCP pc:/tmp/vdisplay-frame-99.png "$F" && echo "$F"
    ;;
  ff)
    shift
    $SSH 'nohup setsid ~/pc-pilot/ff-vdisplay.sh '"$*"' >/tmp/ff99.log 2>&1 < /dev/null & echo launched'
    ;;
  *)
    echo "usage: $0 start|stop|restart|status|frame|ff [firefox args]" >&2
    exit 2
    ;;
esac
