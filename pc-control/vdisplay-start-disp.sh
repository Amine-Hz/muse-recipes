#!/bin/bash
# Start a virtual display stack for :$1 (Xvnc + xhost + socket proxy + openbox).
# Parameterized version of vdisplay-start.sh (:99). Idempotent per display.
# Usage: vdisplay-start-disp.sh <display-number, e.g. 98>
# Run by systemd --user vdisplay<N>.service, or by hand over SSH.
# Display-specific guards only: never touches another display's processes.
N="$1"
if [ -z "$N" ]; then echo "usage: $0 <display-number>" >&2; exit 2; fi
if ! pgrep -f "^Xvnc :$N" >/dev/null 2>&1; then
  nohup Xvnc :$N -geometry 1920x1080 -depth 24 -localhost yes >/tmp/xvnc$N.log 2>&1 &
fi
for i in $(seq 1 20); do
  xdpyinfo -display :$N >/dev/null 2>&1 && break
  sleep 0.5
done
DISPLAY=:$N xhost + >/dev/null 2>&1
if ! pgrep -f "xproxy.py $N" >/dev/null 2>&1; then
  nohup python3 $HOME/pc-pilot/xproxy.py $N >/tmp/xproxy$N.log 2>&1 &
fi
# openbox: display-specific check via the WM root property, not pgrep
# (pgrep "openbox --sm-disable" matches every display's openbox).
if ! DISPLAY=:$N xprop -root _NET_SUPPORTING_WM_CHECK 2>/dev/null | grep -q "window id"; then
  DISPLAY=:$N nohup openbox --sm-disable >/tmp/openbox$N.log 2>&1 &
  echo $! > /tmp/openbox-$N.pid
fi
sleep 1
xdpyinfo -display :$N | head -2
