# The Aquarium screensaver's asset pipeline and preview. Run from aquarium/.
# Its outputs (images/aquarium/) are committed; the channel itself needs no build.
#
#   make images     rebuild images/aquarium/ from assets/raw and assets/sheets
#   make sheets     re-render the 3D fish sprite sheets (needs Chrome), then images
#   make preview    run the screensaver alone in the brs-engine browser emulator

REPO := ..

.PHONY: images sheets preview

images:
	python3 tools/build_images.py

# 3D sprite sheets: name, side-view length px, thickness, body-wave amplitude, swim-cycle
# frames per yaw view (the 13 views of VIEWS, -90..90 degrees; the engine mirrors the
# other half), and
# optionally the fin motion (index.html query, comma-separated; species with a body outline in
# fins.json) and the cell scale (pack.py; default 1.15). Angelfish and discus swim
# with their fins, not their bodies, as in real footage: a nearly rigid body,
# rippling dorsal/anal fins, a sweeping tail and sculling pectorals; 16 frames so
# two pectoral strokes a cycle don't step, at scale 1.0 to pay for the memory.
# Views crowd toward head-on and tail-on (equal steps in the side-on width there),
# since a turn through either changes the outline fastest; near profile the engine's
# horizontal stretch is all but exact, so they can be sparse
VIEWS := -90,-79,-68,-56,-42,-24,0,24,42,56,68,79,90
ANGEL_MOTION := waves=0.5,wag=1.5,finAmp=0.03,finWaves=2.5,caudAmp=0.04,pectAmp=22,pectOpen=25,pectN=2
# Betta: long fins that flow like cloth (the wave runs out along the rays and the
# edges flutter) on a steady body with a flatter cross-section; 12 frames.
BETTA_MOTION := tpow=0.5,waves=0.6,wag=2,finAmp=0.06,finWaves=1.0,finOut=0.6,caudAmp=0.08,caudOut=0.8,frill=0.015,pectAmp=25,pectOpen=25,pectN=2
# Guppy (fancy male): hovers on a fairly steady body; the big fan tail sways and
# ripples, the dorsal waves like a flag, the pectorals beat.
GUPPY_MOTION := tpow=0.5,waves=0.8,wag=3,finAmp=0.04,finWaves=1.0,finOut=0.5,caudAmp=0.10,caudOut=0.5,frill=0.012,pectAmp=30,pectOpen=25,pectN=2
DISCUS_MOTION := waves=0.5,wag=1,finAmp=0.02,finWaves=2,caudAmp=0.05,pectAmp=20,pectOpen=25,pectN=2
SHEETS := discus:200:0.11:0.008:16:$(DISCUS_MOTION):1.0 neon_tetra:80:0.09:0.11:8 guppy:100:0.05:0.055:8:$(GUPPY_MOTION) \
	corydoras:110:0.12:0.10:8 betta:170:0.05:0.02:12:$(BETTA_MOTION):1.0 clown_loach:190:0.09:0.11:8 \
	angelfish:190:0.07:0.015:16:$(ANGEL_MOTION):1.0 pleco:220:0.12:0.08:8

sheets:
	@for s in $(SHEETS); do set -- $$(echo $$s | tr : ' '); VIEWS=$(VIEWS) tools/fish3d/build.sh $$1 $$2 $$3 $$4 $$5 "$$6" $$7 || exit 1; done
	python3 tools/build_images.py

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

preview: $(EMU)/brs.api.js
	@rm -rf $(PREVIEW) && mkdir -p $(PREVIEW)/source $(PREVIEW)/images
	cp $(REPO)/manifest $(PREVIEW)/
	cp $(REPO)/source/screensaver.brs $(REPO)/source/aq_*.brs $(PREVIEW)/source/
	printf 'sub Main()\n    RunScreenSaver()\nend sub\n' > $(PREVIEW)/source/main.brs
	cp -R $(REPO)/images/aquarium $(PREVIEW)/images/
	rm -f $(EMU)/aquarium.zip && cd $(PREVIEW) && zip -qr ../../$(EMU)/aquarium.zip . -x '*.DS_Store'
	cp tools/emulator/index.html $(EMU)/
	cd $(EMU) && python3 ../../tools/emulator/serve.py
