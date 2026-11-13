# Aquarium — a Roku screensaver

A slowly panning, photoreal tropical fish tank for Roku TVs. The fish (neon
tetras, guppies, a betta, angelfish, discus, clown loaches) swim in 3D and are
seen from every angle: each species is a set of sprite sheets rendered from a 3D
model, drawn with the Roku 2D API (`roScreen`) at 60 fps.

Target: Roku Ultra 4660X on Roku OS 16 (any Roku with the 2D API should work).

## Install (sideload)

Roku OS 16 lists a sideloaded screensaver only from a package that is nothing
but a screensaver, and a Roku holds one sideloaded package at a time.

1. Put the Roku in Developer Mode (Home ×3, Up ×2, Right, Left, Right, Left, Right).
2. `make package` → `build/aquarium-screensaver.zip`, then upload it at
   `http://<roku-ip>/` — or `make install ROKU=<roku-ip>` with the dev-installer
   password in `~/.roku.pwd`. Install over the existing package; deleting it
   loses the screensaver selection.
3. Settings → Theme → Screensavers → **Aquarium** (*Preview* runs it at once).

Debug console: `telnet <roku-ip> 8087` (or `make watch ROKU=<roku-ip>`, which
logs fps, texture memory and skipped mirror copies).

## Develop

The committed `images/aquarium/` is the built output, so sideloading needs no
build. The pipeline (Python with Pillow + numpy; Node + Chrome for the 3D
renders, `npm install` in `tools/fish3d/`):

- `make preview` — the screensaver alone in a browser emulator (brs-engine) at
  http://localhost:8765
- `make bench` — headless emulator run: fps, frame gaps, errors, a screenshot
- `make images` — rebuild `images/aquarium/` from `assets/raw` and `assets/sheets`
- `make sheets` — re-render the 3D fish sprite sheets, then the images
- `make icon` — the channel art

Design, history and the behaviour rules each species must follow:
`DESIGN-3D.md`. Engineering notes and device gotchas: `CLAUDE.md`.

## History

Started inside the `nvr-roku` Roku channel (one package with an NVR clip
browser) and split out on 2026-11-13, with its git history, when Roku OS 16
stopped allowing an app and a screensaver in one sideloaded package.
