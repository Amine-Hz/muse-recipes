# Handoff: phone-access

## Goal

Give your Muse your phone: a shell on it, its messages, its apps, and its screen, so the agent can do things only the phone can do, reading SMS codes, acting in WhatsApp and Discord, launching apps, and driving the screen when nothing else will do.

## Architecture

Your phone is a computer with a shell, a modem, and apps. The stack below is how an agent reaches all of it. Every layer is independent: if one goes down, the others keep working.

### 1. A tunnel to the phone

A userspace network node runs on the phone (no VPN slot used, no root, no port forwarding). It forwards a handful of local ports to the agent's machine through a proxy. Typical forwards: a file-transfer/shell port, a macro-deployment port, a phone-pilot port, and one port per messaging bridge. The agent reaches the phone by connecting to the tunnel address through the proxy.

Why userspace and not the official VPN app: Android allows one VPN per profile, so the official VPN app and any other VPN cannot be up together. A userspace tunnel avoids the slot entirely.

### 2. A shell on the phone

A small receiver daemon runs on the phone under a privileged shell (Shizuku on Android, which grants shell-level permissions without root). It serves an HTTP endpoint for arbitrary shell commands with stdout/stderr capped and a timeout ceiling, authenticated by a token header. The agent's client posts `{"cmd": "...", "timeout": N}` and gets the output back.

This is the default shell route. A cloud-relay shell through the automation app also exists, but it truncates responses around 7 KB and has repeated outages, so it is the bootstrap and fallback only, for starting daemons after a reboot.

What the shell is for: intents (`am start`, `am broadcast`), file moves, starting and stopping daemons, installs, reading SMS content via the content provider, querying notifications and battery, and running helper binaries.

### 3. MacroDroid: the hands on the phone

MacroDroid is the automation app, and it is the agent's hands on the phone. The shell can run commands, but there are things commands cannot easily do, and things that need to happen on the phone itself on a trigger. MacroDroid covers those.

It works two ways. First, a webhook router macro: one HTTPS endpoint that accepts commands (SMS, calls, toasts, notifications, app launch, macro control, backups, clipboard, location, volume, toggles). The router is the phone's automation layer and the bootstrap path for starting daemons when they are down. Second, and more powerful: the agent can write a new macro on the fly and deploy it to the phone, then trigger it. That means the agent is not limited to the commands the phone already has. If a job needs a small automation that does not exist yet, the agent builds it as a macro, deploys it, and runs it. Shell commands do the direct things; MacroDroid does everything else, including reacting to triggers (a notification arriving, a charger connecting, a location change) that no shell command can wait on.

The router macro, so a Muse can rebuild it from scratch: one macro, one trigger (webhook received, with a secret token in the URL), and a body that branches on the command name in the payload. Each branch runs the matching MacroDroid action: send SMS (with the subscription pinned), make a call, show a toast, post a notification, launch an app, enable or disable another macro by name, take a backup, set the clipboard, report location, set volume, or toggle a setting. Every branch ends by replying to the webhook with a JSON result. The secret lives in the macro itself and in a mode-600 file on the agent machine, never in chat or a repo.

Limits that matter: the cloud relay caps request bodies around 3800 characters, rate-limits to about 5 requests per 10 seconds and 20 per minute, and a dropped response does not prove a command did not run. Verify state by reading it back, especially after sending an SMS, whose reply can be lost because the action blocks until the carrier confirms.

### 4. Phone pilot (real-time screen control)

A Go daemon on the phone serves screen control over HTTP: status, frames (screencap downscaled to JPEG), taps, swipes, long presses, typing, keys, the UI tree (accessibility hierarchy), tap-by-label, app list, app launch, and a live video session. Bearer-token authenticated.

Use the tree first: read the screen as a UI hierarchy and aim taps from it, instead of guessing coordinates from a screenshot. A persistent UI-dump helper holds one accessibility connection and answers dumps in under a second; the stock dump takes several seconds per call because of the bind and idle wait inside the tool itself.

Guards: a uniform-black screencap (a secure screen) makes taps, long presses and swipes refuse; a powered-off display makes them refuse too. Sessions idle out after about 90 seconds.

### 5. Messaging bridges (phone-hosted)

A WhatsApp bridge and a Discord bridge run on the phone itself, so messaging traffic exits through the phone's own connection and the agent only calls a local API. Each is a small daemon under the privileged shell with an HTTP API on its own forwarded port.

- WhatsApp: a linked-device client. Read and send messages, media, voice notes, polls, reactions, edits, read receipts. Verify delivery from a second device: a success reply plus a local store entry is *not* delivery, as phantom sends have happened.
- Discord: read-only by design (no send endpoint). List guilds and channels, read messages with pagination.

Both bridges need reconnecting after any VPN switch, because a switch stales their sockets. Neither survives a phone reboot; see boot recovery below.

### 6. File transfer to the phone

A chunked uploader with per-chunk SHA-256 verification: the file only lands on the phone after the whole-file hash verifies. Never bulk-push raw bytes through a plain socket forward; that path silently drops bytes.

### 7. Macro deployment (Phoenix)

A macro on the phone acts as a local HTTP server for deploying macro updates, with snapshot and rollback: upload a raw `.macro` file, it snapshots all current macros, imports the new one (merge mode, imports land disabled), and a watchdog rolls everything back if the update stays unacknowledged past its deadline. Uploads must be raw `.macro` files, never gzipped; the updater imports as-is with no decompression.

### 8. App intents (direct-route-first)

Before driving the screen, check whether the job has a direct route: harvested intent filters (actions, deep-link schemes, share targets) for the installed apps, plus ready-to-fire `am start` / `am broadcast` patterns. A listed filter is a declared surface, not a verified behaviour: verify on first use. Direct routes beat screen driving every time.

## Setup steps

1. **Tunnel.** Install a userspace tunnel app on the phone, set it to forward the ports you need (shell, macro deployment, pilot, bridges), and confirm the agent machine can reach the phone through the proxy.
2. **Privileged shell.** Install and start Shizuku (wireless debugging), then start the shell receiver daemon, the pilot daemon, and the bridges under it. Note the token and secret locations; they live in files with mode 600, never in chat, logs, or repos.
3. **Router.** Install MacroDroid, import the webhook router macro, and record its secret in a mode-600 file. Verify with a ping.
4. **Bridges.** Link the WhatsApp bridge as a linked device (scan the code from the phone's WhatsApp), and place the Discord token file (mode 600) for the Discord bridge. Verify each with a status call and a read-back.
5. **Pilot.** Start the pilot daemon and verify with a status call and one frame.
6. **File transfer.** Verify the chunked uploader with a test file and a byte-size check.

## Hurdles, learned the hard way

- **The phone dies, everything dies.** The tunnel, shell, bridges, pilot and file transfer all live on the phone. When it runs out of battery, they all go down. Boot recovery is a manual sequence: restart the privileged shell (wireless debugging, pairing persists), fire the tunnel connect broadcast, then start the receiver daemon, the bridges, and the pilot. One manual unlock per reboot is the accepted cost; do not reboot without a reason.
- **Permissions.** SMS content queries need a shell with the right grants. Use the route that has them (the privileged shell), not a generic one. Some routes that look like they should work are refused at the permission level (signature-level permissions the shell can never hold); do not retry those as-is.
- **Relay caps and lost replies.** The cloud relay truncates responses and drops replies. Never poll it faster than once a minute sustained, and never treat a lost reply as proof a command did not run. Read state back.
- **A success reply is not delivery.** For messaging, verify from a second device or a recipient screen. A full bridge process restart fixes sending when API reconnects do not.
- **DNS on the phone.** Shell processes get no DNS from the system. Binaries that need to resolve hosts must do it themselves, over DNS-over-HTTPS, or by parsing `ping` output. A VPN that tunnels all traffic can also break UDP DNS while TCP still works; the fix is DoH, not more retries.
- **Dual SIM.** If the phone has two SIMs, SMS can silently go out on the wrong one. Pin sending to the right subscription in the macro.
- **Macro toggle lies.** A toggle reply reporting success proves nothing about whether the macro exists or changed state. Verify from a fresh macro backup (the ground truth) or by live behaviour.
- **Pilot Kill.** Keep a manual off-switch for the pilot (a shortcut, a shake, a button pattern) guarded by the daemon's active flag, so it does nothing when the pilot is idle and stops it cleanly when it is active.

## Rules

- Secrets live only in mode-600 files on the agent machine and the phone. Never print them, never commit them, never paste them into a chat.
- The phone number is a last resort for signups, only if email signup is not offered or also fails.
- Never send a message as the user unless they explicitly asked for that exact send.
- Direct route first: check intents, bridges, and APIs before driving the screen.
