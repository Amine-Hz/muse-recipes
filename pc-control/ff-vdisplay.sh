#!/bin/bash
# Launch snap Firefox on a virtual display (Xvnc) with a dedicated profile.
# Usage: ff-vdisplay.sh <display-number> <profile-name> [firefox args, e.g. a URL]
# Example: ff-vdisplay.sh 99 auto-ff https://example.org
#
# The snap/GDK workaround: snapd forcibly sets GDK_BACKEND=wayland inside
# the snap, ignoring env passed to `snap run`, so the x11 override must be
# exported INSIDE the snap shell, and the raw binary must be exec'd.
# Xvnc needs `xhost +` on the display (run by vdisplay-start-disp.sh)
# for snap clients to connect.
N="$1"
PROFILE="$2"
shift 2
FF_ARGS="$*"
printf "%s\n" \
  "export GDK_BACKEND=x11 CLUTTER_BACKEND=x11" \
  "export DISPLAY=:$N MOZ_ENABLE_WAYLAND=0" \
  "unset WAYLAND_DISPLAY" \
  "exec /snap/firefox/current/usr/lib/firefox/firefox -no-remote -P $PROFILE $FF_ARGS" \
  | snap run --shell firefox
