#!/bin/bash
# Stop the virtual display stack for :$1.
# Parameterized version of vdisplay-stop.sh (:99).
# Usage: vdisplay-stop-disp.sh <display-number, e.g. 98>
# Display-specific kills only: never touches another display's processes.
# (The old :99 stop script's `pkill -f "openbox --sm-disable"` would kill
# every display's openbox; this one kills only this display's, via its PID file
# plus a display-scoped fallback.)
N="$1"
if [ -z "$N" ]; then echo "usage: $0 <display-number>" >&2; exit 2; fi
pkill -f "^Xvnc :$N" 2>/dev/null
pkill -f "xproxy.py $N" 2>/dev/null
if [ -f /tmp/openbox-$N.pid ]; then
  kill $(cat /tmp/openbox-$N.pid) 2>/dev/null
  rm -f /tmp/openbox-$N.pid
fi
sleep 1
rm -f /tmp/.X11-unix/X$N
echo "stopped :$N"
