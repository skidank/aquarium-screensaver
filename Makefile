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

# 3D sprite sheets: name, side-view length px, thickness, tail amplitude, and swim-cycle
# frames per yaw view (13 views, -90..90 degrees; the engine mirrors the other half).
SHEETS := discus:200:0.075:0.06:8 neon_tetra:80:0.09:0.11:8 guppy:100:0.08:0.14:8 \
	corydoras:110:0.14:0.10:8 betta:170:0.09:0.05:8 clown_loach:190:0.11:0.11:8 \
	angelfish:190:0.05:0.05:8 pleco:220:0.12:0.08:8

sheets:
	@for s in $(SHEETS); do set -- $$(echo $$s | tr : ' '); tools/fish3d/build.sh $$1 $$2 $$3 $$4 $$5 || exit 1; done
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
	@rm -rf $(PREVIEW) && mkdir -p $(PREVIEW)/source $(PREVIEW)/components $(PREVIEW)/images
	cp $(REPO)/manifest $(PREVIEW)/
	cp $(REPO)/source/screensaver.brs $(REPO)/source/aq_*.brs $(PREVIEW)/source/
	printf 'sub Main()\n    RunScreenSaver()\nend sub\n' > $(PREVIEW)/source/main.brs
	cp -R $(REPO)/components/aquarium $(PREVIEW)/components/
	cp -R $(REPO)/images/aquarium $(PREVIEW)/images/
	rm -f $(EMU)/aquarium.zip && cd $(PREVIEW) && zip -qr ../../$(EMU)/aquarium.zip . -x '*.DS_Store'
	cp tools/emulator/index.html $(EMU)/
	cd $(EMU) && python3 ../../tools/emulator/serve.py
