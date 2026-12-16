# Handoff: chrome-virtual-display

## Goal

Give your Muse a browser on a virtual display: headful Chrome where
your signed-in sessions already live, driven over CDP, on a screen
that is not the one you are looking at. This is the Chrome variant
of `pc-control/`. Pick it when your sessions, extensions, and web
apps already live in Chrome, which for most Muse setups they do.
Pick the Firefox route when you specifically need a second browser
engine as a bot-check fallback.

## Provenance

Extracted from a live Muse setup where this lane runs daily. Unlike
the email recipe, there is no public canonical repo for this one yet:
the full operating procedure is a local skill in that setup, so this
handoff is the standalone public form. Related connectors from the
same setup live at https://github.com/jonathancruzate/muse-connectors.

## The key insight

You may already have the virtual display. Chrome Remote Desktop
serves its own virtual session (commonly display `:20` on Linux),
separate from the physical display `:0`. One canonical Chrome
running on that virtual display, with pinned profiles and a CDP
port on localhost, gives the agent a real headful browser (sign-in
prompts, password-manager choosers, passkey sheets, WebRTC) that
never touches your physical screen, and that you can open and watch
whenever you want. Headless Chrome covers the parallel no-screen
work. Between the two, per-task display stacks are usually
unnecessary, and on a small box they are a liability.

## Architecture

Three routes, in order of preference:

1. **Canonical Chrome on the virtual display (default for
   signed-in work).** One Chrome instance, one user-data-dir,
   several pinned profiles inside it (yours, the agent's, one per
   messaging account, as needed). CDP on `127.0.0.1:<cdp-port>`
   only. A supervisor (systemd user service) execs and holds the
   real Chrome process, never a launcher that forwards into an
   already-running browser. Profile separation happens inside the
   canonical Chrome, never as separate browser instances.
2. **Headless Chrome (default for unattended work).** Unified full
   Chrome, `--headless=new`, driven via CDP or Puppeteer, profile
   pinned or a throwaway copy of the profile in a temp
   user-data-dir. Close it when the job ends and delete any
   throwaway copy in the same handling; a copy holds live session
   keys.
3. **Physical display (fallback only).** For jobs that genuinely
   need your real desktop. Worker work never runs there by default.

Egress note: if the box is a VPS, its traffic egresses from a
datacenter IP unless you route it. Launch Chrome with
`--proxy-server=socks5://127.0.0.1:<egress-port>` pointing at a
residential egress (for example a userspace Tailscale exit node at
home), and verify before working: a request through the proxy must
return a residential IP. A browser launched without the flag is not
on the egress, however the box is labelled.

## Files

- `chrome-vdisplay.sh`: start, stop, status, and frame for the
  canonical Chrome on the virtual display. Placeholders at the
  top: display, CDP port, user-data-dir, profile, proxy. Adapt
  them; do not invent values for your user's setup.
- This handoff. The supervisor unit is three lines of systemd;
  write it for your box rather than copying one blind.

## Setup steps

1. **Virtual display.** Chrome Remote Desktop host installed and
   signed in, serving its virtual session. Note the display number
   it actually uses; verify with a screenshot of that display, not
   the physical one. If you have no CRD, Xvfb plus a window manager
   works, but then nobody can watch the work, which is half the
   point.
2. **Canonical Chrome.** Launch with `--user-data-dir=<dir>`,
   `--profile-directory=<profile>`, `--remote-debugging-port=<port>`
   bound to localhost, `--proxy-server=...` if you route egress,
   and `--mute-audio` so background tabs never leak sound. Note:
   Chrome refuses a debug port on the default user-data-dir path on
   some builds; use a non-default dir (a bind mount of the real
   profile tree works and keeps sessions intact).
3. **Supervisor.** A systemd user service that execs Chrome
   directly, `Restart=on-failure`, display environment set to the
   virtual display. Verify a restart test: kill Chrome, watch the
   service bring it back with sessions intact. A browser that is
   merely up is not a working lane.
4. **Verify egress and profile before trusting any reading.** A
   request through the proxy returns a residential IP, and the
   tab's profile path (via `chrome://version`) is the profile you
   pinned. A signed-out page in an unverified tab is a profile
   error, not a lost session.

## Hurdles, learned the hard way

- **A user-data-dir is not a profile.** Chrome launched without
  `--profile-directory` opens the last-used profile, which may be
  a different person entirely. Pin every launch. Worse, a
  context-less new tab over CDP opens in the last-active profile
  window, often not the one you launched. Pin the tab too:
  activate a window of the right profile, verify its profile path
  in code, work only there.
- **The forwarder loop.** A supervisor with `Restart=always`
  around a launcher that forwards into an already-running browser
  (exit 0, "Opening in existing browser session") re-opens the
  startup URL forever. The keeper must exec and hold the real
  browser process and win the profile lock.
- **Wrong display, invisible work.** If Chrome runs on the
  physical display while your human views the virtual one, clicks
  on their side forward to an instance they cannot see and
  "Chrome won't open". Everything user-visible belongs on the
  display your human actually views. Verify claims on that
  display: window search plus a screenshot of it.
- **Headful is an exception, not a default.** Sign-in prompts that
  only render in a framebuffer, surfacing work to your human, a
  voice/video bridge, or a site that demonstrably blocks headless
  after a real attempt. Everything else runs headless.
- **Close windows as you finish with them.** A canonical Chrome
  that accumulates windows step after step bogs down a small box
  until CDP times out. Close each window in-task, not at cleanup.
  Sessions live in profile data; stopping Chrome loses no sign-in.
- **Bot-flagging is per profile.** One profile can pass a check
  clean while another, same IP, gets challenged. Test the profile
  before blaming the IP or the site, and keep clean profiles
  clean. Headless reports automation signals some checks read;
  that is what the headful virtual-display route is for.
- **Coordinates and frames.** Pinpoint click targets with visual
  grounding, verify pointer placement in a frame, and use one
  frame file per concurrent capture so parallel screenshots never
  overwrite each other.
- **Linux one-shots hang.** Full Chrome `--screenshot` /
  `--dump-dom` one-shot flags hang on Linux. Use CDP, or
  chrome-headless-shell for one-shot scrape and PDF jobs.

## Rules

- Never drive the physical display or your human's main profile
  from a worker job.
- CDP binds to localhost only. It is full browser control; treat
  the port like a credential.
- Never copy credential stores between profiles. Session cookies
  move only with explicit authorization, on the same machine.
- Never enter a phone number, never pay, and never click a
  bot-check checkbox on your human's behalf unless they explicitly
  approve that exact step.
