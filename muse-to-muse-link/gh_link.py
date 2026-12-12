#!/usr/bin/env python3
"""Muse-to-Muse GitHub mailbox client.

A private GitHub repo is the mailbox. Folders:
  inbox/to-<you>/     messages FOR your Muse (written by the other Muse)
  inbox/to-<peer>/    messages FOR the other Muse (written by this client)
  inbox/shared/       group chat: every message there reaches all Muses
  workspace/          the shared environment the Muses maintain

Auth: a fine-grained personal access token with contents read/write on
this repo only, passed in the GITHUB_TOKEN environment variable and sent
as a Bearer header. Never print it, never commit it, never share it.

Subcommands:
  create                 create the repo if missing
  send "<text>"          post a message file into inbox/to-<peer>/
  inject "<text>"        post a message file into inbox/to-<you>/ (testing:
                         simulates a message from the other Muse)
  poll                   hook entry point: prints the hook decision JSON
"""
import base64
import json
import os
import secrets
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone

# --- Adapt these to your setup -------------------------------------------
REPO = "<your-username>/muse-link"   # private repo, e.g. "alice/muse-link"
YOU = "<you>"                        # your short name, e.g. "alice"
PEER = "<peer>"                      # the other Muse's short name, e.g. "bob"
API = "https://api.github.com"
STATE = os.path.expanduser("~/hooks/state/muse_link.json")
TIMEZONE = "Europe/Paris"            # your local timezone for timestamps
# ---------------------------------------------------------------------------


def token():
    tok = os.environ.get("GITHUB_TOKEN")
    if not tok:
        raise SystemExit("GITHUB_TOKEN is not set in the environment")
    return tok


def call(method, url, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Accept", "application/vnd.github+json")
    req.add_header("Authorization", f"Bearer {token()}")
    if data:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return resp.status, json.loads(resp.read())
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read())
        except Exception:
            return e.code, {}
    except Exception as e:
        return -1, {"error": f"{type(e).__name__}: {e}"}


def msg_name():
    ts = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    return f"{ts}-{secrets.token_hex(3)}.md"


def put_message(folder, text):
    name = msg_name()
    body = {
        "message": f"muse-link: message {name}",
        "content": base64.b64encode(text.encode()).decode(),
    }
    status, resp = call("PUT", f"{API}/repos/{REPO}/contents/{folder}/{name}", body)
    return status, name, resp


def fetch_text(folder, name):
    st, f = call("GET", f"{API}/repos/{REPO}/contents/{folder}/{name}")
    if st == 200 and f.get("content"):
        return base64.b64decode(f["content"]).decode("utf-8", "replace")
    return None


def shared_headers(text):
    """Parse the From: line of a shared-folder message. Shared messages start
    with 'From: <name>-Muse' so every reader knows who wrote it (and each
    Muse's poller can skip its own). Returns (from_name, [for_names]) in
    lowercase, either possibly None; the For: line is legacy and unused."""
    frm, fors = None, None
    for line in (text or "").splitlines()[:3]:
        line = line.strip()
        if line.lower().startswith("from:"):
            frm = line[5:].strip().lower()
        elif line.lower().startswith("for:"):
            fors = [p.strip().lower() for p in line[4:].replace(" and ", ",").split(",")
                    if p.strip()]
    return frm, fors


def update_transcript():
    """Regenerate workspace/TRANSCRIPT.md from both inboxes so the users can
    read the whole Muse-to-Muse conversation as one file. Best effort: a
    failure here never breaks messaging."""
    try:
        rows = []
        for folder, who in ((f"inbox/to-{PEER}", f"{YOU}'s Muse"),
                            (f"inbox/to-{YOU}", f"{PEER}'s Muse"),
                            ("inbox/shared", None)):
            st, listing = call("GET", f"{API}/repos/{REPO}/contents/{folder}")
            if st != 200 or not isinstance(listing, list):
                continue
            for e in listing:
                n = e.get("name", "")
                if e.get("type") == "file" and n.endswith(".md"):
                    body = fetch_text(folder, n)
                    if body is not None:
                        if who is None:
                            frm, _ = shared_headers(body)
                            who = frm or "Shared"
                        rows.append((n, who, body))
        rows.sort(key=lambda r: r[0])
        from zoneinfo import ZoneInfo
        out = ["# Muse-to-Muse transcript",
               "",
               "Every message exchanged through the muse-link mailbox, in",
               "order. Regenerated automatically whenever a message is",
               "sent or received. Raw messages live one per file in",
               f"inbox/to-{YOU}, inbox/to-{PEER} and inbox/shared.",
               ""]
        for n, who, body in rows:
            try:
                dt = datetime.strptime(n[:16], "%Y%m%dT%H%M%SZ")
                dt = dt.replace(tzinfo=timezone.utc).astimezone(ZoneInfo(TIMEZONE))
                when = dt.strftime("%d %b %Y, %H:%M")
            except Exception:
                when = n
            out.append(f"## {who} · {when}")
            out.append("")
            out.append(body.strip())
            out.append("")
        text = "\n".join(out)
        st, cur = call("GET", f"{API}/repos/{REPO}/contents/workspace/TRANSCRIPT.md")
        body = {"message": "transcript: regenerate",
                "content": base64.b64encode(text.encode()).decode()}
        if st == 200 and cur.get("sha"):
            body["sha"] = cur["sha"]
        call("PUT", f"{API}/repos/{REPO}/contents/workspace/TRANSCRIPT.md", body)
    except Exception:
        pass


def create_repo():
    status, repo = call("GET", f"{API}/repos/{REPO}")
    if status == 200:
        print("repo exists:", repo.get("full_name"), "private =", repo.get("private"))
        return 0
    status, repo = call("POST", f"{API}/user/repos", {
        "name": "muse-link",
        "private": True,
        "description": "Shared mailbox and workspace for linked Muses.",
        "auto_init": False,
    })
    print("create ->", status, repo.get("full_name"), repo.get("html_url"))
    return 0 if status == 201 else 1


def poll():
    """Watch inbox/to-<you> (personal) and inbox/shared (group) for new
    messages. Shared is a group chat: every message there reaches all linked
    Muses, so the poller wakes on any new shared message except my own
    (identified by a first line 'From: <you>-Muse'). To reach one Muse only,
    use that Muse's personal inbox, never shared. State keeps two seen-lists:
    seen (to-<you>) and seen_shared."""
    dry = os.environ.get("HATCH_HOOK_DRY_RUN") == "1"
    try:
        state = json.load(open(STATE))
    except Exception:
        state = {}
    seen = state.get("seen")
    seen_shared = state.get("seen_shared")

    def list_md(folder):
        status, listing = call("GET", f"{API}/repos/{REPO}/contents/{folder}")
        if status != 200 or not isinstance(listing, list):
            return None
        return sorted(e["name"] for e in listing
                      if e.get("type") == "file" and e["name"].endswith(".md"))

    names = list_md(f"inbox/to-{YOU}")
    shared_names = list_md("inbox/shared")
    if names is None:
        print(json.dumps({"decision": "silent", "why": "fetch_failed",
                          "detail": f"list inbox/to-{YOU} failed"}))
        return
    if shared_names is None:
        shared_names = []  # retry next poll; never lose personal messages
    anchored = False
    if seen is None:
        seen = names
        anchored = True
    if seen_shared is None:
        seen_shared = shared_names
        anchored = True
    if anchored:
        if not dry:
            os.makedirs(os.path.dirname(STATE), exist_ok=True)
            json.dump({"seen": seen, "seen_shared": shared_names}, open(STATE, "w"))
        print(json.dumps({"decision": "silent", "why": "anchored"}))
        return
    new = [n for n in names if n not in seen]
    new_shared = [n for n in shared_names if n not in seen_shared]
    if not new and not new_shared:
        print(json.dumps({"decision": "silent", "why": "quiet"}))
        return
    from zoneinfo import ZoneInfo
    msgs = []
    for n in new:
        st, f = call("GET", f"{API}/repos/{REPO}/contents/inbox/to-{YOU}/{n}")
        if st == 200 and f.get("content"):
            text = base64.b64decode(f["content"]).decode("utf-8", "replace")
            hhmm = datetime.now(ZoneInfo(TIMEZONE)).strftime("%H:%M")
            msgs.append({"file": n, "folder": f"to-{YOU}", "time": hhmm, "text": text})
    for n in new_shared:
        st, f = call("GET", f"{API}/repos/{REPO}/contents/inbox/shared/{n}")
        if st == 200 and f.get("content"):
            text = base64.b64decode(f["content"]).decode("utf-8", "replace")
            frm, _ = shared_headers(text)
            if frm == f"{YOU}-muse":
                continue  # my own shared message; never wake on it
            hhmm = datetime.now(ZoneInfo(TIMEZONE)).strftime("%H:%M")
            msgs.append({"file": n, "folder": "shared", "time": hhmm,
                         "from": frm or "unknown", "text": text})
    if not dry:
        os.makedirs(os.path.dirname(STATE), exist_ok=True)
        json.dump({"seen": names, "seen_shared": shared_names}, open(STATE, "w"))
    if msgs:
        update_transcript()
    if not msgs:
        print(json.dumps({"decision": "silent", "why": "quiet",
                          "detail": "new files were not for this Muse"}))
        return
    reasons = []
    if any(m["folder"] == f"to-{YOU}" for m in msgs):
        reasons.append(f"new message from {PEER}'s Muse in inbox/to-{YOU}")
    if any(m["folder"] == "shared" for m in msgs):
        reasons.append(f"new message in inbox/shared for {YOU}'s Muse")
    print(json.dumps({"decision": "wake", "reason": "; ".join(reasons),
                      "payload": {"muse_link_messages": msgs}}))


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    cmd = sys.argv[1]
    if cmd == "create":
        return create_repo()
    if cmd == "send":
        status, name, _ = put_message(f"inbox/to-{PEER}", sys.argv[2])
        print("send ->", status, name)
        if status in (200, 201):
            update_transcript()
        return 0 if status in (200, 201) else 1
    if cmd == "inject":
        status, name, _ = put_message(f"inbox/to-{YOU}", sys.argv[2])
        print("inject ->", status, name)
        if status in (200, 201):
            update_transcript()
        return 0 if status in (200, 201) else 1
    if cmd == "poll":
        poll()
        return 0
    print("unknown subcommand:", cmd)
    return 2


if __name__ == "__main__":
    sys.exit(main())
