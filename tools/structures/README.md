# Overworld structures (style exploration)

Structures are written as data in `spec.json` (parts lists); `build.py`
(Blender 5.2, EEVEE, background mode) builds low-poly meshes from code and
renders pre-baked 3/4-view sprites (the game stays 2D). `compose.py`
recolours with faction palettes and makes style boards and map mockups.
The style D miniatures are in the game (map-table style): `gen_spec.py` writes the
layers into spec.json, `pack.py` packs the renders into `assets/minis/` and writes
`game/minis_atlas.gd`; the game draws them in `game/campaign/minis_layer.gd`.

```
spec.json    materials, toon band thresholds, light, palettes, defs (reusable
             sub-assemblies), structures (parts + zex height exaggeration)
build.py     Blender: meshes, toon materials, outline, camera, 2 passes
compose.py   numpy + ImageMagick `convert`: recolour, boards, mockups
_frames/     renders (git-ignored, .gdignore'd)
```

## Run

```sh
~/.local/bin/blender -b --factory-startup -P tools/structures/build.py -- \
    [--structs star_fort,port] [--styles A,B,C,D] [--sizes 256,96] [--tilt 40] [--out DIR]
python3 tools/structures/compose.py boards [--frames DIR] [--out DIR]
python3 tools/structures/compose.py mockup SHOTS_DIR [--styles D]   # SHOTS_DIR: all.png, <site>.png, pos.txt
```

Output per style, structure and size: `<style>/<key>_<px>_shade.png` (lit
colours, faction parts white), `_mask.png` (R primary = roofs / flags,
G secondary = trim / banners, B accent; unlit) and `.json` (pixel size, ground
origin in px, metres per px). `<px>` is the longest side. Recolour:
`shade x (R P + G S + B A + (1 - mask))`.

## Camera and light

Orthographic, looking north from the south, tilted `--tilt` (40) degrees from
vertical, transparent background, Raw view transform. Key sun from the north-west
(like the map's hillshade) with shadows; a weak camera-side fill so south faces
read as a mid band. Fixed EEVEE samples, no randomness.

## Styles

- A: 2-band cel (Shader-to-RGB + constant ramp), ink outline (inverted hull), saturated.
- B: 3 bands, warm lit / cool shadow, outline in a darkened hue, darker bases (AO by height).
- C: flat painted, 2 gentle tones, no outline, edge highlight (Bevel node), desaturated toward the map tan.
- D: painted miniature: 3 bands, glossy specular glint, dry-brush edge highlight, thin dark-hue
  outline, saturated paint, every `ground` part becomes a thick bevelled tile (a base).

## Add a structure (spec only)

Under `structures` add `{name, zex, parts}`. `zex` stretches the heights of
everything except `ground` parts (rule of cool: tall towers, masts, flags).
A part: `s` shape, `p` [x y z] (x east, y north, z up; for box / cyl / cone /
roof / wedge / steps it is the centre of the base), `r` degrees (a number =
about z, or [rx ry rz]), `m` material (a key of `materials`, or `primary` /
`secondary` / `accent` for faction colours), `ol` 0 = no outline, `ground` 1 =
the base land slab. Shapes:

- `box` sz [x y z]; `cyl` / `cone` rad, rad2, h, n; `sph` sz = radii, n
- `roof` sz, `ridge` 0..1 (1 gable, 0 pyramid; ridge along x)
- `wedge` sz, high end at -x (ramps, slipways)
- `poly` pts, z0, z1, sc0 / sc1 (scale of the bottom / top ring: tapered hulls, sloped bastions)
- `wall` pts, closed, t / t2 (bottom / top thickness), h, z0 (sloped walls along a path)
- `steps` sz, n, shrink (stepped pyramid)
- `pts` may be a list, `{"star": [n, r_out, r_in, rot]}`, `{"circle": [n, r, jitter, seed, a0, a1]}` or `{"rect": [x0 y0 x1 y1]}`
- `{"use": "name", "p", "r", "sc", "map": {"primary": "secondary"}, "polar": [n, radius, start_deg]}`
  places a def from `defs` (nesting allowed); `polar` repeats it round a circle, facing out.

`gen_spec.py` (the generator used for the first pass) is not kept: edit
`spec.json` directly.

## Layers, atlas, game (2026-10-14)

Camera tilt is 52 degrees from vertical now (heights read), tiles are tight
(R = 29 m, 2.4 m thick). `gen_spec.py` is kept: it builds every entry as
`<group>__<layer>` with a shared `frame` ([x0 y0 x1 y1 zmax], metres) so the layers of a
group overlay at the ground origin: bases `town_s/m/l`, `native`, `maya`, `haven`,
`rtown_s/m/l` (Rome); add-ons `port__harbour`, `yard__slipway`; walls `walls1/2/3`
(palisade, stone wall, star fort) and `rwalls1/2/3` (Rome), each as `__back` (drawn
before the base) and `__front` (after); ships `ship_<kind>__h0..7` (heading k*45 deg).
Render: bases `--sizes 256,96`, ships `--sizes 128,64` (3.6 px/m at 256), then
`python3 tools/structures/pack.py --frames DIR`. Two atlases ("big": 2048x1024, "small":
2048x256, ~17 MB and ~2.5 MB of video memory) each a shade and a mask image. The game's
minis.gdshader recolours: primary = owner faction colour (draw modulate), secondary and accent
derived from it. Graphics Low loads only the small atlas.

## Kit pieces (2026-10-15)

`gen_spec.py` "pieces" adds `p_<piece>__y<k>` entries (houses by wall colour, churches, fort, walls, quay,
pier, lighthouse, trees, landscape trees and rocks `lt_*`, ...): frame `"auto"` (tight bounds, fixed scale),
yaw k = k * 45 degrees (front towards the south at 0). Render with `--sizes 300,140` (4.2 and 1.97 px a
metre), then `pack.py` (a white primary-masked block named "white" is packed too) and `godot --headless
--import`. The overworld assembles them (`game/campaign/town_plan.gd`).

## Painted kit (2026-10-30, the cities pass)

`build.py` renders two more passes a frame beside shade / mask: `_nrm` (camera-space normal * 0.5 + 0.5) and `_id` (R part id
= the part's index in build order, G gloss class: 255 metal (`iron`, `gold`, `ship_gold`), 153 water / glass, B view depth over
120..180 m; hard, one sample, no filter); `--no-aux` skips them. The three old passes are pixel-identical. `pack.py` applies
`paint_frame` to every cropped sprite when its passes exist (`--no-painted` packs the old atlases: pixel for pixel the
committed ones, only the PNG's date chunk differs; the paint is inside the silhouette, so rects, anchors and the generated
`game/minis_atlas.gd` do not move): black-lining where the part id steps (x 0.55 big / 0.68 small), warm x 1.35 edge
highlights on the lit edges (the NW key: top row, left / top rims, lit creases), a varnish lobe on metal and water / glass
only (roofs and walls stay matte), contrast and saturation x 1.10. Rebuild: render every `p_*` at `--sizes 300,140` and every
`ship_*` at `--sizes 128,64` into one `--out`, then `python3 tools/structures/pack.py --frames DIR` and `godot --headless --import`.

## Ferry (2026-11-13)

`ship_ferry__h0..7` and `p_ferry_stage__y0..7` (gen_spec.py `ferry_parts`). To add a few entries without re-rendering everything: render only them
(`build.py --structs a,b,... --styles D --sizes 128,64 --out DIR`, then `--sizes 300,140` into the same DIR), then
`python3 tools/structures/pack.py --frames DIR --append ship_ferry,p_ferry_stage` (new shelves below the last, existing sprites unmoved; a key already packed is replaced in its old slot when the new crop fits, as the ferry's lighter re-render of 2026-11-13 was) and `godot --headless --import`.

## Tinted materials and per piece height (2026-11-26)

- `spec.json` "tints" (`gen_spec.py` `TINTS`): a material named there keeps its own colour in the shade pass and gets a
  partial primary mask of that strength, so the game lays the owner's colour over it as a glaze (`roof_tile`: 0.8).
- A later block of `gen_spec.py` replaces a piece by name with `repiece(name, parts)` (the towns pass, piece 2): the same
  key, footprint and yaw count, new parts; `thatch_t` is the thatch that takes the owner's colour as a light glaze (0.42).
- `gen_spec.py` `ZEXP`: a piece's own height exaggeration where the kit's `ZEX` (1.7) is not wanted.
- A changed atlas PNG needs `godot --headless --import` before a run that is not the editor shows it.

- The towns pass, piece 3 (2026-11-26): the fortifications (`P3_NAMES` in gen_spec.py). Helpers for more works of the kind: `wall_run` (a battered wall along a polyline), `bastion`, `fort_square`, `garita`, `merlons` (a parapet with embrasures along a segment), `rim` / `drum` (a crenellated round tower), `arch2`, `shield`, `flag`, and `decap` (takes the owner-colour cones off an older landmark).
