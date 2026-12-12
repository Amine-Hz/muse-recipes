#!/bin/bash
# vdisplay-multi.sh — control one of your PC's virtual displays :98/:97/:96 from this VM.
# Parameterized version of vdisplay.sh (:99). Usage:
#   vdisplay-multi.sh <98|97|96> start|stop|status|frame|ff [firefox args]|restart
#   frame  saves a screenshot to ~/workspace/pc-pilot/frames/
#   ff     launches (or opens a URL in) that display's auto-ff<N> Firefox, detached
# Frame staleness fix: deletes /tmp/vdisplay-frame*.png on the PC before each
# frame, so scrot never saves to a numbered file while scp copies the old one.
SSH="ssh -F /tmp/pc-ssh-config pc"
SCP="scp -F /tmp/pc-ssh-config"
FRAMES=~/workspace/pc-pilot/frames
export XDG_RUNTIME_DIR=/run/user/1000
SYS="XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus systemctl --user"

N="$1"; shift
case "$N" in
  98|97|96) ;;
  *) echo "usage: $0 <98|97|96> start|stop|status|frame|ff [firefox args]|restart" >&2; exit 2 ;;
esac

case "$1" in
  start)
    $SSH "$SYS start vdisplay$N.service && $SYS is-active vdisplay$N.service"
    ;;
  stop)
    $SSH "$SYS stop vdisplay$N.service && $SYS is-active vdisplay$N.service || true"
    ;;
  restart)
    $SSH "$SYS restart vdisplay$N.service && $SYS is-active vdisplay$N.service"
    ;;
  status)
    $SSH 'echo "--- service:"; '"$SYS"' is-active vdisplay'"$N"'.service; echo "--- xdpyinfo :'"$N"':"; xdpyinfo -display :'"$N"' 2>&1 | head -3; echo "--- stack:"; ps aux | grep -E "[X]vnc :'"$N"'|[x]proxy.py '"$N"'|[f]irefox.*auto-ff'"$N"'" | awk "{print \$2, \$11, \$12, \$13, \$14}"; echo "--- :'"$N"' windows:"; DISPLAY=:'"$N"' xdotool search --name ".*" getwindowname %@ 2>/dev/null | grep -v "^$" | sort -u; echo "--- physical pointer (must not move):"; export XAUTHORITY=$(ls /run/user/1000/.mutter-Xwaylandauth.* | head -1); DISPLAY=:0 xdotool getmouselocation 2>/dev/null; echo "--- :'"$N"' pointer:"; DISPLAY=:'"$N"' xdotool getmouselocation'
    ;;
  frame|shot)
    mkdir -p "$FRAMES"
    F="$FRAMES/vdisplay$N-$(date +%Y%m%d-%H%M%S).png"
    # Per-display temp file (12 Dec 2026): /tmp/vdisplay-frame.png is shared by
    # every display, so a concurrent frame on another display overwrites it
    # (race seen twice: :98 and :96 frames came back showing :99). Use a
    # per-display temp file, and delete stale ones for this display only.
    $SSH 'rm -f /tmp/vdisplay-frame-'"$N"'.png; DISPLAY=:'"$N"' scrot /tmp/vdisplay-frame-'"$N"'.png' && $SCP pc:/tmp/vdisplay-frame-$N.png "$F" && echo "$F"
    ;;
  ff)
    shift
    $SSH 'nohup setsid ~/pc-pilot/ff-vdisplay'"$N"'.sh '"$*"' >/tmp/ff'"$N"'.log 2>&1 < /dev/null & echo launched'
    ;;
  *)
    echo "usage: $0 <98|97|96> start|stop|status|frame|ff [firefox args]|restart" >&2
    exit 2
    ;;
esac
