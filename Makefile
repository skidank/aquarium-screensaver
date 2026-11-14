# The Aquarium screensaver's asset pipeline and preview. Run from the repo root.
# Its outputs (images/aquarium/) are committed; the channel itself needs no build.
#
#   make images     rebuild images/aquarium/ from assets/raw and assets/sheets
#   make sheets     re-render the 3D fish sprite sheets (needs Chrome), then images
#   make preview    run the screensaver alone in the brs-engine browser emulator
#   make icon       the screensaver's channel art (images/aquarium/icon_focus_*.png)
#   make package    build/aquarium-screensaver.zip: the screensaver alone, to sideload
#   make bench      headless emulator run: fps, frame gaps, errors, a screenshot
#   make install    package, then install it over the one on the Roku (ROKU=<ip>)
#   make watch      wait for the screensaver on the Roku; log fps, memory, skips (ROKU=<ip>)
#
# The Python tools need Pillow and numpy; if the default python3 lacks them (a
# Homebrew upgrade drops its packages), pass PYTHON=python3.14 or install them.

REPO := .
PYTHON ?= python3
export PYTHON

.PHONY: images sheets preview icon package bench install watch

images:
	$(PYTHON) tools/build_images.py

# 3D sprite sheets: name, side-view length px, thickness, body-wave amplitude, swim-cycle
# frames per yaw view (the views of VIEWS, -90..90 degrees; the engine mirrors the
# other half), and
# optionally the fin motion (index.html query, comma-separated; species with a body outline in
# fins.json) and the cell scale (pack.py; default 1.15). Angelfish and discus swim
# with their fins as in real footage (rippling dorsal/anal fins, sculling pectorals)
# on a body that flexes only just ahead of the tail, which swings on its base
# (caudAng: a swinging tail shortens, which is what shows from the side; a sideways
# slide doesn't, and a cruising fish read as a gliding cutout on the TV); 16 frames so
# two pectoral strokes a cycle don't step, at scale 1.0 to pay for the memory.
# Views crowd toward head-on and tail-on (cos-spaced: equal steps in the side-on
# width), since a turn through either changes the outline fastest (at 79->90 the
# flank and eye vanish: measured as the worst switch); near profile the engine's
# horizontal stretch is all but exact, so they can be sparse. 15 rows cost about
# what 13 did (the added rows are the narrow ones).
# Fin motion that shows from the side (the orthographic camera hides a sideways
# slide): fins bent sideways draw in toward the body (index.html), and flare
# spreads/folds them in their own plane at twice the beat.
VIEWS := -90,-85,-80,-72.5,-62.5,-50,-32.5,0,32.5,50,62.5,72.5,80,85,90
ANGEL_MOTION := waves=0.7,wag=1.5,finAmp=0.03,finWaves=2.5,caudAmp=0.03,caudAng=26,caudOut=0.3,flare=0.012,pectAmp=22,pectOpen=25,pectN=2
# Betta: long fins that flow like cloth (the wave runs out along the rays and the
# edges flutter) on a steady body with a flatter cross-section; 12 frames.
BETTA_MOTION := tpow=0.5,waves=0.6,wag=2,finAmp=0.06,finWaves=1.0,finOut=0.6,caudAmp=0.08,caudOut=0.8,frill=0.015,flare=0.03,pectAmp=25,pectOpen=25,pectN=2
# Guppy (fancy male): hovers on a fairly steady body; the big fan tail sways and
# ripples, the dorsal waves like a flag, the pectorals beat.
GUPPY_MOTION := tpow=0.5,waves=0.8,wag=3,finAmp=0.04,finWaves=1.0,finOut=0.5,caudAmp=0.10,caudOut=0.5,frill=0.012,flare=0.02,pectAmp=30,pectOpen=25,pectN=2
# Clown loach: carangiform -- the rear third bends into a strong tail beat; the big
# opaque red pectorals (cut from the photo) paddle held out wide, the belly fins
# paddle too; 12 frames.
LOACH_MOTION := waves=0.6,wag=2,finAmp=0.04,finWaves=1.0,caudAmp=0.02,caudAng=30,caudOut=0.3,flare=0.02,pectAmp=30,pectOpen=40,pectN=2
DISCUS_MOTION := waves=0.6,wag=1,finAmp=0.02,finWaves=2,caudAmp=0.03,caudAng=35,caudOut=0.25,flare=0.01,pectAmp=20,pectOpen=25,pectN=2
SHEETS := discus:200:0.07:0.02:16:$(DISCUS_MOTION):1.0 neon_tetra:80:0.09:0.11:8 guppy:100:0.05:0.055:8:$(GUPPY_MOTION) \
	betta:170:0.05:0.02:12:$(BETTA_MOTION):1.0 clown_loach:190:0.09:0.06:12:$(LOACH_MOTION) \
	angelfish:190:0.045:0.035:16:$(ANGEL_MOTION):1.0

sheets:
	@for s in $(SHEETS); do set -- $$(echo $$s | tr : ' '); VIEWS=$(VIEWS) tools/fish3d/build.sh $$1 $$2 $$3 $$4 $$5 "$$6" $$7 || exit 1; done
	$(PYTHON) tools/build_images.py

# Not a perfect Roku, but close. The preview package is just the screensaver,
# launched from a stub Main.
EMU := build/emu
PREVIEW := build/preview
BRS_VERSION := 2.6.2
SG_VERSION := 0.6.2

$(EMU)/brs.api.js:
	@mkdir -p $(EMU)/pkg $(EMU)/assets
	cd $(EMU)/pkg && npm pack -s brs-engine@$(BRS_VERSION) brs-scenegraph@$(SG_VERSION) >/dev/null
	cd $(EMU)/pkg && for f in *.tgz; do mkdir -p $${f%.tgz} && tar xzf $$f -C $${f%.tgz}; done
	cp $(EMU)/pkg/brs-engine-$(BRS_VERSION)/package/lib/brs.api.js $(EMU)/pkg/brs-engine-$(BRS_VERSION)/package/lib/brs.worker.js $(EMU)/
	cp $(EMU)/pkg/brs-scenegraph-$(SG_VERSION)/package/lib/brs-sg.js $(EMU)/
	cp $(EMU)/pkg/brs-scenegraph-$(SG_VERSION)/package/assets/common.zip $(EMU)/assets/

$(EMU)/aquarium.zip: FORCE $(EMU)/brs.api.js
	@rm -rf $(PREVIEW) && mkdir -p $(PREVIEW)/source $(PREVIEW)/images
	cp $(REPO)/manifest $(PREVIEW)/
	cp $(REPO)/source/screensaver.brs $(REPO)/source/aq_*.brs $(PREVIEW)/source/
	$(DEMO_SED) $(PREVIEW)/source/aq_scene.brs
	printf 'sub Main()\n    RunScreenSaver()\nend sub\n' > $(PREVIEW)/source/main.brs
	cp -R $(REPO)/images/aquarium $(PREVIEW)/images/
	rm -f $(EMU)/aquarium.zip && cd $(PREVIEW) && zip -qr ../../$(EMU)/aquarium.zip . -x '*.DS_Store'
FORCE:

# DARTDEMO=1 (preview, bench, package, install): every species darts in turn
# every 6 s, named on screen, instead of at random (aqDartDemo in aq_scene.brs).
ifeq ($(DARTDEMO),1)
DEMO_SED := perl -0pi -e 's/(function aqDartDemo\(\) as boolean\n    return )false/$${1}true/ or die "aqDartDemo not found\n"'
else
DEMO_SED := @:
endif

preview: $(EMU)/aquarium.zip
	cp tools/emulator/index.html $(EMU)/
	cd $(EMU) && $(PYTHON) ../../tools/emulator/serve.py

# 25 s measured after 5 s warm-up; passes with no errors (compare fps with main's).
# Needs Chrome and tools/fish3d's npm install (Playwright).
bench: $(EMU)/aquarium.zip
	cp tools/emulator/bench.html $(EMU)/
	@cd $(EMU) && { $(PYTHON) ../../tools/emulator/serve.py 8766 >/dev/null 2>&1 & echo $$! > serve.pid; }
	@sleep 1; node tools/emulator/bench.mjs 8766 5 25 build aquarium.zip; s=$$?; \
	  kill $$(cat $(EMU)/serve.pid); echo "screenshot: build/aquarium_zip.png"; exit $$s

icon:
	$(PYTHON) tools/make_icon.py

# The screensaver on its own (Roku OS 16 lists a sideloaded screensaver only from a
# screensaver-only package): its manifest, the screensaver source, its textures.
PACKAGE := build/package
package:
	@rm -rf $(PACKAGE) && mkdir -p $(PACKAGE)/source $(PACKAGE)/images
	cp manifest $(PACKAGE)/manifest
	cp $(REPO)/source/screensaver.brs $(REPO)/source/aq_*.brs $(PACKAGE)/source/
	$(DEMO_SED) $(PACKAGE)/source/aq_scene.brs
	cp -R $(REPO)/images/aquarium $(PACKAGE)/images/
	rm -f build/aquarium-screensaver.zip && cd $(PACKAGE) && zip -qr ../aquarium-screensaver.zip . -x '*.DS_Store'
	@ls -l build/aquarium-screensaver.zip

# The Roku's address is never committed: pass ROKU=<ip>. The dev-installer
# password (user rokudev) is read from ~/.roku.pwd. Installs over the existing
# package: deleting it wipes the screensaver selection.
install: package
	@: "$${ROKU:?pass ROKU=<ip>}"
	@curl -s --digest -u rokudev:"$$(cat ~/.roku.pwd)" -F mysubmit=Install \
	  -F archive=@build/aquarium-screensaver.zip "http://$(ROKU)/plugin_install" \
	  | grep -o "Install Success\|Identical\|Failure[^<]*" | head -1

watch:
	ROKU=$(ROKU) tools/device/watch.sh $(SECS)
