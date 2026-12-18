# Aquarium — a Roku screensaver

A slowly panning, photoreal tropical fish tank for Roku TVs. The fish (neon
tetras, guppies, a betta, angelfish, discus, clown loaches) swim in 3D and are
seen from every angle: each species is a set of sprite sheets rendered from a 3D
model, drawn with the Roku 2D API (`roScreen`) at 60 fps.

Tested on a Roku Ultra 4660X (Roku OS 16); drawn at 1080p. Other Roku
players with enough graphics memory may work but haven't been tried.

## Install

Roku doesn't list this in its store, so you install it yourself in Roku's
developer mode (free, no programming needed). Your computer
and the Roku must be on the same network.

1. **Download** `aquarium-screensaver.zip` from the latest
   [release](../../releases/latest). Don't unzip it.
2. **Find the Roku's IP address:** on the Roku, Settings → Network → About
   (for example `192.168.1.50`).
3. **Turn on developer mode:** with the Roku remote press Home 3 times, Up 2
   times, then Right, Left, Right, Left, Right. Choose *Enable installer and
   restart*, accept the agreement, and set a password (write it down). The
   Roku restarts.
4. **Upload it:** in a browser on your computer, open `http://<roku-ip>/` and
   sign in as user `rokudev` with that password. Choose the zip with
   *Upload*, then click *Install with zip* (*Replace with zip* if another
   app is already installed).
5. **Pick it:** on the Roku, Settings → Theme → Screensavers → **Aquarium**.
   *Preview* starts it right away.

Good to know:

- A Roku holds one developer-installed app at a time: installing this replaces
  any other one you have installed this way.
- To update, upload the new zip the same way; it installs over the old one.
  Don't *Delete* it first, or you'll have to pick the screensaver again.
- To remove it, use *Delete* on the same page, then choose another
  screensaver.

## Develop

Build and install from source with `make package` (→
`build/aquarium-screensaver.zip`) or `make install ROKU=<roku-ip>`, which
reads the developer password from `~/.roku.pwd`. Debug console:
`telnet <roku-ip> 8087`, or `make watch ROKU=<roku-ip>`, which logs fps,
texture memory and skipped mirror copies.

To release: bump `major_version`/`minor_version` in `manifest`, merge, then
push a matching tag (`git tag v0.6 && git push origin v0.6`). The `release`
workflow builds the zip and publishes it as a GitHub release.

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

Started inside another Roku channel (one package with an NVR clip
browser) and split out on 2026-11-13, with its git history, when Roku OS 16
stopped allowing an app and a screensaver in one sideloaded package.

## License

MIT — see `LICENSE`.
