# Raw art prompts

Fish art: OpenAI Images API via `tools/gen_art.py` (needs Pillow + numpy for `--matte`; 1536x1024, `background: transparent`,
`quality: high`). The first species used `gpt-image-1.5` (retired; their prompts were lost, the
model is recorded in each PNG's C2PA data); use `gpt-image-2.6-sunburst` now.

    python3.14 tools/gen_art.py gen  <scratch>/fish  prompt.txt -n 2
    python3.14 tools/gen_art.py edit <scratch>/body.png edit.txt --image <scratch>/fish_2.png --matte <scratch>/fish_2.png

Template (what every species needs): "Photorealistic studio photograph of a <species>, exact side
view (true profile, camera perpendicular to the body), head facing RIGHT, whole fish in frame with
margin, isolated on a fully transparent background. <colours, body, each fin>. Fins spread flat
in the image plane. Even, soft, symmetric lighting from above and front; sharp focus everywhere;
no shadow, no water, no background, no text. Fins must not be cropped." If it looks like an
illustration, add "Real underwater macro photograph, natural skin texture, not an illustration",
and ask for thin fins as "translucent, see-through membranes (partly transparent in the PNG alpha)".

A fin that covers the flank needs two edits of the chosen image (`gen_art.py edit`, `--matte`
the original): one with the fin removed ("Edit this photo: remove the <fin> completely. Show the
body exactly as it is underneath: <its colours/pattern continuing over the flank>. Keep everything
else identical: same fish, same pose, scale, position ...; transparent background.") and one with
only the fin ("Edit this photo: keep ONLY the <fin>, exactly as it is, same size and position,
and erase everything else ...; fully transparent background.").

Record each species' prompt below, with the revision that worked and which image was chosen.
