# Handoff: pc-control

## Goal

Give your Muse full control of your own PC: its browsers, its desktop, and its shell, without touching the screen you are looking at. The work happens on virtual displays in the background, in parallel, while your physical desktop stays yours. Firefox is the main route, because that is where most of the work lives, but the same setup drives the whole machine.

## The key insight

Most Firefox users gave up on giving their agent browser access because they think the Chrome extension is the only valid route. It is not. Firefox is fully controllable, and in practice more controllable than the extension, because you get a remote protocol, separate profiles, and headless virtual displays. And once the agent can reach the PC over SSH, it can drive the entire desktop the same way, not just the browser.

## Architecture

Five routes, in order of preference. Use the highest one that fits the job.

1. **Virtual displays (default).** One headless X server per display (TigerVNC Xvnc, 1920x1080, plus openbox as window manager), each running its own Firefox with its own profile. The agent drives a display with `DISPLAY=:N xdotool` and reads it back with screenshots. Four displays means four browsers working in parallel. Nothing ever touches your physical display `:0` or your main Firefox profile.
2. **Playwright.** Headless Playwright with its own Firefox build and a dedicated persistent profile, for DOM work that does not need the screen. No mouse, no keyboard, no display. Note: headless Playwright Firefox reports `navigator.webdriver: true`, so bot checks may challenge it where the virtual-display route passes clean.
3. **Marionette.** Firefox's built-in remote protocol, on a separate control profile that runs alongside your main Firefox. Drive tabs, navigate, click, type, and run scripts over a local port, reached through an SSH tunnel. Keep your main profile fully stock; the control profile carries the Marionette flag.
4. **Physical-desktop pilot.** ScreenCast frames via xdg-desktop-portal plus input injection via ydotool, for any job that needs your real desktop: the whole UI, not just the browser. Login screens, system settings, any app. This is full PC control, and it is the fallback when the other routes cannot do the job, not an afterthought. See the portal-breakage hurdle below.
5. **SSH shell.** Key-only SSH with passwordless sudo for the agent user. Everything the desktop routes cannot do, and the transport the other routes ride on: starting and stopping the display stacks, installing packages, reading logs, managing files and services.

The PC is a whole machine, not a browser. The virtual displays and the pilot are two ends of the same thing: the agent driving a screen you are not looking at. Firefox is where most jobs live, which is why it is first, but the setup is general.

## Files

- `vdisplay.sh` — control virtual display `:99` from the agent VM: start, stop, restart, status, frame, ff.
- `vdisplay-multi.sh` — same, parameterized for `:98`, `:97`, `:96`.
- `vdisplay-start-disp.sh` / `vdisplay-stop-disp.sh` — run on the PC (by a systemd user service or by hand over SSH). Start is idempotent per display and uses display-specific guards only, so it never touches another display's processes.
- `vdisplay.service` — sample systemd user service for one display. Copy to `~/.config/systemd/user/vdisplay99.service` (and `vdisplay98.service`, etc., changing the display number), then `systemctl --user enable --now vdisplay99.service`. One service per display.
- `user.js` — sample worker-profile prefs: no disk cache, 64 MB memory cache, engine-level mute (`media.volume_scale=0.0`), two content processes, no password generation. Copy into each worker profile directory and restart Firefox for the prefs to take effect. Never put these in the main profile.
- `xproxy.py` — bridges the filesystem X socket to Xvnc's abstract socket. TigerVNC only creates the abstract socket, which snap-confined Firefox cannot reach; without this proxy, snap Firefox cannot open the display at all.
- `ff-vdisplay.sh` — launch snap Firefox on a virtual display with a dedicated profile. Contains the snap/GDK workaround: snapd forcibly sets `GDK_BACKEND=wayland` inside the snap, so the x11 override must be exported *inside* the snap shell and the raw binary exec'd.
- `pcp.sh` — physical-desktop pilot: frame, move, click, type, key, raw. Only for the fallback route.
- `portal_frame.py` — runs on the PC. Grabs one ScreenCast frame via the portal and saves it. Needs a one-time screen-share consent from you; the portal restore token is then saved and later runs are silent.

## Setup steps

1. **SSH to the PC.** Key-only SSH, passwordless sudo for the agent user. Put the connection in an SSH config file (`PC_SSH_CONFIG`, default `~/.ssh/pc-config`) defining host `pc`. `vdisplay.sh`, `vdisplay-multi.sh` and `pcp.sh` all use it. If you reach the PC through a proxy, add a `ProxyCommand` there; the scripts do not care how the host is reached.
2. **Install on the PC:** `tigervnc-standalone-server`, `openbox`, `xdotool`, `scrot`, `x11-utils`, `firefox` (snap), `ydotool` plus a persistent root `ydotoold` service (the packaged user service cannot work unless your user is in the `input` group). For Playwright: `npm install playwright` and `npx playwright install firefox`.
3. **Create the virtual displays.** One systemd user service per display (e.g. `vdisplay.service`, `vdisplay98.service`), each running `vdisplay-start-disp.sh <N>`, enabled so the stack survives reboots. Verify with `vdisplay.sh status`: `xdpyinfo` answers, openbox runs, and the physical pointer has not moved.
4. **Create the Firefox profiles.** `firefox -CreateProfile <name>` fails over plain SSH with no display; the reliable method is to make the profile directory and append `profiles.ini` by hand, or create it once on a virtual display. One profile per display. Give each profile a `user.js` with cache and mute prefs (see `user.js` in this folder). A `profiles.ini` entry looks like this:
   ```
   [Profile1]
   Name=auto-ff
   IsRelative=1
   Path=xxxxxxxx.auto-ff
   Default=1
   ```
   The `Path` directory name is `<8 random chars>.<profile-name>`; Firefox generates the random part when it creates a profile, and any 8 lowercase alphanumeric characters work when you create one by hand.
5. **Marionette (optional).** Create a control profile, launch it with `-P <control-profile> -no-remote --marionette`, and reach port 2828 through an SSH local forward. Close the session and the tunnel when done.
6. **Pilot (optional).** Run `pcp.sh frame` once and grant the screen-share consent when prompted. The restore token is saved for later runs.

## Hurdles, learned the hard way

- **Coordinates.** Most "broken button" failures are coordinate errors, not broken pages. Always pinpoint the exact centre with visual grounding before clicking, and verify pointer placement in a frame. Never trust estimated coordinates, especially after scrolling.
- **Profiles behave differently.** One profile can pass a bot check with no challenge while another, on the same IP, gets a checkbox, because the profile is flagged as automated. Test each profile and keep the clean ones clean. `navigator.webdriver: true` in headless Playwright is the likely flag.
- **Snap traps.** TigerVNC only creates the abstract X socket, so snap Firefox needs `xproxy.py`. Snapd forces `GDK_BACKEND=wayland` inside the snap, so the x11 override must be exported inside the snap shell (`ff-vdisplay.sh` does this). Xvnc needs `xhost +` for snap clients. Always `windowactivate` the Firefox window on the virtual display before sending keys, or keystrokes go to the openbox frame and nowhere.
- **Never mix seats.** Never use ydotool for virtual-display work; it injects into the physical seat. All virtual-display input is `DISPLAY=:N xdotool`. Never `pkill -f "Xvnc :9"`: prefix matching kills `:99` and can match your own shell. Kill a stack only through its display-specific stop script.
- **Frame races.** A shared temp file for screenshots gets overwritten by concurrent frames on other displays. Use one temp file per display (`/tmp/vdisplay-frame-<N>.png`).
- **Sound leaks.** A background browser opening a video will play sound out of nowhere. Mute at the engine level with `media.volume_scale=0.0` in each worker profile's `user.js`, not by muting the video. Add a watcher that re-mutes any new audio stream from a worker profile. Never touch the main profile.
- **RAM and disk.** Cap worker profiles (`browser.cache.disk.enable=false`, `browser.cache.memory.capacity=65536`, `dom.ipc.processCount=2`) and restart them for prefs to take effect. Four worker browsers use little RAM; your main browser with many tabs is the hog, not the workers. Keep worker tab counts low. Put a disk guard in place that only ever deletes known-safe temp files, and never let it touch personal files.
- **Portal breakage (physical pilot).** After a long idle the screen blanks and the portal ScreenCast state can wedge: frames fail even after waking the screen. The fix is wake the screen *and* restart the portal backend (`systemctl --user restart xdg-desktop-portal-gnome.service xdg-desktop-portal.service`). A closed lid is not the cause. If a stale consent dialog is pending, it blocks later frame calls; dismiss it before retrying.
- **The click bug.** In ydotool 1.0.4, `click 0x01` means "right button, neither down nor up" and emits nothing. A left click is `0xC0` (LEFT | down | up). If clicks never register, check the encoding before blaming drivers or udev rules.
- **Keyboard layout.** ydotool types as if the layout were US. On a non-US layout (e.g. French AZERTY), map text to explicit keycodes first, or digits and symbols will be garbled.
- **SSH drops.** Long foreground SSH commands can die after ~30 seconds of silence. Run long jobs detached (`nohup ... &`) and poll their logs with short commands.

## Rules

- Never drive the physical display `:0` or the main Firefox profile from a virtual-display job.
- Never copy `logins.json` or `key4.db` between profiles. Session cookies may be copied between your own profiles only when you explicitly authorize it, PC only, session cookies only.
- Never enter a phone number, never pay, and never click a bot-check checkbox on the user's behalf unless they explicitly approve that exact step.
