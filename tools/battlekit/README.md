# Battle kit (walls, towers and gates are in the game since 2026-10-14)

Modular top-down battle-map pieces (walls, towers, gates, palisade, bastion,
houses, church, temple, props, trees, rocks, cliffs) built procedurally in
Blender and rendered as G-buffer passes, plus a numpy compositor that lights
them (NW key, soft cast shadow from the height field, AO, rim, outline) and
mocks up scenes on battle screenshots. The game uses the wall / tower / gate / palisade pieces
(see below); houses, trees, rocks and cliffs are still mockup only.

```
~/.local/bin/blender -b --factory-startup -P tools/battlekit/build.py -- \
    [--pieces wall_m,tower_round] [--ppm 8] [--tilt 0] --out DIR     # --tilt 40 = iso option
python3 tools/battlekit/mockup.py board    --frames DIR --out OUT    # kit boards A and B
python3 tools/battlekit/mockup.py cultures --frames DIR --out OUT    # recolour through the mask pass
python3 tools/battlekit/mockup.py ground   --out OUT                 # ground tiles + slope / height splat demo
python3 tools/battlekit/mockup.py iso      --frames ISO_DIR --out OUT
python3 tools/battlekit/mockup.py scene hill|coast|close|valley --style A,B --shots SHOTS --frames DIR --out OUT
```

Per piece: `_albedo` (masked parts grey), `_normal`, `_height` (16 bit, z / 20 m),
`_mask` (R roof / awning, G plaster, B accent) and `.json`. Pieces are rendered
unrotated and lit afterwards, so any rotation or light direction works.
Close view scenes need pieces rendered with `--ppm 12` (dir `<frames>12`).
Style A: grounded painterly. Style B: tabletop diorama. `kitlib.py` holds the
ground textures (tileable numpy), placement, lighting and shadow code.

## In the game (Level 1, phase 1)

```
blender -b --factory-startup -P tools/battlekit/build.py -- --ppm 8 --out tools/battlekit/_frames \
    --pieces wall_8_2,wall_10_2,wall_12_2,wall_12_4,wall_14_4,pal_8,pal_10,pal_12,tower_round,tower_sq,\
tower_timber,gate_c,gate_o,gate_b,pgate_c,pgate_o,pgate_b,bastion
python3 tools/battlekit/pack.py      # -> assets/battlekit/atlas_{albedo,nrm,low}.png, game/battlekit_atlas.gd
godot --headless --path . --import   # writes the .import files' uids
```

Wall pieces are built to the sim's geometry (thickness t, parapet pp, a 4 m walkway), outer face up.
Gate pieces have the passage (hw 4) and depth 11 m and are scaled to the gate. The atlases are
`atlas_albedo` (RGBA), `atlas_nrm` (R,G normal xy, B height / 20 m, A mask class 1.0 none / 0.7 roof /
0.4 plaster / 0.1 accent; never 0) and `atlas_low` (pre-lit, 4 px/m, Graphics Low). Texture memory:
about 4.5 MB (2 + 2 + 0.5) plus the baked shadow (one RGBA8 texture at 2 cells/m over the city).
Design note: docs/DESIGN.md "Battle kit walls, towers and gates".

## West town pieces (phase W, 2026-10-16)

```
blender -b --factory-startup -P tools/battlekit/build.py -- --ppm 8 --out tools/battlekit/_frames \
    --pieces tavern,shop,store,warehouse,chandler,shack,leanto,governor,lowwall,stakes,crates,pier
python3 tools/battlekit/pack.py && godot --headless --path . --import
```

`PIECES_W` in `build.py`: the West open towns' buildings (street front at +y, the piece's outer side,
so `game/battlekit.gd` `_build_west` turns porches, awnings and goods to the road), yard walls, the
stake palisade, crates and jetties. `pack.py` appends them after the older pieces (the older crops are
pixel-identical after a repack; only their places in the atlas move). The kit shader holds 64 rects
(`game/battlekit.gdshader`): 61 are used.

## The harbour fort's magazine (slice 2c, 2026-10-16)

```
blender -b --factory-startup -P tools/battlekit/build.py -- --ppm 8 --out tools/battlekit/_frames --pieces magazine
python3 tools/battlekit/pack.py && godot --headless --path . --import
```

`b_magazine`: a low stone vault, buttressed, an iron-banded door at +y (the parade). Packed last (62 of the
shader's 64 rects). The fort's walls are the existing `wall_10_2` pieces laid along its bastioned trace.

## Landmark and civic pieces, block 2 (same-city work, phase B, 2026-10-20)

The overworld's landmark and civic pieces as battle kit pieces, built from the minis' own geometry
(`tools/structures/spec.json` parts lists through `tools/battlekit/spec_pieces.py`, which reuses the
structures builder's expansion and part meshes; nothing is modelled twice). Each piece is turned 180 degrees
(the minis' front is south, the kit's is image up = +y, like the West pieces), `zex` is not applied
(true heights; a piece taller than the kit's 20 m range is squashed to 19.5 m, noted in its `.json` `info`)
and the minis' materials map to kit materials (`primary` -> roof R, whitewash / marble -> plaster G,
secondary / accent -> trim B; coquina, gold, black, brick, jade are new kit colours). The canvas is sized from
the geometry. Names: `lm_*` landmarks (morro, morro_sj, fuerza, san_felipe, harbour_fort, san_marcos, alcazar,
ulua, fort_charles, rock_fort, gallows, tavern, careened, byrsa, cothon, euryalus, acropolis, greek_temple,
baluarte, bast_wall; the town's sea wall is `bast_wall` runs with a `baluarte` at intervals), `cv_*` civic
(temple, basilica, chapel, church, cathedral, twin_cathedral, mansion, capitol, tower_rome, itza_temple,
maya_pyramid, fort). `magazine` is in the main atlas already; barracks has no minis piece (drawn as `longhouse`).

```
L=$(python3 -c "import re;s=open('tools/battlekit/build.py').read();print(','.join(re.findall(r'\"((?:lm|cv)_\w+)\":',re.search(r'LANDMARK_SRC = \{(.*?)\n\}',s,re.S).group(1))))")
blender -b --factory-startup -P tools/battlekit/build.py -- --ppm 8  --out tools/battlekit/_frames --pieces $L
blender -b --factory-startup -P tools/battlekit/build.py -- --ppm 12 --out DIR12 --pieces $L   # close view / mockup only
python3 tools/battlekit/pack.py --block 2 && godot --headless --path . --import
python3 tools/battlekit/mockup.py board --set landmarks --ppm 7 --frames DIR12 --out OUT      # the sheet
```

`pack.py --block 2` writes `assets/battlekit/atlas2_{albedo,nrm,low}.png` (2048x1024 at 8 px/m; the main
atlas stays 1024x1024 and the shader's 64 rects are untouched) and `game/battlekit_atlas2.gd` (RECT, ANCHOR
as the main table, and `FOOT` [x0, y0, x1, y1, height] in metres, y down, the front at y0). 12 px/m renders are
not packed. In the game: `BattleKit.draw_piece(canvas, name, pos_m, yaw, tint, px_per_m)` (static; the pre-lit
4 px/m atlas, any CanvasItem inside `_draw`, no shader), `BattleKit.has_piece(name)`, `BattleKit.piece_foot(name)`.
Used by nothing yet: the map builder (phase C) will add the shaded MultiMesh path.

## Mitred wall strips (2026-10-20)

The walls of a settlement are one mesh per ring, not tiled pieces (a tiled rectangle overshoots at every join that
is not 90 degrees). `build.py` `PIECES_S`: `ws_<t>_<pp>` (the five stone variants) and `ps_<t>` (palisade 8 / 10 / 12;
the timber wall is the palisade), the same cross-sections as `wall_*` / `pal_*` but periodic along x (merlons and
stakes at tile-periodic places), three tiles rendered so the lighting sees no end. `pack_strips.py` lights them like
`pack.py`, cuts the middle tile and writes `assets/battlekit/strips/<name>_{albedo,nrm,low}.png` (one tile: 16 m stone,
12 m palisade, repeat-sampled, so they are not in the atlases) and `game/battlekit_strips.gd` (tile, v0 / v1 in metres).

```
blender -b --factory-startup -P tools/battlekit/build.py -- --ppm 8 --out tools/battlekit/_frames \
    --pieces ws_8_2,ws_10_2,ws_12_2,ws_12_4,ws_14_4,ps_8,ps_10,ps_12
python3 tools/battlekit/pack_strips.py && godot --headless --path . --import
```

In the game (`game/battlekit.gd` `_wall_ring`, `game/battlekit_strip.gdshader`): per stretch a quad (UV.x tiles, UV.y
outer 0 .. inner 1); at each vertex the outer edge goes to where the neighbouring outer faces meet, the inner edge
likewise (a mitre; longer than 2.5 thicknesses it is bevelled with a wedge triangle). The vertex colour carries the
stretch's angle for the normal map. The kit's instances are split around it (`strip_at`): houses, strip, gates and
towers. Shadow bake reads the strip triangles (`battlekit_shadow.gd _raster_strip`). Graphics Low: `draw_mesh` of the
`_low` texture (fixed light, no yaw baking). No end-cap pieces: every wall ring is closed (a gate piece stands over the
wall), so none were needed.

## Fort traces (2026-10-20)

`tools/battlekit/fort_trace.py` (pure Python, no Blender) reads the landmark fort pieces' geometry from
`tools/structures/spec.json` (the parts lists `spec_pieces.py` builds them from) and writes each fort piece's `trace`
(the outer line of its rampart: the ground-level masonry bodies united, the corner towers' radii, salients, interior
angles, the gate edge facing the front, the centroid, the area; piece frame of `BattleKit.piece_foot`, metres) into
its `_frames/<piece>.json` and generates `sim/fort_traces.gd` (the same in decimetres, by plan piece name; the sim's
copy, read by `MapGen` and by `BattleKit.piece_trace`). `build.py` adds the trace after rendering a fort piece
(`_add_trace`). Run it on its own after changing a fort's geometry:

```
python3 tools/battlekit/fort_trace.py
```

## The 3D battle view's meshes (step two, 2026-11-06)

The pieces the 3D view drew as cards (houses, huts, the West town's buildings, towers, the bastion, props, rocks, the
landmarks and civic pieces) as low-poly meshes with their painted look baked; docs/design/art_pipeline.md "The 3D battle
view, step two: houses as geometry".

```
blender -b --factory-startup -P tools/battlekit/export3d.py -- [--pieces a,b] [--out tools/battlekit/_frames3d]
godot --headless --path . --script res://tools/battlekit/kit3d_res.gd [-- --frames=DIR]
godot --headless --path . --import      # kit3d_albedo.png.import keeps lossy WebP + mipmaps
```

`export3d.py` loads `build.py` as a module (its `main()` runs only as the script) and builds each piece with
`P.detail3d = True`, which adds the doors, windows and painted shutters (`openings`) the sprites never had (the atlases are
not rendered again, so they are unchanged). Per piece: the parts joined, the bottoms dropped, the foot pushed 1.2 m into
the ground, triangulated, collapsed to a budget only when over it (1,400 a building, 260 a rock, 3,000 a landmark),
smart-projected UVs, the emission albedo times a soft AO (a ground plane under it) baked with Cycles at 7 px/m (3.5 for the
landmarks), `<piece>.json` (Godot frame) and `<piece>.png`. `kit3d_res.gd` shelf-packs the textures into one 2048 atlas
(scaled together until they fit) and writes `assets/battlekit_ob/kit3d.res` (one ArrayMesh, a surface per piece; the mask
class in UV2.x) and `kit3d_albedo.png`; both ride in the web's main pack (index.pck) since 2026-11-09.


## Ship models (the sea battle, 2026-11-09)

`export_ships.py` builds the sea battle's ship models inside Blender (lofted hulls, deck, castles, gunports; the galleys' outrigger, ram and
stern post; no masts, sails, oars or corvus, which are dynamic), paints the swatch atlas and bakes a vertex occlusion; `ships3d_res.gd`
packs them. Rebuild:

    ~/.local/bin/blender -b --factory-startup -P tools/battlekit/export_ships.py -- [--out DIR] [--only sloop,frigate]
    godot --headless --path . --script res://tools/battlekit/ships3d_res.gd [-- --frames=DIR]
    godot --headless --path . --import

Writes `assets/battlekit_ob/ships3d.res` (a surface a row, meta "models") and `ships3d_albedo.png`; built at VIS 2 (`SeaShip.MODEL_VIS`).

Second pass (2026-11-12): all 15 rows of `sim/sea_types.gd` have a model (the class plans are in the exporter's docstring: sloop,
brigantine, frigate, galleon, ship of the line, fire ship, four dugouts, four galleys, the corbita); 55,636 triangles in all. The
albedo atlas is 8 x 4 swatches of 64 px (was 4 x 4). Commands with a frames directory (the .res and the atlas are then rewritten in
`assets/battlekit_ob/`):

    ~/.local/bin/blender -b --factory-startup -P tools/battlekit/export_ships.py -- --out ~/.cache/sc_ships/frames
    godot --headless --path . --script res://tools/battlekit/ships3d_res.gd -- --frames=$HOME/.cache/sc_ships/frames
    godot --headless --path . --import
    godot --path . --script res://tests/ship_models_shot.gd -- --out=ships.png --keys=sloop,frigate --cols=2 [--norig] [--cell=160x90] [--yaw=32] [--tilt=28] [--size=1700x1150] [--zoom=M]

`tests/ship_models_shot.gd` draws a contact sheet of the models with their rig (`--norig`: the hulls only; one key and `--zoom` a close shot).


## The fortified camp's pieces (2026-11-13)

`export_camp.py` builds the 54 pieces of the fortified camp inside Blender (breastwork modules, gate posts with a fire, tents, the big tent, the standard, fires, a light, gear; seven themes, the exporter's docstring lists them), paints an 8 x 4 swatch atlas and bakes a vertex occlusion; `camp3d_res.gd` packs them into `assets/battlekit_ob/camp3d.res` (a surface a piece; meta "models" piece -> [surface, triangles, bounds], "themes", "factions" faction key -> theme, "len_work") and `camp3d_albedo.png`. The 3D view draws them (`game/camp3d.gd`, `game/camp3d.gdshader`; docs/design/art_pipeline.md "The fortified camp"). Rebuild:

    ~/.local/bin/blender -b --factory-startup -P tools/battlekit/export_camp.py -- [--out DIR] [--only a,b]
    godot --headless --path . --script res://tools/battlekit/camp3d_res.gd [-- --frames=DIR]
    godot --headless --path . --import

`tests/camp_models_shot.gd` draws a contact sheet of the pieces (`--theme=rome`, `--keys=a,b`); `tests/v3d_shot.gd --fort[=faction key]` shoots a fortified battle in the 3D view (`--men=K` scales the armies, `--burn=N` wrecks sections, `--weather=rain`, `--camp-scale=`, `--camp-off=` try the two layout constants, `--no-camp3d` leaves the camp out for a bench).

## The siege equipment's pieces in the 3D view (2026-11-15)

The pieces of `export_camp.py` "siege equipment" (`siege_*` keys of `camp3d.res`'s "models") are drawn by `game/siege3d.gd`, one MultiMesh a model, assembled by the
rules written as code in `tests/siege_models_shot.gd` (mantlet lengths, planted ladders and poles stretched along x, the tower's storeys stretched in y); the wiring,
the planted tower's bridge and the fallback (`--no-siege3d`) are in docs/design/art_pipeline.md "Siege equipment as models (as built, 2026-11-15)". A new or changed piece
needs its key in `Siege3D.KEYS` (the view falls back to the boxes if a key is missing).
