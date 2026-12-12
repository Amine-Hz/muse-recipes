#!/usr/bin/env python3
"""Grab one frame from the user's real Wayland session via the
xdg-desktop-portal ScreenCast API (PipeWire), for Muse's pc-pilot.

First run shows GNOME's screen-share consent dialog; with
persist_mode=2 the returned restore token is saved and later runs
need no dialog. Output: a PPM image (trivially convertible) plus a
JSON status line on stdout.

Env required (SSH sessions do not inherit them):
  DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
  XDG_RUNTIME_DIR=/run/user/1000
"""
import json
import os
import sys

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")
gi.require_version("Gst", "1.0")
from gi.repository import Gio, GLib, Gst  # noqa: E402

BASE = os.path.expanduser("~/pc-pilot")
TOKEN_FILE = os.path.join(BASE, "restore_token")
OUT_FILE = os.path.join(BASE, "frame.png")
PORTAL = "org.freedesktop.portal.Desktop"
OBJ = "/org/freedesktop/portal/desktop"
SC = "org.freedesktop.portal.ScreenCast"
REQ_IFACE = "org.freedesktop.portal.Request"

bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
loop = GLib.MainLoop()
state = {"session": None, "streams": None, "token": None, "error": None}


def sender_tag():
    name = bus.get_unique_name()  # like ":1.234"
    return name.replace(":", "").replace(".", "_")


def request_path(token):
    return f"/org/freedesktop/portal/desktop/request/{sender_tag()}/{token}"


def portal_call(iface, method, params, token, on_response):
    """Subscribe to the Request Response signal, then invoke the
    portal method (which returns immediately with the request path)."""
    path = request_path(token)

    def _on_signal(conn, sender, obj_path, iface_name, signal_name, args):
        if obj_path != path:
            return
        code, results = args.unpack()
        bus.signal_unsubscribe(sub_id[0])
        on_response(code, results)

    sub_id = [bus.signal_subscribe(
        PORTAL, REQ_IFACE, "Response", path, None,
        Gio.DBusSignalFlags.NONE, _on_signal)]
    bus.call_sync(PORTAL, OBJ, iface, method, params,
                  None, Gio.DBusCallFlags.NONE, -1, None)


def fail(msg):
    state["error"] = msg
    loop.quit()


def step_start(session):
    token = "pcp3"
    opts = {"handle_token": GLib.Variant("s", token)}

    def on_response(code, results):
        if code != 0:
            fail(f"Start response code {code}")
            return
        state["streams"] = results.get("streams", [])
        tok = results.get("restore_token")
        if tok:
            state["token"] = tok
            with open(TOKEN_FILE, "w") as f:
                f.write(tok)
        if not state["streams"]:
            fail("Start returned no streams")
            return
        grab_frame(session)

    portal_call(SC, "Start",
                GLib.Variant("(osa{sv})", (session, "", opts)),
                token, on_response)  # opts is a plain dict on purpose


def step_select(session):
    token = "pcp2"
    opts = {
        "handle_token": GLib.Variant("s", token),
        "types": GLib.Variant("u", 1),          # MONITOR
        "multiple": GLib.Variant("b", False),
        "cursor_mode": GLib.Variant("u", 1),    # embedded cursor
        "persist_mode": GLib.Variant("u", 2),   # persist until revoked
    }
    if os.path.exists(TOKEN_FILE):
        with open(TOKEN_FILE) as f:
            saved = f.read().strip()
        if saved:
            opts["restore_token"] = GLib.Variant("s", saved)

    def on_response(code, results):
        if code != 0:
            fail(f"SelectSources response code {code}")
            return
        step_start(session)

    portal_call(SC, "SelectSources",
                GLib.Variant("(oa{sv})", (session, opts)),
                token, on_response)


def step_create():
    token = "pcp1"
    opts = {
        "handle_token": GLib.Variant("s", token),
        "session_handle_token": GLib.Variant("s", "pcpsession"),
    }

    def on_response(code, results):
        if code != 0:
            fail(f"CreateSession response code {code}")
            return
        session = results.get("session_handle")
        state["session"] = session
        step_select(session)

    portal_call(SC, "CreateSession",
                GLib.Variant("(a{sv})", (opts,)), token, on_response)


def grab_frame(session):
    # OpenPipeWireRemote returns a unix fd; needs the fd-list call.
    params = GLib.Variant("(oa{sv})", (session, {}))
    result, fd_list = bus.call_with_unix_fd_list_sync(
        PORTAL, OBJ, SC, "OpenPipeWireRemote", params, None,
        Gio.DBusCallFlags.NONE, -1, None, None)
    (handle,) = result.unpack()
    fd = fd_list.get(0)
    node_id = state["streams"][0][0]

    # Hand the fd to a one-shot gst-launch process (the PyGObject
    # appsink binding on this system lacks try_pull_sample).
    import struct
    import subprocess

    cmd = ["gst-launch-1.0", "-q",
           "pipewiresrc", f"fd={fd}", f"path={node_id}",
           "num-buffers=1", "!",
           "videoconvert", "!", "pngenc", "!",
           "filesink", f"location={OUT_FILE}"]
    try:
        r = subprocess.run(cmd, pass_fds=(fd,), capture_output=True,
                           text=True, timeout=30)
    except subprocess.TimeoutExpired:
        fail("gst-launch frame capture timed out")
        return
    if r.returncode != 0 or not os.path.exists(OUT_FILE):
        fail(f"gst-launch failed: {r.stderr.strip()[:200]}")
        return
    with open(OUT_FILE, "rb") as f:
        ihdr = f.read(24)
    w, h = struct.unpack(">II", ihdr[16:24])
    print(json.dumps({"ok": True, "width": w, "height": h,
                      "file": OUT_FILE,
                      "token_saved": bool(state["token"])}))
    loop.quit()


def main():
    os.makedirs(BASE, exist_ok=True)
    GLib.timeout_add_seconds(300, lambda: (fail("timeout"), True)[1])
    step_create()
    loop.run()
    if state["error"]:
        print(json.dumps({"ok": False, "error": state["error"]}))
        sys.exit(1)


if __name__ == "__main__":
    main()
