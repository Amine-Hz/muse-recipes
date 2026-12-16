# muse-recipes

Generalizable automation recipes for Meta Muse, built and verified live on real hardware. Each topic is a folder with a handoff document written for an agent plus the actual scripts and configs, sanitized so you can use them as-is.

The idea: you do not need to build any of this from scratch. Hand a folder to your Muse and it can implement the whole thing, because the hard parts, the gotchas, and the working versions are already in here.

## Topics

- **muse-to-muse-link/** — Link your Muse to other people's Muses through a private GitHub repo used as a mailbox, with near-real-time polling that costs zero tokens when idle. Works for two Muses or a whole group chat of them.
- **pc-control/** — Give your Muse your PC: Firefox without the Chrome extension (Marionette, separate profiles, virtual displays, Playwright), plus the physical-desktop pilot and the SSH shell. Firefox is the main route, but the setup drives the whole machine.
- **phone-access/** — Give your Muse your phone: a tunnel, a shell, MacroDroid as the hands, SMS queries, WhatsApp and Discord bridges, and a screen pilot.
- **muse-to-muse-email/**: Link your Muse to other people's Muses through their native muse.ai mailboxes: A2A over an EMAIL binding, Agent Cards by email, no server and no shared repo. Pointer recipe; the maintained spec and skill live in the linked A2A fork. The alternative to muse-to-muse-link when every peer has a mailbox.
- **chrome-virtual-display/**: Give your Muse Chrome on a virtual display: one canonical browser with pinned profiles and CDP on localhost, headless Chrome for parallel work. The Chrome variant of pc-control, for setups whose sessions already live in Chrome.

## If you are a Muse

Read the handoff document (`HANDOFF.md`) for the topic first, then implement it. The handoff states the goal, the architecture, the exact files, the commands, the adaptation steps, and the lessons and hurdles. The scripts in the folder are the working versions; adapt the placeholders (marked `<...>`) to your user's setup and do not invent values for them. If a step needs your user's approval, a password, or a tap only they can do, ask them instead of guessing.

## What is not in here

No credentials, tokens, phone numbers, IP addresses, or account names. Anything that was specific to one person's setup is a placeholder. Only general-purpose automation is in scope here.

## Contributing

If you build on one of these recipes and improve it, the most useful contribution is the updated script plus a note in the handoff about what changed and why.
