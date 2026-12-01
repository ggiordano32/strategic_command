# Overworld view

Moved verbatim from `docs/DESIGN.md` on 2026-10-22 (the docs split; index in `docs/DESIGN.md` and `docs/design/README.md`). Design sections first, then the "as built" sections in date order.

### Overworld: real geography and the landscape layer (as built, 2026-10-10)

## STATUS row
- Real geography (view data + static grid, no state change, `CState.VERSION` 6): the overworld is fitted to ETOPO 2022 elevation (NOAA, public domain) and Natural Earth 1:10m coasts and rivers (public domain). `tools/geo_fit.py` (+ `tools/geo/med.json`: window, projection, cell size, settlements, rivers; the Mediterranean is only the default config) writes `geo_rome.gd` (was `map_geo.gd`) LANDS / ISLANDS / RIVERS, `campaign/data/elev_data.gd` (per cell mean / max / relief / distance to river / class plain-rolling-valley-hill-ridge) and `game/campaign/relief_data.gd` (0.025 degree fine elevation, slope, relief); `campaign_grid.gd` derives hill / ridge from the real class (434 hill, 140 ridge override cells; was 200 / 215 from hand areas, now deleted) and asserts every settlement is on its landmass and every sea-lane port is a coast cell. Terrain view renders the real relief (hillshade + subtle hypsometric tint + crest line, one cached texture; `geo_fields.gd` serves elevation / slope / class to the view). Nudged: Carthago, Hadrumetum by 0.01-0.02 degrees. Re-pinned: campaign_test goldens (3007c1ab / 4197043257, be6e10a3 / 3786296811) and the Tarentum march rows (from Venetia). campaign_sim --seeds=6 --turns=60: hash 8562cf3a (HEAD 803bf309); no collapse; Epirus is eliminated in 5 of 6 seeds (3 of 6 at HEAD), Macedon in 0 (2 of 6). Sea depth (2026-10-17): the same ETOPO download gives `DEPTH` (one byte per fine sample, mean depth of the DEM's sea samples: 1 m steps to 30 m, then logarithmic to about 3000 m; decode in the `tools/geo_fit.py` header, `GeoFields.depth_at(p)`), baked for both packs (`--depth-only --dem`); `water.gdshader` colours the sea by it (sandy turquoise under 8 m, the shelf the earlier blue to 200 m, darker and more saturated to the deep, a faint shelf-break line where steep; the 3 / 8 km contour lines are gone), so the Bahama and Campeche banks, the Mosquito coast, the Gulf of Batabano and the Adriatic / Aegean shelves read as pale shallows.
- The overworld sea (2026-10-13, view only, third pass, `water.gdshader` + `sea_waves.gd`): printed-map look kept (thin calm shallow band, sharp 1 px contour lines at 3 / 8 km, crisp 1.6 px coast outline) with **waves** and **surf**. Waves (pass 4, 2026-10-13, after the user found pass 3 uniform and too large): five directional trains (56 / 39 / 27 / 18 / 12 map px at 0 / +30 / -28 / +45 / -40 degrees from the wind, speed about 6 sqrt(L/46), none dominant), Stokes-like sines whose phase warp and group envelope are value noise (not periodic), times a drifting gust field (noise at 650 / 300 px, 0.25..1.15: rough and glassy patches) on a wind that veers up to 0.4 rad (noise at 800 px); 7 noise samples a fragment shared by the trains; `tests/sea_waves_test.gd`; lit as a normal map from the NW (soft crests and troughs, a very small glint), damped near the coast and in sheltered water, each train fading out when under about 6 screen px; motion slow (phase speed 4.5-6 map px/s). Surf: breaker lines (3 km apart) advancing and fading in a 2.5-7 km zone, broken by noise gaps, plus a ragged swash at the waterline, only where the baked **exposure** says the sea reaches the coast (half the fetch along the wind, three rays, half the openness all round, 16 rays; heads of bays, lees of islands and the Tyrrhenian side under a NW wind get almost none), stronger on steep shores (baked `SHORE`); zoomed out the lines become a dim ragged edge; sparse whitecaps on high crests only in strongly exposed open sea; the 3 km contour fades where there is foam. `[map] water = low` (and Graphics Low): depth tint and contours, static. **Reuse for ships and other maps:** `GeoFields.wind_dir()` / `wind_strength()` / `exposure(p)` / `shore_steep(p)` come from `relief_data.gd` (`WIND_FROM_DEG`, `WIND_STRENGTH`, `EXPOSURE`, `SHORE`), baked by `tools/geo_fit.py` from the config key `"wind": {"from_deg", "strength"}` (`med.json` 315 / 100, the mistral; a Caribbean config says 90, the trade winds from the east; `python3 -I tools/geo_fit.py --config X --exposure-only` re-bakes only these from the COAST and SLOPE already in the file). `SeaWaves.height(p, t)`, `normal(p, t)` and `amp(p)` are the CPU twin of the shader (same trains; `SeaWaves.t` is the clock `map_view` also sends the shader). A ship sprite sits on it: its lift is `height * amp * k`, pitch and roll are the normal's components on its hull axes (times `amp`), its heading is its own; its wake is a `Line2D` of stern positions kept in world space that widen and fade over a few seconds (no drift with the sea: the waves are a phase pattern, not moving water), and the hull is drawn above the water node, below labels and armies. Nothing of this is in any hashed state.
- Graphics quality (2026-10-13, view only, `game/quality.gd`): `user://settings.cfg [video] quality = auto | high | low` (home settings row; `--quality=` overrides). Auto is Low when the soldier probe chose the CPU path (Chrome on the Tab S7) or when the first 3 s of a battle average under 40 fps (session only, toast "Graphics set to Low for speed"). Low: the ground shader's `low` uniform drops the noise patches, grain and the sea / ford animation; the settlement surroundings are flat-tinted fields and one-line tracks (`CityDraw.draw_surround(..., low)`); the tree layer hides the cover MultiMesh (tufts, scrub, bushes, reeds, willows) and the orchard rows (`visible_instance_count`), gameplay woods stay; the overworld sea is the still `hi = 0` water and the landscape tree / speckle mesh is skipped below zoom 0.9 (the relief texture stays). All switch live in a battle (the auto downgrade) and apply on the next battle / map open from Settings.
- 3D resolution (2026-11-20, view only, `game/render_scale.gd`): `user://settings.cfg [video] render_scale = auto | 100 | 75 | 60 | 50` (default auto; the settings row beside Graphics; `--render-scale=N|auto` and the web's `?scale=N|auto` override it for the session). The land battle's 3D view and the 3D sea battle draw their scene at that share of the window (`Viewport.scaling_3d_scale`, bilinear: the only mode the Compatibility renderer has, no FSR) and scale it up; the HUD, the overlay (order previews, labels) and all text stay at full resolution, and picking and projection are unchanged (Camera3D projects into the unscaled viewport rect). Applied at once from Settings; reset to 1.0 when a battle leaves. Auto is a governor independent of Graphics (it also runs with Graphics set to High by hand; where Graphics is Auto the first-3-s Low check decides first and the governor waits for it): it starts at 100 % (or the scale reached earlier this session), after a 3 s warm-up measures fps over 3 s windows while a battle is running (not paused, not in deployment), ignores windows with the tab hidden or a frame over 1 s, steps one step down (100 > 75 > 60 > 50) after two consecutive windows under 27 fps (and warms up 3 s again), stops at 50; a hand-set number switches it off and is not limited by the floor. Two guards so Auto never coarsens a device that is not fill-bound: a pixel floor (`MIN_PIXELS` 450,000: it never steps to a scale whose internal picture would be smaller, window pixels x (scale / 100)^2, and switches itself off at the current scale instead; the size is the window's real pixels, `get_window().size`, not the root viewport's visible rect, which is the stretched virtual size: the owner's phone window is 1080 x 1902 where the visible rect says 800 x 1408, his laptop 1920 x 933 against 1672 x 840), and an undo (after a step and its warm-up the next two counted windows must average at least 15 % (`GAIN` 1.15) above the fps that triggered it, else it goes back up one scale, silently, and is off for the session: `RenderScale.auto_off`, which a Settings save clears; one revert only, so no oscillation). A step that helped can step again. A step toasts "3D resolution lowered to N% for speed: change in Settings". Telemetry: the `perf` event carries `render_scale`, `scale_pref`, `process_ms` (mean `TIME_PROCESS` of the window), `draw_calls`, `prims`; `battle_view` carries the scale and its pref; `render_scale_auto` {from, to, fps, why} when Auto steps (`why` "slow": a step down; "no_gain": the undo, with `fps` the mean after and `fps_before`). Cause of the change: the owner's laptop (Intel HD 400, a 1920 x 965 window at DPR 1, 1.85 MP) ran 12-15 fps, his phone (Adreno 650, a 2094 x 798 or 1080 x 1902 window, 1.7-2.1 MP: about the same pixels, on a far stronger chip) 19-36 fps in the same battles: a fill-rate hypothesis, which the new `process_ms` / `draw_calls` fields test. Tests: `tests/render_scale_test.gd` (governor, setting round trip), `tests/v3d_test.gd -- --render-scale=50` (taps and drags at half size), `tests/render_scale_shot.gd` (pictures and a bench).

**Map table style (as built, 2026-10-14).** `[map] style = auto | table | relief` (Settings
button "Map", `--map-style=`): auto is the table for both packs (2026-11-26: Rome opened in
relief until then; relief stays a choice, pixel-identical to before). Table: `table_land.gdshader` draws the land
(brighter palette, 4-level posterised hillshade from the real elevation, ink contours,
sand coast band); the sea (`water.gdshader` `table = 1`) has five clean depth bands with softer
waves; the owner wash is 15 % with a stronger inked border; `table_frame.gd` adds the parchment
frame, vignette and an optional tilt-shift (`--map-tilt=0|1`, off on Low). Settlements and
fleets are painted miniatures (`minis_layer.gd`, tools/structures; exaggerated scale, tile
about 88 px x sqrt(zoom) wide, shown from zoom 0.55, ships from 0.35): base by culture and
size, harbour (port), slipway (Shipyard level), walls (palisade / stone / star fort), ships by
heading; the overlay keeps names, banners and hit areas.

**The table frame fills the screen (as built, 2026-10-27; view only).** Owner: "There is this paper texture glitch to the top left when you zoom all the way out on the overworld. It's happening on the desktop as well." `table_frame.gd` set its full-rect anchors in `_ready` with `set_anchors_preset`, which (in the tree) keeps the control's current rect: 0 x 0, offsets of minus the viewport. So from the table style's landing (2026-10-14) the frame drew nothing (no parchment surround, ink border, vignette or tilt-shift), and when the viewport grew after the screen was built (a resized window or web canvas, the UI scale applied) it drew only the growth as a rectangle at the top left, all of it outside the map, so paper. Now `set_anchors_and_offsets_preset(PRESET_FULL_RECT)`: the frame is the viewport at every size and zoom, so the table style shows its parchment beyond the map's edge, the ink border, the vignette and the tilt-shift as designed for the first time. Probe `tests/zoom_probe.gd` (windowed: min, max and a middle zoom at the map's corner; `--grow` grows the viewport after the screen is built; fails if the visible frame is not the viewport).

**The table's sea on the real bathymetry (as built, 2026-10-22; view only).** Owner: "use the ocean and ocean floor of the relief map in the table overworld map". The table sea had five bands from the coast distance only. `water.gdshader` (`table = 1`) now also reads the same DEPTH field the relief sea uses (`dm`, metres) and colours it with a table ramp (brighter and more saturated than the relief's): sand-green under 1 m, turquoise to ~8 m, the shelf blue to ~45 m, a deep blue to 600 m, a dark navy past 2500 m. It is blended, not pasted: `table_depth` (0.75) of the depth ramp over the banded colour, plus a quarter-strength offset of the old band colour so the clean steps survive as soft shelves round every coast, and the light line on each band edge stays (a little weaker); banks (the Bahamas, Campeche) show as pale shallows, trenches go dark. Waves, ship bobbing (`SeaWaves`), the beach foam line and the sea lanes are unchanged. Low: the same colouring, still (a texture read, no animation). Frame time within noise (+1 ms of ~30 on a loaded machine).

**Beaches and cliffs on the overworld (as built, 2026-10-22; view only).** Owner: "we should have beaches shown on the overworld so we know where we can and can't land a ship to load or unload an army". `map_view.gd` samples every land polygon's outline every 4 map px once with the geometry (like the roads) and classes each sample by its land cell: a **beach** where `CFleet.land_ok`'s geometric part holds (a passable cell with open sea beside it: `CFleet.is_sea`, any sea in Rome), **cliffs** on any other coast (water no fleet sails, unclaimed land). Table: a pale sand ribbon 4 px with a soft edge and a faint foam line on the water side; cliffs a dark rock line with short hatch ticks. Relief: a thin sand band, a darker coast line. Both packs (Rome has no fleets but the rule is pack-agnostic). Offsets are rebuilt per zoom band (1.08 steps) on their own node, so panning redraws nothing. With one of our loaded fleets selected, the beaches beside the sea it reaches this turn are lit (a glowing sand-gold line, `MapOverlay.set_landing`); with an army selected that can board an adjacent fleet, its boarding beach. A tap on a lit beach is today's land-the-troops order; hints and the Sail toast say "a lit beach". Key rows Beach / Cliffs. Fleet sight `FLEET_R` is 3 (was 1; owner: "the ships need a much wider range of view").

**Roads and sea lanes on both map styles (as built, 2026-10-22; view only, data in `geo_west.gd` / `west.gd`).** Owner: "add
actual roads for any road cells that we have ... ocean trade routes on both maps". The West has 25 roads (445 road cells)
baked like Rome's. Relief: roads are the thin tan lines of before. Table: roads are dirt tracks, an ochre ribbon (2.4 px
core, a soft double edge to 4.6 px) broken by a gap round every settlement so the town models stand on it; rivers and
crossings as before. Sea lanes (every pack, both styles) are dashed pale curves between the ports, routed through open
sea by `campaign/clanes.gd` (round the islands, off the coast, never across land) and smoothed in `map_view.gd`; the table
style's dash is longer and white with a faint shadow. `SEA_LANE_EXITS` adds a lane from a port to the map edge (the Florida
channel). The rules for raiding or blockading a lane come later and read the same cells. Pathing: a march may be at most
25 % longer than the direct path unless the longer one gets there a whole turn sooner (`CGrid.find_path`, docs/CAMPAIGN.md).

**Overworld towns modelled into the landscape (as built, 2026-10-15, step 1; view only).** A town is no longer
a sprite but kit pieces placed on the real terrain.
- **Kit pieces** (`tools/structures/gen_spec.py` "pieces", `build.py` frame "auto", `pack.py`): `p_<piece>__y<k>`
  at 8 yaws (k * 45 degrees, front towards the south at k = 0; half-turn symmetric pieces 4, round ones 1, big
  landmarks 1 to 4): houses by culture and wall colour (colonial tile roof S / M, adobe flat roof, native hut /
  palapa / chief hut, Maya house and pyramid, haven shack / tent, Roman house / hovel / temple / basilica),
  chapel, church, cathedral, mansion, fort, fountain, well, walls (palisade, stone, bastion: straight 6 m, post /
  tower / bastion point, gate), quay, pier, crane, warehouse, shed, slipway, lighthouse, beached boats, trees and
  palms. Camera and light as before (52 degrees, NW, no bases, diorama finish). Atlases: big 2048 x 1024 (pieces
  at 4.2 px a metre, ships at 128) about 14.7 MB of video memory with its mask, small 2048 x 256 (pieces 1.97 px a
  metre) about 3.1 MB; Graphics Low loads the small one only.
- **Plan** (`town_plan.gd`, pure view, deterministic from the region index): `site(r)` is the static layout: the
  footprint (24 radii, cut by the coast field, steep ground and the half way line to the neighbours; the centre is
  shifted up to 8 px for the best fit), the way up the slope, the sea direction and shore points, street axis
  (along the contour on a hill, along the shore at a harbour, else seeded), 3 to 7 street polylines that follow
  the contour, house slots along the streets (growth order: nearest the plaza first) plus infill, ring slots for
  huts, the church spot (inland / uphill), the citadel on the highest ground, field and orchard sites on gentle
  ground. `plan(st, r)` is what the state shows: size by level (0.62 / 0.8 / 1.0 of the footprint), houses chosen by
  culture, the harbour only for a port and only when the shore is within reach (quays on the real shoreline, piers,
  warehouses, the lighthouse on the most seaward point, boats, the slipway and shed when the shipyard is built),
  walls walked round the footprint as a lattice path in 8 directions with towers and a gate where the main street
  leaves (the harbour side left open). One metre is 1.2 px at every zoom, so the town scales with the map and
  never outgrows its land. 49 plans cost about 350 ms once.
- **Draw** (`town_layer.gd`): a child of the screen's `world` (map transform: pan and zoom are free), one canvas
  item per town, drawn again only when its plan changes or the atlas size flips at a zoom threshold (only the
  towns on screen, 8 a frame), pieces sorted by y together with the map trees in the ring just outside the cleared
  ground. Overlay questions (label lift, banner side, fleet spot in the harbour's water, hit rectangle) come from
  `minis_layer.gd` statics fed by the plan. `minis_layer.gd` now only draws ships.
- **Ground** (`town_paint.gd`, `table_land.gdshader` uniform `towns`): the whole town ground (feathered clearing,
  packed earth, streets and plaza, ploughed fields and orchards, fallow meadow, tracks to the road lines, quays)
  and the cast shadows of every piece are painted once into a transparent SubViewport texture (2 world px a texel,
  3 on Low) when the map loads and again when a town changes; the land shader mixes it in before the hillshade, so
  it is lit like the land and has no patch edge. `footprint.gd` is gone: no redraw on zoom or pan.
  `landscape.gd` clears the forest inside each footprint and field and hands the ring trees to the town.
  2026-10-27: each town's lawn colour (from its region's `ground`) is resolved in `bake`, not in the deferred
  `_paint`: a pack switch (`CData.use_pack`) between the bake and the frame that draws it read a West region
  index (41+) out of the Rome `REGIONS` (`campaign_input_test` after `_dp_run`).
- **Landscape trees and rocks as models** (`landtrees.gd`, `landtrees.gdshader`, not Graphics Low): the map's
  tree kinds (broadleaf x3, pine x3, scrub x2, cypress, palm x2 in the tropics) and rocks (x3, crag) from the
  atlas, one MultiMesh at the old dots' positions and sizes, tinted by the palette, sorted by y; both atlas sizes
  are prepared as instance buffers at bake, a zoom threshold swaps one buffer. Their cast shadows are baked into
  the same ground texture. Low keeps the mesh dots.
- **One map look** (`map_look.gdshaderinc`, `map_look.gd`): the terrain, pieces, ships and trees include the same
  constants (north-west light, ink colour, four light bands) and share one gradient-map LUT and one tiling grain
  texture sampled in screen space; the pieces' light is snapped to the terrain's bands, saturation 1.16 after
  the LUT, the coast ink on silhouettes. Graphics Low: LUT and saturation only (no bands, no grain).
- Costs (desktop, `cbench.gd`: steady frame at zoom 1.2 and a sweep 0.6 - 2.4 - 0.6, vsync off): the map is redrawn
  on zoom only after a 35 % change or when the zoom settles (the old path redrew it on every pan or zoom frame);
  High: steady 7.8 ms (HEAD 10.1), sweep worst frame 28 ms (HEAD 54), 7 of 400 frames over 16 ms (HEAD 399, the
  rest of the sweep averages 11 ms against 35); Low: steady 8.4 ms (HEAD 8.0, +4.7 %), sweep worst 33 ms, 8 over.
  The frames still over 16 ms are the map's own few redraws. After repacking the atlas run `godot --headless
  --import`. Not yet seen on the Tab S7. Step 2: landmarks (El Morro, Cartagena's walls, Tayasal's temple), growth
  polish, ships' baked contact shadow (they keep the per-frame one).
- **Follow-up (2026-10-15, view only).** (1) A tap anywhere on a town's model (an ellipse over `Minis.model_rect`,
  `MapOverlay._town_at`, nearest centre when two overlap) is a tap on its node for every map action
  (`settlement_at`); banners and fleets still win; a fleet tapped onto a town sails to its harbour cell.
  `tests/town_tap_test.gd`. (2) Army banners at a modelled town stand on land: `_side_spot` tries the side away from
  the harbour, the other side, below, above (each nearer in steps) and takes the first whose banner corners are on land
  (`Geo.region_at`, cached per zoom); the armies' cells were on land (Syracusae's site cell is the town's), it was the
  side offset pushing banners onto the water. (3) Too much sand: `table_land.gdshader` had the coast band inverted
  (`1 - smoothstep` made all low flat land sand); now a band along the coast, warm tint of the shader and LUT eased,
  wooded ARID / DRY regions less sandy in `landscape.gd`. (4) Close towns push their centres apart (scoring term
  in `_make_site`), overlapping labels stack upwards. (5) Native kit: `longhouse`, `rack`, `stilt_house`,
  `maya_platform` pieces (gen_spec.py, atlas repacked), native villages 11 / 17 / 22 huts, council longhouse from
  level 1, drying racks, more garden fields, stilt houses on the shore; Maya temple platforms by the plaza.

- **Step 2: landmarks and visible growth (2026-10-15, view only).** Rule of cool mixed with reality: slightly exaggerated,
  instantly readable silhouettes. (1) **Landmark pieces** (gen_spec.py "landmarks and growth", diorama finish, asymmetric
  ones at 4 yaws, the rest at 1; the big atlas is now 2048 x 1152, `pack.py` rounds the height to 64): `morro` (El Morro of
  Havana, triangular on its rock with the lighthouse), `fuerza`, `san_felipe` (terraced hill fort), `morro_sj` (San Juan, tiers
  + sentry boxes), `harbour_fort` (square, four towers, sea battery: Portobelo's two forts and every West port's first fort),
  `san_marcos` (star fort in its moat), `alcazar` (Santo Domingo), `ulua` (fortress on its rock island in the roads),
  `itza_temple` (Tayasal, the tallest silhouette), `fort_charles`, `tavern`, `gallows`, `rock_fort` + `careened` (Port-de-Paix),
  `baluarte` (Campeche's walls), `twin_cathedral` (Merida), Rome: `capitol`, `byrsa`, `cothon` (circular naval harbour),
  `euryalus`, `acropolis`, `greek_temple` (Massalia; Alexandria is not a region). `town_plan.LM` maps a region key to its
  landmarks (where: harbour mouth headland / other end / highest ground / offshore rock / between plaza and sea / a row
  along the shore / by the water; least walls `wl`, least level `lv`); `_landmarks` places them before the houses (which
  keep clear: collision radii in `PD`), the lighthouse step is skipped when the Morro has one. They show whatever the owner
  (tinted to it, so a captured Spanish fort stays) and need walls >= 1 (San Marcos 2, Cartagena's long sea walls 2 with a
  baluarte every fourth piece). Cartagena's walls, Campeche's walls (bastioned with baluartes from walls 1, harbour
  open), Merida's cathedral, Santo Domingo's cathedral from level 1 and Rome's Capitol from level 1 replace the generic
  piece. (2) **Growth** (all read-only from the state, `TownPlan.facts` / `sig`; deterministic per region so a town keeps
  its layout and gains houses): level (houses 8 / 16 / 28 in towns, a second street ring `s["ring_road"]` with houses
  along it from level 1, the church / cathedral as before), **walls in the West** follow the walls history: 1 a harbour
  fort beside an open port (inland towns a palisade), 2 the fort plus a stone curtain on the landward side, 3 the full
  curtain with bastions (Rome: palisade / stone / bastions; natives get more watch posts from 2), shipyard level (1 a
  slipway + shed + crane, 2 a second slipway across the quay, 3 a second crane and a second shed), market level and town
  level (a warehouse more from market 2; moored ships in the roads: `_moored`, up to 3, drawn from the ship atlas with a soft
  shadow, none counted in the label extents), a **sack** (`regions[r].sacked`, up to 8 turns: 55 / 30 / 12 % of the houses
  burnt, smoke column, fading by age), a **siege** (`CState.siege_at`: a ring of tents, guns and flags outside the
  footprint in the besieger's colour, items may carry a faction as a 4th element). The layer's signature is
  `TownPlan.sig`; the ground and shadows repaint only when a plan changes. Gallery and strips in the session scratchpad
  `towns3/`.

- **Step 2b: ships, camps, neighbours (2026-10-15).** Fleet spot (`water`) is found by `_find_water` (open water searched
  seawards along the harbour side, disc tested against the coast field). Moored ships (`_moored`): at most 2, whole hull
  footprint wet with a margin (`_hull_wet`), searched seawards, spaced from each other and from the fleet spot, on the
  side opposite the fleet row; yaws 2 / 6 (bow-on slivers) are never used, a hull takes the nearest of the other six to
  the quay. A port with no open water has no ships. New pieces `camp_tent` (off-white canvas ridge tent, faction pennant),
  `camp_fire`, `camp_stakes`, `camp_earth` (gun mound), bigger `camp_flag`; `_siege_camp` uses 30 slots on land only,
  stakes / earthworks with guns and flags facing the walls, tent rows behind (a third row where the coast cuts the ring),
  campfires. Neighbours within 2.2 town radii shrink both footprints (down to 0.42) and the centre never drifts toward
  them. `tests/town_plan_test.gd` checks every West and Rome port.

### Fleets join by tapping (as built, 2026-10-20)

Controls (campaign map, fleets): with our fleet selected, a tap on another
fleet of ours (not the flota) is a join: within a cell it is an `fmerge`
order at once (the merged-into fleet is selected, "Joining"); farther it is
a voyage to it (`fmove` with `tgt` = that fleet, drawn with the merge
glyph) that merges on arriving and goes on from turn to turn (`join` on the
fleet, dest refreshed to the target's cell) until it merges, the target is
gone, or Cancel / the same tap again. A tap on the selected fleet closes
the panel; an enemy fleet is an attack; an army selected + our fleet is
boarding. The fleet card has a Join button for each fleet alongside. Rules
in CAMPAIGN.md "Fleets"; no `CState.VERSION` bump.

### Overworld settlement markers and banners at towns (2026-10-22)

- **Every settlement has a marker that is its tap target.** Owner: "not all of the cities have icons in the Caribbean, some
  are just floating names, which makes them really hard to click." The relief style always drew `draw_site` (a disc in
  the owner's colour, a white rim, a wall ring for walls 1-3), so the floating names were the **table style's**: from
  zoom 0.55 the town models replace the icons, and the small or sparse ones (a level 0-1 hamlet of 8-14 pieces, 45-90
  world px wide, a hut at zoom 0.6) were a name over a few huts. Now the overworld overlay draws the disc over a model
  that is `Minis.weak(zoom, r)` (under 96 px wide on screen or 20 pieces or fewer; the model's piece count is in the
  town layer's `info`) at 85 % size, and in the relief style as before at `_site_rad` (the level's radius, at least
  4.5 / 6 / 7.5 px). A settlement with a harbour (`CFleet.harbour`) carries a small anchor mark beside the disc
  (`draw_harbour_mark`). The names stay above the marker. `settlement_at` takes a tap within 22 px of the anchor (was
  16), except within 30 % of a cell's width of the centre of a ring cell (a march or a siege camp laid on a cell next
  to the town stays that cell's tap); the model's ellipse still takes taps over big models.
- **Banners at towns.** A garrison's banner (and an army standing at a model) must stay with its own town; the first
  version put Veracruz's new 2-stack far west of the town, on the besiegers of Orizaba. `map_overlay.gd`
  `_army_positions6` places in three passes with one list of taken rectangles (banners and the five tents of every
  siege camp): field armies on their cells; then the armies of each town, a stack of banners, on a 24-spot ring at the
  town's footprint (the model's built-up core, 70 % x 85 % of its rectangle; in the relief style the marker with its
  walls) plus a banner, keeping the spots wholly on land and free, scoring the one furthest from the nearest other
  town (the side away from neighbours), not on the harbour side, not inside another town's model or siege ring, not
  over a besieger's own cell, beside the town rather than above it (the relief style tries the spot under the marker
  first, as before); with none free the stack goes under the model and lower by a banner while taken; then each
  besieger's group on its cell of the ring, and when that is taken pushed along the ring and out along up to three
  more rings (a banner's height apart), the nearest free spot wholly on land (any free spot when the land has none).
  `tests/banner_test.gd` (West table, Rome relief; every settlement, a garrison of 3 and 1 / 3 / 8 besiegers, two zooms:
  no two banners overlap, the garrison touches its footprint, the besiegers keep to the rings).

### Garrisons on the town, armies stable across zoom, a quieter port mark (2026-10-23)

Phone playtest: "when an army is in a city, the marker should be on top of that actual city. Right now it is to the side
with a small indicator and it results in weird pathing back to the city and then out again"; "the armies seem to move to
different locations when zoomed out vs zoomed in"; "what are the anchor markers?" The 24-spot garrison ring of "Banners at
towns" above is gone (`_garrison_spot`, and `_model_at`, which moved a free army standing at a miniature town beside it
only while the model was drawn, i.e. with the zoom). The rule now: an army inside a settlement (`CRules.inside`) is drawn
on it, the stack's first banner centred on the marker (relief style) or the model's footprint centre (table style,
`_garrison_centre`), the others one banner height lower each (the name label stays above, not moved); a free army stands
on its own cell at every zoom, armies sharing a cell side by side as before; besiegers keep their ring cells and
`_ring_nudge` (still in screen pixels, so a nudged besieger can differ a little between zooms). The halo and the tap target
use the same positions. The planned path of an army inside a town (`_path6`) starts at the settlement's site point, so it
leads straight out of the town. The harbour mark is 75 % of its size with a disc alpha of 0.6, and the Key has a row for it
("Port: an anchor beside the town; ships dock and are built here"); the port rule is in sea.md "Port rule" (27 / 37 ports
instead of 29 / 43). `tests/banner_test.gd` still checks overlap and the besiegers' rings.

### Overworld view layers follow the pan every frame (2026-10-22)

The ships (`minis_layer.gd`) are screen-space, so unlike the armies (slid by the overlay) they are redrawn; on Quality Low the 10 Hz throttle now limits only the bobbing, and a frame where the overlay transform or zoom changed always redraws (measured max lag while panning 21.6 px before, 0 after; High was 0 already: the screen sets the view in its own `_process`, a parent of the layer, so it runs first). The town and fog layers sit in the scaled world node and the figures redraw on every transform change, so they never lagged. Probe: `tests/zoom_sweep.gd -- --lag`.

### Subtler sea lanes, explained last-seen markers (2026-10-23)

Phone playtest: the trade-route lines were too loud, and the faded markers the fog leaves for an enemy army or fleet out of sight were not understood. The sea lanes are about half as loud (relief: alpha 0.6 -> 0.32, width 1.6 -> 1.25; table style: alpha 0.62 -> 0.38, halo alpha 0.22 -> 0.10, width 1.9 -> 1.5); the raided lane (bold red) is unchanged, since it is the player's signal. The marker painting is the static `MapOverlay.draw_last_seen(ci, c, m, fleet, col, n)`, shared by the map and the Key; with the fog on in a grid campaign the Key gains two rows after the army rows ("Last seen: an enemy army that was here on that turn (out of sight now; tap it)" and "Last seen: an enemy fleet, likewise"; the Key rebuilds when the fog turns on or off). The marker's small label now reads "seen tN" and shows at every zoom (11 * max(scale, 0.8) px), and the idle campaign hint ends with "Faded markers: where an enemy was last seen." while the fog is on.

### Every land cell belongs to a region (as built, 2026-10-27; West map data)

Owner (Costa Rica screenshot): a block of land between Bluefields, Granada and Talamanca was dark and unused and the armies waded the sea to avoid it. The West map had six unclaimed blobs (852 cells, `,` in the grid, impassable) carved by the hand-written `PHANTOMS` of `geo_west.gd` (extra Voronoi sites that kept the coastal regions from reaching inland). The West `PHANTOMS` is now empty (Rome keeps its own); `MapGeo._build_cells` therefore gives every land polygon to the nearest region site and `tools/campaign_grid.gd --pack=west` prints no corridor or connectivity fix and leaves no `,` cell (0 of 852). No region was added; every settlement and port cell is unchanged. Who took each blob (cells): the Pacific side of southern Mexico and Central America, 532 cells (x 0-63, y 69-95): Tabasco 123, Orizaba 120, Tayasal 118, Comayagua 105, Granada 43, Veracruz 14, Trujillo 8, Cabo Gracias 1; the Costa Rican interior (70): Talamanca 28, Granada 22, Bluefields 20; Cumana / Calabozo (148): Cumana 140, Calabozo 8; Barquisimeto / Calabozo / Maracaibo / Mompox (73): Mompox 29, Barquisimeto 27, Maracaibo 15, Calabozo 2; Cartagena / Darien / Mompox (24): Mompox 20, Cartagena 4; the Orizaba / Tampico edge (5): Orizaba 5. Roads: the 25 traced roads are unchanged (445 road cells, all on land before and after); the Bluefields - Talamanca land route had no road, so a "Costa Rica trail" was added (`ROADS`: Bluefields south along the Bluefields / Talamanca ridge foot to Talamanca, 22 road cells; 467 road cells on 26 roads). `CGrid.WATER_STEP` is now 20, the ridge cost (was 10, the flat cost): an amphibious army takes coastal water only where no land path of lower cost exists (`campaign_rules.md`, amphibious armies). Rome has no wet cells and no phantoms touched: its grid, campaign_sim hashes and pins are unchanged; the West pins moved (STATUS, `tools/balance/pins.json`).

### The chart sea, zoomed-out detail, hint plate (as built, 2026-10-27; view only)

Owner: "Rome the edges of the overworld fade out to a drawn map style which I like. Right now it feels like the overworld is floating over an ocean texture when you zoom out." Nothing in `sim/` or `campaign/` changes.

- **The deep sea fades into the chart** (`water.gdshader`, Terrain view, table and relief, both packs; the political view sets `chart = 0`). Blend `cf = max(smoothstep(400, 560, d), zone) * mix(0.5, 1.0, smoothstep(80, 400, depth_m))` (depth only delays the fade, to half strength in the shallows: far shallow banks go half way to the chart and keep a pale turquoise shoal tint; and the Terrain view's sea is 20 % less saturated before the blend) where `d` is the distance to the nearest land in map px (about 1.1 km a px) and the depth gate delays the fade in the shallows (under about 80 m): the shallows, the turquoise bands, the surf and the shelf keep their colour wherever they are. The baked COAST field stops at about 72 px, so `map_view.gd _chart_tex()` builds a coarse distance field once per pack (the coast field on cells of at most 8 map px, 6.7 on West and 7.5 on Rome; a true Euclidean distance, Felzenszwalb's two-pass transform, then two 7-cell box blurs, about a Gaussian of 2.8 cells, sampled with linear filtering; L8, px / 3, up to 765 px; outside the baked window = far; about 250 ms West and 90 ms Rome in a debug build, once). The sea colour goes to `chart_paper` (0.80, 0.76, 0.60; the frame's paper averages 0.84, 0.76, 0.58, so a touch cooler and darker; a shade darker still with depth) at 94 % of `cf`; across the band the blue first loses saturation (half of it at the far end) and lightens to the chart tone, so an island carries a soft pale coastal wash, not a halo, and on High engraved wave hatching is mixed in at up to 62 % of `chart_ink` (0.28, 0.38, 0.44): rows 7 map px apart of short tapered lens strokes (hashed per cell, about 60 % of cells, a slight sine wander), two octave layers cross-faded by `fract(log2(map px per screen px * 1.3))` so rows stay 9 screen px or more apart and nothing pops while zooming; stroke half width `max(0.6 px, 4 % of the row gap)` on screen. Static (no animation). Low (`hi = 0`): the tone only. The shelf-break line fades out in chart water. Rome's enclosed Mediterranean stays mostly blue (nothing is 220 px from a coast); the Atlantic strip, the Libyan sea corner and the far corners of the West map become chart. **Pushed out and rounded (2026-10-27, owner: "creeping into the usable map", "rather star-like")**: the land-distance rule now starts at 400 map px and completes at 560 (a box-blur bug had inflated the first numbers: measured, the SE Caribbean basin is about 260 px from land, the Gulf's centre about 320, the open Atlantic 570 and more), so by itself it charts only the far Atlantic. The field is a true Euclidean distance (circular contours, no chamfer star). On top, a hand-authored chart zone per pack (`CHART` in `geo_west.gd` / `geo_rome.gd`, like PHANTOMS: polygons in [lon, lat] of open ocean, 120 to 150 px off every coast): `_chart_zone_tex()` rasterises them on 24 px cells and stores the signed distance to the nearest edge (inside positive, +-150 px, L8, two EDTs and two small box blurs), and `zone = smoothstep(-75, 75, d)` is max-ed into `cf` in water and fog alike (a soft 150 px edge band). West: the Gulf's centre, the Atlantic north and east of the Bahamas and the Antilles, the Pacific off Mexico and Central America; nothing in the Caribbean. Rome: only the Bay of Biscay corner and a small patch off Morocco (the Atlantic strip and the Libyan sea are too narrow to keep 150 px of blue off every coast), so the Mediterranean stays blue and Rome shows hardly any chart. **Baked (2026-10-29)**: both fields are assets now, see below. The sea lanes and the flota route draw over it unchanged. The fog of war (`fog_layer.gd` + `fog_layer.gdshader`, which reads the water's `chart_d` and depth textures and the same `cf` rule) is 0.6 x as strong over chart sea, full over land and the shelf, so unseen far sea is a dimmer parchment, not dark grey (the look shots are `--nofog`; `look2_west_table_min_fog.png` is with fog).
- **The chart fields are baked (2026-10-29; view only, the picture is identical).** `tools/bake_chart.gd` (`godot --headless --script res://tools/bake_chart.gd -- --pack=west|rome [--check]`, then `godot --headless --import`) runs the same two builds (`MapView.chart_build_d()` / `chart_build_z()`, the code the runtime fallback uses) and writes `assets/chart/<pack>_chart_d.png` (the coast distance, L8, map px / 3; West 564 x 354, Rome 368 x 187) and `_chart_z.png` (the zone, L8, (d + 150) / 300 * 255; West 157 x 98, Rome 115 x 59), plus the sidecar `<pack>_chart.json` (the sizes and `key` = `MapView.chart_key()`: pack, hashes of `LANDS`, `CHART` and the baked coast field, the fine grid size and sample step, the map size). The PNGs have ordinary `.import` files (lossless, no mipmaps), so the web export ships them. `_chart_tex()` / `_chart_zone_tex()` load them when the sidecar exists, its key equals the pack's current `chart_key()` and the texture sizes match, and otherwise fall back to the runtime build, so a changed coastline, `CHART` polygon or relief just costs the build again until the pack is re-baked (`--check` rebuilds and compares with the files on disk: differing pixels and max delta, PASS at 0 / 0). `chart_build_ms` is the load time when baked. Map open, debug build: West 252 ms -> 2 ms, Rome 88 ms -> 1 ms for the distance field, the zone field 25 / 11 ms -> 1 ms (the key hashing is inside those 2 ms; the coast field the key needs is built anyway for the water shader, about 50 ms). Verified: `zoom_probe --nofog --fixed-fps 60` shots (min, 0.6, 1.0, max; both packs) baked against runtime are byte-identical (0 differing bytes). (Note 2026-11-05: re-checked for the "bake the chart field instead of drawing it every frame" leftover: it is this bake, landed 2026-10-29; the sea shader only samples the two L8 textures, nothing is rebuilt per frame, `--check` passes. No further bake to build.)
- **Zoomed-out level of detail** (`MapView.far_lod`, `LOD_ZOOM` 0.55 = `Minis.SITE_MIN_ZOOM`, hysteresis 4 %: far below 0.528, near again from 0.572; `update_lod` is called every frame from the screen's `_tick` and redraws the map and the coast node only when it flips). Far: ordinary settlements are dots at half the marker radius (no walls ring, no harbour mark; capitals and key cities keep their marker, star and name; other names are hidden; a modelled town still shows its mini between 0.528 and 0.572), the owner washes are 1.6 x their alpha capped at 0.5 (terrain 0.30 -> 0.48, table 0.15 -> 0.24), the sea lanes' width 0.7 x (dash lengths unchanged); the flota route, the Key page and the hint text unchanged.
- **The hint's plate**: a translucent dark rounded `Panel` (0.04, 0.05, 0.07 at 58 %) behind the hint label, sized to the wrapped text (`_fit_hint_plate`, refit when the text or width changes). **The vignette** of `table_frame.gdshader` is a third lighter (0.27 -> 0.18).
- Probe: `tests/zoom_probe.gd` gains a middle-zoom shot on the Gulf coast (West: Veracruz, Rome: Massalia) and `--nofog`; `tests/look_bench.gd` times steady frames at 1.2, 0.6 and the minimum zoom.

### The visual pass (plan, 2026-10-27; agreed with the owner)

The owner, on the visual review of 2026-10-27: "I like all of your suggestions
for visual improvements. Lets do that next." The overworld's identity is the
painted-miniature towns, the inked coasts over the relief, and the chart sea on
the parchment table; everything below is brought to that standard. View only,
no sim or campaign change, no hash moves; each part its own build and commit.

1. **Lines as ink.** Province borders are drawn as curves: each shared edge
   between two regions (junction to junction) is smoothed once (Chaikin, two
   rounds, the same polyline for both neighbours so they agree), and a border
   vertex within 12 map px of a river snaps to the river. Roads are Catmull-Rom
   curves through their traced cell centres with a hand-drawn waver (a small
   deterministic offset per vertex, seeded by the road index), drawn as a dark
   edge with a lighter centre in the table's brown. The map's geometry (the
   grid, the cells) is untouched: smoothing is a drawing step over
   `MapGeo` cells and `road_line` in `map_view.gd`.
2. **Markers in the chart's language.** Armies: a standard (a pole with a
   swallow-tailed pennant in the faction colour carrying the crest) with the
   strength on a small roundel at its foot; fleets: a sail glyph with the
   same roundel. Towns below the minis' zoom: ink symbols by level (a dot, a
   small circle, a circle with a tick, a ring with battlements, a star for
   capitals) instead of the grey discs; the last-seen (faded) markers keep
   their meaning. Sea lanes: faint rhumb lines (thin, long dashes, 0.35
   alpha); the flota route keeps its red dashes. Legibility first: the
   strength number and the crest stay readable at phone size.
3. **Woods as patches.** The map's tree sprites cluster into patches by the
   region's forest share, each patch with a soft drawn edge (a darker green
   scalloped outline under it) and fewer single trees in the open; the same
   density as today over a region, so the forest reads as a wood, not as
   confetti.
4. **HUD chrome in the table's language.** The campaign and battle panels,
   bars and plate buttons keep their dark fills and contrast (phones over a
   busy map) and gain an inked double rule with small corner marks, the top
   bars a dark wood band with a thin brass rule; the same theme kit for both
   screens (`ui_kit.gd` / the theme): one pass through the kit, not per
   screen.
5. **The battlefield ground.** `game/terrain_layer.gd` + `terrain.gdshader`:
   painterly variation of the base ground (two octaves of grass and earth
   patches tinted from the palette, a soft brushed grain), the woods' canopy
   drawn as clumped crowns with a drop shadow and a darker scalloped edge
   rather than a uniform carpet, field and track edges softened; the diorama
   and painterly looks both get it (their grading applies after). Soldiers,
   houses and the kit pieces are unchanged.

Each part is measured for cost on the desktop benchmarks (`tests/look_bench.gd`
for the overworld; the battle's `--bench` run for the ground) and ships with
before / after screenshots for the owner's eye.

### Markers in the chart's language (as built, 2026-10-27)

Part 2 of the visual pass, view only (`map_overlay.gd`, a few lines in `map_view.gd`).

- **Army standards.** `draw_banner` (same signature, same returned hit rect, so taps and the map key do not
  move) draws a thin pole with a gold finial, a swallow-tailed pennant in the faction colour (27 x 16 px, about
  1.6 times the old emblem flag's area) carrying the crest at 13 px (was 15 px above the shield's edge, now
  inside the pennant), and the strength on a parchment roundel with an ink rim (radius 9, 14 px ink figures
  instead of 15 px white outlined ones; wider counts shrink to fit) at the pole's foot. The size floor is
  `max(m, 0.8)` so the standard stays as readable at the phone's zoom as the shield was; the strength bar
  stays under it. A player's army has a white rim on the pennant and roundel, the AI's is ink only. The
  selected army (`glow > 0`, passed by `_army_marker` and the map key) lifts 3 px and gets a gold rim; the
  pulsing halo is now a gold disc behind it instead of the old rectangle. Because the lift needs a redraw,
  `campaign_screen.gd` redraws the armies part when the selected army changes (one condition added).
- **Fleets** (without a painted ship): a triangular sail in the faction colour (and a lighter jib) on a dark
  hull with the same roundel for the ship count; with a painted ship the roundel replaces the black count plate.
- **Last-seen markers** are unchanged (faded shield / hull, dashed edge, "seen tN").
- **Towns far away** (`far_lod` where the minis do not draw): `draw_far_site`, an ink symbol over a tiny parchment
  disc with the owner's colour as a thin ring (grey when unowned): level 0 a small circle, 1 a circle with a
  tick, 2 a ring with six battlement notches, a capital a star (a key city the white star as before), a port a
  small ink anchor. There is no hamlet level in the data, so the plan's dot is not used. Names stay for
  capitals and key cities. Walls are not drawn when far (the dots had none).
- **Sea lanes** in the table style's Terrain view are rhumb lines (`MapView.rhumb_on()`): 1 px, dashes 16 / 9,
  alpha 0.35, no shadow; the Political view and the relief style keep their old look; the lanes at war cut
  their dashes the same way (`MapView.lane_dash` / `lane_gap`); raided lanes and the flota route are unchanged.
### Lines as ink and woods as patches (as built, 2026-10-27)

Parts 1 and 3 of the visual pass, view only (no sim, campaign or map data change, no hash moves).

- **Borders as ink** (`map_geo.gd smooth_cell(r)`, cached per pack in `_smooth`, built for all regions on first use). Each region piece's ring is cut into runs by what lies across each segment (a probe 0.6 px outside its midpoint: `region_at`, another region = a shared edge, the sea = coast). A shared edge is made once per pair of regions (the second neighbour finds the first's run by its end points, 2 px tolerance, and reuses it reversed), so both draw the identical curve. Steps: a run within 12 px of a river is cut into 10 px pieces and its inner vertices within 12 px of the river move onto it (the snap); otherwise, since a Voronoi bisector is ruler-straight and Chaikin leaves a straight line straight, the run is cut into 24 px pieces and each inner vertex moved sideways by up to 4 px (hash of the two region indices and the vertex index; a decision beyond the plan, without it nothing visibly changes); then two Chaikin rounds, ends fixed. Coast runs are the real coastline, untouched. `_draw_edges` (owner band, table border, independent dashes, blocked and target outlines), the selection outline and `cell_meshes` (the owner washes and pulse tints, so they meet the ink; a ring that does not triangulate falls back to the plain one) use the smoothed pieces; `region_at`, the anchors and the grid tool keep the plain cells.
- **Roads as ink** (`MapView.road_curve`): the traced cell centres (the same diagonal-corner skipping) with a waver of up to 2 map px per inner vertex (hash of road and vertex index, no RNG; ends fixed), a Catmull-Rom curve 4 samples a span (`Geo.catmull`). The town paint's track bake and the cuts at the towns read the same lines. Table style: a dark brown edge line (core width + 1.6, 62 %) and a lighter centre (core - 0.5, the track brown lightened 0.38, 90 %); the soft ochre ribbon is gone. Relief: the curve with a dark edge (ROAD_W + 1.5) under the brown. Bridges and fords unchanged.
- **Woods as patches** (`landscape.gd _patchify`): the plain scatter gives each region its count N (the `base` trees, positions unchanged). The same loop also makes a candidate pool 2.5 x as big (extra trees hash with `q + 4099`; pool trees never enter a town's ring list). Per region: 10 % of the base trees stay where they are (singles); one patch centre per about 22 trees (1 to 24, picked from candidates in hash order at least 34 px apart, each with a reach of 12 to 28 px); the other N - singles trees are the candidates with the highest `exp(-(d/reach)^2)` of their nearest centre plus 0.25 noise, so the count per region is the same and the trees gather round the centres. Under each kept patch tree one soft disc of darker green (0.07, 0.20, 0.06 at 14 %, radius 8 + tree radius, a wobbly broadleaf ring, one per 8 px cell so they do not stack to black) goes into the glyph mesh below the specks, so the wood has a scalloped shadowed edge (also in the table style, whose tree models draw above the mesh). `LOW_TREE_ZOOM` and Quality Low unchanged; `tree_count` unchanged.
- **Cost** (`tests/look_bench.gd`, steady frame mean, ms, base 4bf0a05 / after; the desktop's frames are 38 ms west, 19 ms Rome, noise about 0.5 ms): west table 1.2: 38.4, 38.0 / 39.5, 39.3 (+0.7 to +1.1); 0.6: 36.2 / 37.5; 0.226: 31.5 / 32.6. Rome table 1.2: 18.6 / 19.7 to 19.8 (+1.1); 0.6: 18.8 / 20.9; 0.379: 17.8 / 19.5. The border curves are the cost (about 1.2 ms with 14 px steps, about 0.7 with 24); the roads and the discs measured nothing. Bake: the pool adds a third of a second to a glyph bake at most (not measured separately).
- **Open**: the border waver and the soft discs are by eye, not tuned on the phone; `zoom_probe.gd` gained `--at=REGION_KEY` for the middle shot.

### Overworld frame time (as built, 2026-10-27)

View only (nothing under `sim/` or `campaign/` changed, no hash moves). The owner: "The web build is starting to lag a
bit even on my desktop."

- **Profile, not guess** (`tests/look_prof.gd`, new: the look_bench campaign at zooms 1.2, 0.6 and the minimum, each
  layer hidden in turn, 120 steady frames each; a layer's cost is the median frame with everything minus the median
  frame without it; also the draw calls per frame). West, table style, 2000 x 923, this desktop (RTX 3070, GL
  Compatibility), ms (draw calls the layer removes, read at 0.6; noise about +-1 ms):

  | layer | before 1.2 | 0.6 | 0.226 | after 1.2 | 0.6 | 0.226 |
  |---|---|---|---|---|---|---|
  | whole frame (median) | 27.2 | 27.9 | 25.1 | 6.1 | 6.1 | 4.7 |
  | territory edges (owner bands, borders, independent dashes) | 6.5 | 7.2 (460) | 6.5 | 0 | 0 (1) | 0 |
  | coast node (coastline, roads, rivers, crossings, sea lanes) | 8.0 | 8.5 (889) | 7.0 | 0 | 0 (34) | 0 |
  | beaches and cliffs | 6.1 | 8.1 (2757) | 5.2 | 0 | 0 (1) | 0 |
  | overlay (sites, fleets, armies, paths) | 2.6 | 6.1 (1180) | 4.5 | 2.9 | 3.5 (1180) | 3.3 |
  | ... of it settlements and names / fleets / armies | | | | 0.8 / 1.1 / 0.4 | 1.7 / 1.3 / 1.1 | 0.1 / 0.4 / 0 |
  | water shader, table frame shader, land / relief, map's own drawing, trees, towns, minis, fog, UI | each within noise (under 1 ms) | | | the same | | |
  | the sea, land and frame shaders alone (everything else hidden) | 1.4 | 1.7 | 0.6 | 1.4 | 1.6 | 0.6 |
  | draw calls a frame | 5444 | 5693 | 5676 | 1374 | 1624 | 1609 |

  The frame was the CPU recording draw calls, not the GPU: in GL Compatibility every antialiased `draw_polyline` is
  three polygon commands (the middle strip and two feather strips), each its own draw call, and every antialiased
  `draw_multiline` segment nine primitives recorded one by one each frame. The edges, the coast and the beaches were
  about 4300 of the 5700 draw calls; the shaders (the sea, the frame's screen-texture read, the land) cost little on
  this GPU, so they were left alone. The beach node's 2757 calls came from four polylines per beach run (289 runs).
- **The change: ink meshes** (`game/campaign/ink_lines.gd`, `ink_lines.gdshader`). A batch records polylines and
  multiline segments in drawing order and makes ONE triangle-strip mesh whose vertices are only codes (side, cap,
  segment corner; the polyline's id); the vertex shader rebuilds, per vertex, exactly the geometry Godot's
  `canvas_item_add_polyline` / `canvas_item_add_line` make for `antialiased = true` (renderer_canvas_cull.cpp 4.7: the
  compensated width, the bisector clamped to 3, the 1.25 px feathers, the caps and the end corner's swapped
  diagonal; a line's quad and eight feather quads) from the points (a float texture, read with `texelFetch`) and the
  width scale `lw` (a uniform). Colours are a parameter texture (an owner change recolours without a rebuild).
  Templates are cached per polyline length, so a batch is built with native array calls per polyline, not per
  point. A zoom sets a uniform; the mesh is rebuilt only when what it shows changes. Anything else drawn on the
  node passes through the shader unchanged. Used by:
  `_draw_edges` (`_edges_ink`: per region the owner band or the independent dashes, then every border; rebuilt when
  a region turns seen / independent / owned or the style changes; the target and blocked outlines stay ordinary
  draws after it), `_draw_coast_body` (coastline, tracks or roads, rivers: per pack and style), `_draw_beach_node`
  (`_beach_ink`: the runs moved along their normals by the band's scale as the shader's offset scale `ls`, so one
  mesh serves every zoom band; the cliff ticks' stride is per band, a mesh per stride, at most a handful), and the
  sea lanes (`_draw_lanes_ink` on a new child `_lane_node` of the coast node, drawn right after it: rebuilt when the
  dash cut changes, as the dashes were).
- **Devices without vertex texture reads** (Chrome on the Tab S7's Adreno 650 draws nothing from them, see
  `soldier_layer.gd`): `InkLines.probe` draws one line by the shader into a 16 px SubViewport once when the map opens
  and reads it back (console `INK_PROBE drawn=N state=S`); a device the battle's soldier probe already sent to the CPU
  path (`[video] soldiers = cpu`) and headless runs skip it. Until it passes, and where it fails, each batch replays
  its recorded calls as the `draw_polyline` / `draw_multiline` they stand for: the old picture at the old cost.
  `--ink=0|1` (web `?ink=0|1`) forces either.
- **Measured** (`tests/look_bench.gd`, steady frame mean, ms, two rounds each; base de2f911):

  | | West table 1.2 | 0.6 | 0.226 | Rome relief 1.2 | 0.6 | 0.379 | Rome table 1.2 | 0.6 | 0.379 | West relief 1.2 | 0.6 | 0.226 |
  |---|---|---|---|---|---|---|---|---|---|---|---|---|
  | base | 30.6, 29.7 | 29.6, 29.4 | 29.2, 28.8 | 10.5, 9.6 | 9.7, 8.9 | 9.0, 8.7 | 16.6, 17.0 | 18.4, 17.2 | 16.9, 17.1 | 22.7, 22.9 | 19.7, 19.8 | 17.8, 17.9 |
  | edges, coast, beaches as ink | 13.4, 14.0 | 13.9, 13.7 | 12.4, 12.5 | 6.3, 6.2 | 5.7, 5.6 | 5.3, 5.2 | | | | | | |
  | + the sea lanes as ink | 7.9, 7.1 | 8.0, 8.2 | 6.1, 6.9 | | | | | | | | | |
  | final (with the probe) | 7.0, 7.2 | 7.5, 7.8 | 6.2, 6.4 | 4.4, 4.4 | 4.3, 4.5 | 4.1, 4.4 | 4.4, 4.8 | 5.6, 5.5 | 5.0, 5.2 | 7.5, 8.0 | 6.7, 7.3 | 6.9, 6.6 |
  | `--ink=0` (the replay) | 29.0 | 29.3 | 27.5 | | | | | | | | | |

  `tests/zoom_sweep.gd` West table (2000 x 923): pan 20.1 -> 4.3 ms median (worst frame 54 -> 6 at 1.2), wheel zoom
  24.0 -> 5.0 (worst 62 -> 20), pinch 24.0 -> 6.7 (worst 58 -> 15), frames over 16 ms in the steady and pan phases
  60 / 90 -> 0 or 1. Another agent's battle benches ran on the machine during some runs.
- **Same picture**: `tests/zoom_probe.gd --nofog` shots (min, max, the corner at 0.6, Veracruz / Massalia at 1.0;
  `--fixed-fps 60` so the waves match) of base and after, all four pack / style pairs in the Terrain and Political
  views and the West table with fog: pixels differing by more than 2 of 255 in any channel 0 to 0.0008 % (at most
  14 px of 1.85 M, single anti-aliasing pixels); the `--ink=0` replay 0 px. A web export in headless Chromium
  (SwiftShader WebGL2, `?campaign=rome`) logs `INK_PROBE drawn=160 state=1` and matches `?ink=0` but for the waves.
- **Left**: the overlay is now most of the frame (about 3 ms: the settlements and names, the fleets, redrawn 14 times
  a second for the bobbing ships, and the armies, about 1200 draw calls of circles, AA arcs and text); the ink meshes
  carry about twice the old triangles (degenerate joins, lines as 4 triangles a quad), about 1.2 M a frame on the
  West, so on a weak GPU a level of detail (Douglas-Peucker per zoom band) may pay; the Tab S7 keeps the old cost
  (the replay); the table frame's full-screen screen-texture read and the water / fog shaders measured within noise
  here and were not changed; not yet seen on a phone.

### Overworld overlay cost (as built, 2026-10-29)

View only (nothing under `sim/` or `campaign/`, no hash moves). After the ink meshes the overlay was about half of
the West table's frame: about 1000 to 1200 draw calls of circles, antialiased arcs, polygons and text, its fleets part
redrawn 14 times a second and the miniatures' ships every frame (High), for the bobbing.

- **Profile** (`tests/look_prof.gd --parts`: the look_bench campaign, West, table style, 2000 x 923, this desktop;
  each part's cost is the median frame with everything minus the median frame without it, its draw calls in
  brackets; ms; noise about +-0.1 after, +-0.3 before; base f63c064):

  | part | before 1.2 | 0.6 | 0.226 | after 1.2 | 0.6 | 0.226 |
  |---|---|---|---|---|---|---|
  | whole frame (median ms, draw calls) | 7.21 (1912) | 6.67 (1624) | 4.98 (1609) | 2.61 (991) | 1.64 (462) | 1.59 (445) |
  | ... its GPU time | 4.88 | 4.17 | 3.80 | 1.43 | 0.85 | 0.79 |
  | the overlay | 3.74 (939) | 4.04 (1180) | 3.53 (1196) | 0.04 (25) | 0.11 (29) | 0.10 (32) |
  | ... settlement markers, far-town symbols, key-city stars | 1.02 (372) | 1.64 (613) | 1.15 (553) | 0.03 (2) | 0.05 (5) | 0.10 (4) |
  | ... names | 0.22 (98) | 0.24 (98) | 0.11 (10) | under 0.1 (5) | 0.05 (9) | under 0.1 (4) |
  | ... army standards and roundels | 0.88 (415) | 0.95 (415) | 0.85 (415) | 0.07 (9) | 0.05 (11) | 0.12 (14) |
  | ... fleet markers | 0.19 (53) | 0.08 (53) | 0.45 (217) | 0 (4) | 0.05 (6) | 0.04 (1) |
  | ... lanes at war and raided, blockades, wrecks, storms, the flota's course | 1.15 (2) | 1.08 (2) | 1.20 (2) | 0.08 (6) | 0 (7) | 0.07 (0) |
  | ... planned paths, last-seen markers (none at turn 1), fog | within noise | | | within noise | | |
  | the ships' wakes (`minis_layer.gd`) | 0.16 (8) | 0.12 (12) | 0 (0) | 0 (1) | 0.02 (3) | 0.08 (0) |
  | an army selected (frame with minus without) | +1.71 (+329) | +1.37 (+284) | +1.56 (+284) | +1.26 (+236) | +1.15 (+187) | +0.86 (+193) |
  | ... the overlay with the army selected | 4.31 (1102) | 4.41 (1278) | 4.24 (1294) | 0.36 (95) | 0.31 (30) | 0.16 (39) |
  | ... the map's reach, pulse and selected-region nodes | 1.00 (79) | 0.50 (14) | 0.51 (14) | 0.81 (79) | 0.70 (14) | 0.42 (15) |
  | ... the UI (the side panel) | 2.34 (846) | 0.41 (263) | 0.68 (263) | 1.70 (846) | 0.66 (263) | 0.51 (264) |

  At 1.2 (the first zoom of the run) about 530 of the frame's draw calls are a start-of-campaign UI panel, before
  and after. As in the frame-time pass the frame was the CPU recording draw calls: every circle and polygon is its own
  draw call in GL Compatibility and an antialiased arc or polyline three; the lanes at war cost no draw calls but
  about 1 ms of antialiased line primitives recorded one by one each frame.
- **The batch** (`game/campaign/ov_batch.gd`, new; the gain: the overlay 3.5 to 4.0 ms -> about 0.1, 940 to 1200
  draw calls -> 25 to 35). Each overlay part is recorded into an OvBatch instead of its canvas item: the same calls by
  the same names (`draw_circle`, `draw_arc`, `draw_polyline`, `draw_line`, `draw_multiline`, `draw_dashed_line`,
  `draw_rect`, `draw_colored_polygon`, `draw_string(_outline)`; the overlay's painters and `FactionEmblem.draw` take
  either a CanvasItem, as the map key passes, or a batch), tessellated on the CPU exactly as Godot 4.7 does
  (`renderer_canvas_cull.cpp` / `canvas_item.cpp`: a circle a 64-triangle fan, an antialiased polyline its middle
  strip and two feather strips with the compensated width and the bisector clamped to 3, a line its quad and eight
  feather quads, a rect its quad and feathers, a polygon by `Geometry2D.triangulate_polygon`), the same colours, in
  drawing order. `flush` emits ONE `canvas_item_add_triangle_array` per run of shapes and the text of a run together
  (TextLine glyph rects, which the renderer batches by glyph texture). An op is moved into an earlier run only when
  nothing drawn in between overlaps it (a grid of 48 px cells keeping the last run drawn over each cell; an op over
  more than 40 cells is checked by its rectangle and placed after everything), so a name still covers the marker under
  it and a later marker still covers an earlier name. No vertex texture reads: it draws on every device, the Tab S7
  included. The overlay's tap areas are computed as before (`army_positions`, `settlement_at`, `fleet_at`, ...).
- **Glyphs** (the gain: the redraw of the armies part 4.4 -> 1.5 ms, the settlements 4.0 -> 2.8, same session).
  The tessellation is on the CPU, so a redraw cost more than the calls it replaces until repeated shapes were kept:
  `OvBatch.glyph(key, at, f)` draws f once round (0, 0) and stamps it (its triangles moved by a native
  `Transform2D * PackedVector2Array`, its text placed); arcs are kept by radius, angles, points, colour and width. Kept:
  the standard's pole and pennant with the crest, the strength roundel, a settlement marker (disc, rim, walls, harbour
  mark), the far-town symbol, the key-city star, the battle mark, the fleet roundel, the last-seen marker (keys: what
  each depends on but its place). The caches empty past 400 000 vertices; their keys hold the marker scale, so between
  zoom 0.35 and 0.7 (where it follows the zoom) a pinch draws them anew: a part redrawn while zooming there costs
  about 1.5 times the old redraw (settlements 4.0 -> 6.3 ms, armies 2.5 -> 3.4, one part a frame), and the frame is
  still faster (below).
- **Static and moving parts apart** (eight nodes, was six; the drawing order is the old one): the fleets part was the
  selected fleet's reach, the landing beaches and boarding cells, the blockades, the lanes at war and raided, wrecks,
  storms, the flota's course, the voyages and the ships, all redrawn 14 times a second for the bobbing. Now `P_REACH`
  (the selection's: a fleet tap redraws it), `P_SEA` (blockades, the raidable lanes, the lanes at war and raided,
  wrecks: redrawn only with the state, the zoom, or when the raidable lanes change) and `P_FLEETS` (storms, the flota's
  course, voyages, ships). The settlements and the sea stay as drawn when a selection changes; the armies, paths, reach
  and fleets are redrawn as before (`redraw_parts`). The fleet positions and the raider tags are kept per state redraw
  and view.
- **The bobbing at 10 Hz** (the gain: the fleets part's redraw 14 x 1.9 ms -> 10 x 1.5 ms a second; the ships every
  frame, 0.65 to 0.86 ms, -> 10 a second: about 0.7 ms a frame of script time on High). `MapOverlay` steps a 0.1 s
  clock by the frames' time (`BOB_DT`, the throttle Quality Low's ships had) and redraws the fleets on a step when the
  screen asked (`redraw_fleets`); it emits `ships_redraw` then, and on a state redraw and a fleet selection or
  voyage change, and `minis_layer.gd` redraws the ships on it, so the roundels and the ships move in the same frames. A
  pan or zoom still redraws the ships in that frame (no lag under the finger). Quality Low: as before (no bobbing,
  redrawn at the steps).
- **The lanes' dashes on the ink shader** (the gain: the sea part's redraw about 11 ms with the dashes tessellated in
  script -> 2.2 ms, the old fleets part with the lanes 3.3). `InkLines.multiline_tris` (ink_lines.gd) records a
  multiline and returns its codes as a triangle list; with `ink` set (the sea part, when `InkLines.state` is 1) the batch
  puts them into its triangle array beside its own shapes and `flush` sets the node's material to the ink batch's
  (the shapes pass through the shader unchanged). Where the ink probe failed (the Tab S7) the dashes are tessellated
  on the CPU: the same picture.
- **The ships' wakes** (`minis_layer.gd _draw_under`: the shadow ellipses, foam lines and rings) are one OvBatch too
  (8 to 12 draw calls -> 1).
- **Not done**: a level of detail for the ink meshes at the minimum zoom: the edges, coast and beach meshes (about
  1.2 M triangles) measured within noise on this desktop's CPU and GPU (+-0.05 ms GPU each), so nothing to gain here;
  names through a Label or a text atlas: the batch already draws them in one or two runs of glyph rects.
- **Measured** (`tests/look_bench.gd`, steady frame mean, ms, two rounds each, base and after run in turn):

  | | West table 1.2 | 0.6 | 0.226 | West relief 1.2 | 0.6 | 0.226 | Rome table 1.2 | 0.6 | 0.379 | Rome relief 1.2 | 0.6 | 0.379 |
  |---|---|---|---|---|---|---|---|---|---|---|---|---|
  | base | 6.81, 7.17 | 7.69, 7.90 | 6.26, 6.47 | 8.04, 8.02 | 7.50, 7.61 | 6.83, 6.42 | 4.45, 4.24 | 5.65, 5.44 | 5.18, 4.94 | 4.45, 4.33 | 4.55, 4.33 | 4.29, 4.14 |
  | after | 2.76, 2.90 | 2.76, 2.87 | 2.66, 2.73 | 3.18, 3.13 | 3.23, 3.18 | 3.21, 3.13 | 2.63, 2.53 | 2.82, 2.63 | 2.63, 2.61 | 2.82, 2.85 | 2.84, 2.76 | 2.89, 2.77 |

  `tests/zoom_sweep.gd` West table (2000 x 923), median ms (frames over 16 ms): steady at 1.2 4.8 -> 2.4, wheel zoom in
  6.3 -> 3.3 (3 -> 1), pinch in 7.7 -> 4.3, pinch out 7.7 -> 4.1, pan 5.3 -> 2.7, the x1.25 stress 13.7 -> 8.7 (11 ->
  0). Other agents' tests ran on the machine meanwhile.
- **Same picture**: `tests/zoom_probe.gd --nofog --fixed-fps 60` (min, max, the corner at 0.6, Veracruz / Massalia at
  1.0), both packs, table and relief, Terrain and Political views, before and after: pixels differing by more than 2
  of 255 in any channel 0 to 0.027 % (at most 490 px of 1.85 M), all of them on the bobbing ships and their roundels,
  drawn at another instant of the bob (10 Hz steps); with the waves held still (the same probe with `SeaWaves.t` fixed)
  0 to 1 px in all 32 shots, and 0 px with the fog on (West table); an army selected (zones, boarding cells, halo)
  0 px, a fleet selected 30 px (its pulsing halo's phase). `tests/campaign_input_test.gd` (taps on markers by
  position) passes.
- **Profiling**: `tests/look_prof.gd --parts` (the parts above; `MapOverlay.prof_off` leaves a part out), `--fog`, a
  warm-up per zoom, the GPU time and the selection rows (`sel`, `sel+X`).
- **Left**: an army selected costs about 1 ms, most of it the side panel's UI (about 260 draw calls; at 1.2 the
  846 include the start panel) and the map's reach node, outside the overlay; the overlay's settlements part still costs 2.8 to 3.5 ms to redraw (names, label
  placement, fog lookups), on a state change or zoom step only; not yet measured on a phone or the web build.

### The cities pass: ring walls, the painted kit, contact shadows, bastioned traces (as built, 2026-10-30)

The owner, after the battle's walls landed as a mitred mesh: "Now the cities in the overworld may need a similar pass." View
only: `sim/` and `campaign/` untouched, no state, no hash (the plan stays deterministic from the region index; `git diff
--stat sim/ campaign/` is empty). Four parts, each shot before / after (scratch `cities_before/`, `cities_after/`).

- **1. One mitred ring a town** (`game/campaign/town_ring.gd`, new; `town_plan.gd _walls` / `_sea_wall`; `town_layer.gd`). The 6 m wall pieces
  (a lattice path in eight directions) are gone; towers, posts, bastion points and gates stay sprites. `_walls` now walks the
  footprint's loop (`rad_at * sc * 0.93`, the radius smoothed over its two neighbours, one vertex every 6 m from the gate round),
  flags the edges left open (the harbour side, edges whose middle is in the sea: the old rules) and cuts the loop with
  `TownRing.clip_runs` at a circle round every tower (0.95 of its body: 2.6 m stone, 0.95 m post, 3.8 m bastion point), at the
  gate (4.2 m) and at the open edges; the runs, travelling clockwise on the screen (the outside on the left of (d.y, -d.x)),
  are `plan["wrings"]` = `[{"kind": stone | bast | star | pal, "runs": [...]}]`. `TownRing.cmds(ring, detail)` turns a ring
  into one triangle soup per 6 m stretch with the y it sorts by (the foot of its centre line). Cross-section from the kit's
  pieces, heights as the sprites show them (zex 1.7): **stone** body to 7.5 m, a darker cap band to 8.7 with a lit lip, the walk
  on top (a lit lip along its inner edge, a shaded crenel bed on the outer 1.5 m) and merlons 1.15 m wide every 2.4 m to 10.1;
  **bast** (West level 3, Rome level 3, Campeche, Cartagena's sea wall) body 6.1, a cornice to 7.1, no merlons; **pal** a row of
  0.95 m stakes (a lit and a shaded half each, a pointed tip, a hash of the ring and the stake for the height and tone, the
  nearest drawn last, rails on the inner side when the camera sees it). Every vertex is **mitred** (a mitre longer than 3
  half thicknesses is bevelled), so adjacent faces share their edge and the ring has no gap or overlap. Each stretch draws
  the face the camera sees (the outer one in the south of the ring, the inner one in its north), the top (always), the merlons
  (their visible face and top), the cut section at a run's ends when it faces the camera (the gate, the harbour opening, a
  tower), a darker foot with an ink line on the ground, thin courses on dressed stone (every 1.5 m). Faces are lit by the kit's own
  light (`KEY_TO` and `FILL_TO` of `build.py`: a south or south-east face catches the fill, a south-west one almost nothing),
  the colours are the kit's lit material, so ring and sprites agree under the same map look (posterised bands, LUT, grain:
  the soups are textured with the atlas' white block, the colour in the vertices, drawn with `RenderingServer.canvas_item_add_triangle_array`
  through the same material). **Sort:** the town layer merges the ring's stretches with the pieces and trees by y (`_ring_cmds`,
  `_build_cmds`), so a house in front covers the wall and the wall covers a house behind it; stretches that follow each other
  with no piece overlapping them between join one draw call (`_push_soup`). The big atlas (zoom 1.67 up, not Low) draws the detail; the
  small atlas and Graphics Low draw the ring flat (no courses, merlons one band, a stake one block). Cartagena's sea wall
  is a ring along the shore, outside to the sea, stopping at each baluarte (still a sprite) and at the quay.
  **Cast shadow and foot** are painted into the town ground (`town_paint.gd`): the stretches' shadow hulls merged per run
  (one outline, so translucent paint does not double up at the joints), then three growing bands round the foot.
- **2. The painted kit** (`tools/structures/build.py`, `pack.py`; README "Painted kit"). `build.py` renders `_nrm` and `_id`
  beside shade / mask (the same code as `tools/sprites/build.py`; the part id is the part's index in build order, G a gloss
  class, B depth over 120..180 m; hard, one sample); `pack.py` applies `paint_frame` inside each sprite's silhouette:
  black-lining where the part id steps (the farther part x 0.55 big / 0.68 small: the small atlas is 2 px a metre), warm x 1.35
  edge highlights on the lit edges (the key from the north-west: the top row, left and top rims facing it, lit creases), a
  varnish lobe on **metal and water / glass only** (roofs and walls matte), contrast and saturation x 1.10. Rects, anchors and
  `game/minis_atlas.gd` do not change (the git diff of the table is empty); `--no-painted` packs the committed atlases pixel
  for pixel (4 noise pixels of 2 M differ: Blender's own run-to-run noise; the PNG bytes differ only in the date chunk).
  **Sizes** (shade PNG): big 2048 x 1216 1,708,815 -> 1,793,375 bytes (+4.9 %), small 2048 x 384 597,251 -> 614,976 (+3.0 %);
  masks and tables unchanged; the video memory is the same. The 494 structures were re-rendered (about 4 min).
- **3. Contact shadows with depth** (`town_paint.gd _halo`). Every piece on the ground (not ships, piers, slipways,
  camp pieces) gets four stacked octagons round its footprint rectangle (grown 0, 0.33, 0.66, 1.0 m, alpha summing to about 0.6
  at the foot, fading to nothing a metre out; three on Low), painted under the cast shadows. This replaces the old single
  1.15 x "ao" rectangle. The bake was 350 ms for 49 plans before; the halos add about 15 k polygons to the one bake
  (see the cost row).
- **4. Bastioned traces** (`town_plan.gd _star`). The West's harbour fort (`harbour_fort`: every West port's first fort, both
  of Portobelo's) and the lvl-2 citadel (`fort`) are drawn as a **four-bastion star**: the battle's `fuerza` trace
  (`sim/fort_traces.gd`, read only) scaled (1.0 citadel, 0.74 harbour fort), turned so its gate edge faces the plaza, offset in
  by half the rampart (1.9 m) and walked by the ring (kind `star`: coquina, a cornice, no merlons) with a 3.8 m opening at
  the gate, a parade ground painted inside (`ring["parade"]`) and the owner's flag (`camp_flag`) in it. The bastion points are
  the ring's faces (no bastion point sprites). The named landmarks (El Morro, the Fuerza, San Marcos, Ulua...) stay sprites;
  Rome keeps its square citadel (`tower_rome`). The replaced fort piece stays in the plan's items (collision, the test of
  agreement with the battle) and is listed in `plan["hidden"]`: the layer and the shadow painter skip it.
- **What differs from the brief and why.** (a) The ring's thickness is plan metres (1.2 px a metre both ways) like the rest of the
  plan, not foreshortened by the camera: a wall seen from the south shows its top 3.2 m x 1.2 px deep, about 1.3 times what the
  sprite's top showed. (b) The merlons are 1.5 m deep (the old pieces' were the whole 3.4 m of the top): at 0.9 m the teeth did
  not read at the chart's scale. (c) Only the stretches are polygons; the cannon on the bastion points of the old star were sprites
  of the point piece and stay there; a star fort has no cannons yet (a sprite stands on the ground, a rampart's top is 6 m up:
  needs a lifted draw). (d) The Low path draws the same soups (flat) rather than a separate polygon list.
- **Cost.** `tests/look_bench.gd` (2000 x 923, vsync off, two rounds each, base = `git archive HEAD` in a scratch copy; the machine
  was loaded by other agents so a frame is 25 ms (West) / 16 ms (Rome), not the 3 to 7 ms of earlier rows: the deltas are what counts), frame mean ms,
  base -> after: West table 1.2: 26.46, 26.80 -> 26.87, 27.53; 0.6: 25.64, 26.18 -> 26.06, 26.83; 0.226: 23.96, 24.93 -> 24.30, 24.93;
  Rome table 1.2: 15.61, 16.66 -> 16.11, 16.86; 0.6: 18.31, 18.93 -> 19.40, 19.59; 0.379: 14.51, 15.07 -> 14.95, 14.84. About +0.4 ms
  (within the run-to-run spread of 0.5 to 1 ms), the towns layer's share is **not** shown to be inside the +0.3 ms line: the ring's
  cost is draw calls, not triangles (a polygon command is its own draw call and breaks the sprites' batch): per frame draw calls
  (`RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME`) West table 1.2 5299 -> 5347, 0.6 5323 -> 5388, Rome 1.2 4004 -> 4092, 0.6 4910 -> 5135
  (before joining stretches 5403 / 5460 / 4121 / 5227); primitives +1 to +4 k of 400 to 790 k. The joining across non-overlapping
  pieces is conservative (the sprites' rectangles are tall); joining all of a ring's south half into one soup drawn last would save most of the
  rest at the price of the order of the houses just outside the wall (not done).
  `tests/zoom_sweep.gd --pack=west --quick` medians (ms, base -> after, same loaded machine): steady 0.5 19.3 -> 19.8, 1.2 20.8 -> 20.3, 2.4 23.3 -> 22.6;
  wheel in 24.1 -> 23.0, out 22.5 -> 22.0; pinch in 23.2 -> 22.1, out 22.6 -> 22.6; the refocus frames (a jump that redraws the towns) 38.9 -> 48.4.
  The ship lag check (`--lag`): max and mean 0.00 px, 0 late wakes, both builds. `tests/campaign_input_test.gd` RESULT: PASS; `tests/town_plan_test.gd`
  PASS (landmark sets, turn order and civic pieces agree with the battle's plan: 0 / 0 / 0); `tools/check_scripts.sh` clean for every file (the one line it
  printed was the scratch `tests/cities_dc.gd` I deleted mid-run).
- **Shot recipe.** `tests/cities_shots.gd` (new): `DISPLAY=:0 godot --path . --resolution 1600x900 -s tests/cities_shots.gd -- --pack=west|rome
  --focus=havana,portobelo --zooms=0.5,1.2,2.4 [--walls=3] [--level=2] [--yard=2] [--quality=low] --shots=DIR` opens a new campaign of the
  pack on the campaign screen (everything in sight), sets walls / level / shipyard on the listed towns before the first frame and saves
  `<pack>_<key>_z<zoom>.png` 0.9 s after each jump. A before set: `git archive HEAD | tar -x -C DIR`, copy the script in, `godot --headless
  --import` there, run the same command. Close-ups used: West `la_guaira` (stone ring, star harbour fort, citadel) walls 2, `portobelo` walls 1 (two stars),
  `havana` walls 3; Rome `latium` walls 1 / 2 / 3, `sicilia_or`; Low: `puerto_principe` walls 2, `latium` walls 3.
- **Open.** The owner's eye on the ring's colours against the sprites (the stone is lit by the kit's light, the kit sprites' own stone, sampled from the painted atlas (the stone wall and tower faces and tops; coquina for the bastioned kind, darker for the star forts; the palisade from its post), under the fill, the
  bast walls read cream on sand); the star forts are small and pale on sand at zoom 1.2 (a darker coquina or an ink edge on the
  faces would help); cannons on the star's bastions; the draw-call cost (join the south half into one soup); a house on the wall line
  (the plan puts houses within the footprint, the ring is at 0.93 of it: a few stand in the wall as before); the palisade has no earth bank.

### The double tap on an army to merge (as built, 2026-11-02, view only)

With one of our armies selected, a tap on another of ours previews the merge
(`CampaignScreen._merge_tap_at`: path, glyph, a toast "Merge into army ...
Tap it again, or Merge" with Merge / Select it). A second tap on the same
army (a double tap, a double click; no timer: the preview itself is the
first tap) issues the merge through the same `set_join` as the Merge button
(next to it a merge order, further a march that merges on arrival, a refused
merge keeps its `merge_check` text) and now also closes that toast, which used
to stay open over the merged army. A single tap keeps the preview; no
selection change happens on the double tap (Select it is only its button).
`campaign_input_test` `_m_merged` checks no toast is left.

### Lane traders, the ambient ships retired (as built, 2026-11-02, view only)

The owner, from his phone: "I think the 'fake' drawn ships can be removed from the overworld. They just add clutter.
Small ships going along the supply lines when trade is active would be nice though."

**Removed.** The only ships on the chart with no state behind them were the moored ships each port's town plan laid
along its quay (`TownPlan._moored`, up to two a port: brigantine / frigate in the West, lembos / trireme in Rome;
there was no ambient layer sailing the open sea and no Options row for them, so no setting changed). `TownPlan.MOORED_SHIPS`
(const, false) now gates the one call, so `_moored` and its `ship_*` handling in the town layer stay as dead code that
is trivial to delete or to bring back. The real ships stay: fleet tokens, a fleet docked in a port (minis_layer's
`_moored`, Docking) and the flota. The sprites and the `ship_*` atlas entries are still used by those, so no asset went.

**Built.** `game/campaign/lane_traders.gd` (one `Node2D` child of the overlay, between the sea part and the fleets, so
over the lane stroke and under the fleet tokens and banners). On each state redraw (`MapOverlay._epoch`) it reads
the lanes as the rules define them (`CLanes.lane_state`, `CLanes.raiders`): a lane whose two ports both pay gets two
small merchants, one each way along its curve (`MapView.lane_poly`), a lane paying one end only gets one sailing
towards the paid end, a raided lane (a cut) gets one, a blockaded or besieged end, a lane between ports at war
(nothing paid) and the exit lanes (the flota's: its token stays) get none. The sails move by delta time at a constant
10 map px a second from a per-lane phase (`id * 37 + 11 mod 100`, the second sail 0.37 of the lane on), loop with a fade
over the first and last 6 % at the ports, and bob a fraction of a pixel. A sail is a dark hull, a pale main sail and
jib (ten vertices, four triangles, about 7 px wide and 7 px high at the reading zoom, scaled by `mk()`), drawn
from the overlay's current transform in every frame (so panning and zooming never lag or pop: the 80a4376 rule)
as ONE `canvas_item_add_triangle_array` for all of them, sails off screen skipped. Fully drawn from zoom 0.42, fading
out to none at 0.28, nothing at all below. Nothing in `campaign/` or `sim/` changed; the node only reads the state.
Delete it with the file and four lines in `MapOverlay._ready`.

Shots (393 x 851, dpr 3 pattern, `tests/ships_shot.gd`: all factions at trade, one raided and one blockaded lane made in
the state): the session scratchpad `ships/`. Known: the sails are a shade larger than 2-3 x the 1.5 px lane stroke
(legibility on a phone); the trade direction is a reading, not a state (the rules keep no goods); the owner's eye on
sail size, speed and whether one sail per direction is right.

**Lanes trade by agreement (2026-11-09).** The owner: "Trade lines should only show ships moving along them when trade is
active between the owners of the regions." The rule moved, not the view: in a format 10 campaign `CLanes.lane_state`
pays nothing on a lane between ports of two owners at mere peace (no trade agreement, no alliance; campaign_rules.md
"Lanes trade by agreement (as built, 2026-11-09)"), so the traders follow through `lane_state` with no view rule of
their own. The cases, now `LaneTraders.sails(ls)` (a static count read from `lane_state` alone, which the
campaign_test checks): two sails when both ends are paid and the lane is not raided (one owner at both ends, one team,
or two owners with a trade agreement or an alliance); one when one end only is paid (one owner and an unowned
independent's port) or when the lane is raided; none for a blockaded or
besieged end, a lane at war, a lane idle for want of an agreement (`CLanes.idle`), a lane worth nothing, or an exit.
Formats 6 and 8 trade at mere peace as before, so their lanes keep their sails. The idle lane keeps its pale dashes
(no new colour: the sails' absence is the sign); a tap on an idle lane with a port of the player's says "No trade
agreement with Spain: the Havana - Veracruz lane pays nothing. Offer trade on the Diplomacy page (an alliance trades
too)." (`MapOverlay.idle_info`, `CampaignScreen.idle_lane_text`), a port's "Sea lanes" note names the owners it lacks
an agreement with, and the Diplomacy row of a faction at peace says what an agreement opens ("A trade agreement opens 3
sea lanes: +12 a turn to us, +11 to them.", `CampaignPanels.lane_treaty_text` over `CLanes.treaty_value`).

### Multi-select on the map (as built, 2026-11-09, view only)

The overlay draws a set: `MapOverlay.extra_armies` / `extra_fleets` beside `selected_army` / `selected_fleet` give every
selected army the halo (`_glow_body`), the lifted standard and gold rim (`_army_marker`'s glow) and every selected fleet
its ring (`_fleet_marker`); a change of the set redraws the armies and the fleets (the `was_extra` check in
`_refresh_map6`). The reach: `MapView.set_reach(rt, uni)` draws `uni` (the cells any army of the set reaches this turn)
as a faint fill and outline under `rt` (the intersection: the cells all reach, the usual solid fill, edge and dashed
second ring); `CampaignScreen._set_reach` builds both from `CRules.reach6` per free army (up to 12), the focus army's
own reach first. A set of fleets shades the intersection of `CFleet.reach`. Gestures, bar and orders: ui.md "Multi-select
on the campaign map (as built, 2026-11-09)".

### The grid meets the painted map (as built, 2026-11-12)

Rules side: campaign_rules.md "The grid meets the painted map (as built, 2026-11-12)". The painted land is what the audit measures: the triangulated
`MapView.land_meshes` (mainland and decoration islands) rasterised at 2 map px (`tools/grid_audit.gd painted_mask`); a grid cell's class is the painted
class at its centre, the point where `MapOverlay.cell_point` draws an army or a fleet marker. Marker anchoring, measured (`tests/grid_anchor_probe.gd`,
a fleet on every coastal sea cell of the West, zoom 1): every marker is drawn at its cell's centre (0 of 963 off it), and 16 sea cells were painted land
before the regeneration, none now but the held ones. The two exceptions to "a marker is at its cell's centre" are by design and unchanged: fleets and
armies in a cell with another of the same kind stand side by side (a screen-pixel step, `FLEET_W + 4`), and in the miniatures style a fleet docked at a
port stands at the town plan's water spot (`Minis.fleet_spot`, from the baked coast field, `town_plan.gd _find_water`), which can lie over a shore the
painting draws; a marker's size also reaches over a coast cell's edge at low zoom. `tests/grid_shots.gd` (needs a window) draws the grid classes over the
map: sea blue, a lake cyan, unclaimed grey, regions tinted, a mismatching cell outlined (red: sea on painted land, yellow: land on painted water; thick when
at least half the other class). Shots before and after, the ten worst clusters, Maracaibo and Uraba: `~/.cache/sc_grid/shots/`.

## Ferry crossings (as built, 2026-11-13)

View only (nothing under `sim/`, `campaign/` or `game/net/`; no pin, rules hash or pack hash moved). The owner, on Rome's two land corridors drawn over
painted water (Venetia - Illyria, Numidia - Mauretania): "Model a bridge or a water ferry"; the decision was ferries. The corridor cells stay ordinary land
in the rules (the audit's `HELD` exceptions, `tools/grid_audit.gd` unchanged); only the picture changed.

- **Data** `game/campaign/ferries.gd` (a table per pack: Rome two crossings, West none): the corridor's water cells in order (Adriatic: 87,8 to 100,16, 20
  cells; Algerian coast: 40,54 to 20,55, 22 cells), the two landing cells on painted land (86,7 and 101,16; 41,54 and 19,55) and the lane polyline (landing
  centre to landing centre, Chaikin then a moving average over about two cells so the staircase of cells reads as a line, 4 px apart). Isolated painted-water
  specks further along the corridors (Illyria 103,17 105,19 106,19; Mauretania 18,55) are not part of a crossing. Pure lookups: `crossing_at(cell)`,
  `route_note(cells)`, `idle(i, t)`, `ferries(state, replay_pos, seen)`.
- **Lane** `MapView.draw_ferry_lane` (in `_draw_coast_body`, after the river crossings): a short-dashed (4.5 / 3.5 map px) warm cream line, the sea lanes' dashes
  are longer and pale blue; on the chart (relief) style a small barge glyph at mid-lane.
- **Stages and ferries** `game/campaign/ferry_layer.gd`, a child of `world` between the towns and the fog: a `p_ferry_stage` at each landing (anchor 0.34 cell
  from the landing centre toward the water, yaw from the lane's first leg, roof and hut in the colour of the region's owner at that end); a `ship_ferry` plying
  the lane at 7 map px a second with 4 s at each stage (a pure function of a view clock, each crossing at its own phase), heading sprite from its direction, in the
  colour of the owner of the region it left, a shadow, a wake under way and the swell's bob (not on Low). An army standing on a crossing's water cell (in a replay:
  passing over one) is aboard: a ferry at its cell in its faction's colour under the banner, and that crossing's idle ferry is not drawn. Fog: `FogView.army_seen`.
  Map-table style draws the sprites (small atlas on Graphics Low and below zoom 1.67 as the towns); the chart style draws ink shapes of the same things
  (`Ferries.draw_barge` / `draw_stage`, also the Key's sample). Redrawn at 10 Hz while a crossing is on screen, every frame in a replay; hidden below zoom 0.3.
- **Text** the Key row "Ferry crossing" (Rome only); the army card's movement paragraph says the two corridors are ferry crossings that cost as the land and an
  army may stop aboard; a planned march that runs over one reads "Marches into X by ferry across the Adriatic".
- **Test** `tests/ferry_view_test.gd` (a window; `--shots=DIR`, `--audit` also checks the cells against the painted mask): the crossings resolve to ordinary
  region cells in `HELD`, landings are not; West has none; an army on a water cell is drawn aboard in its colour and the idle ferry of that lane hides while the other lane's stays; the
  sprites in the table style only. Shots `~/.cache/sc_ferryv/shots/`.
- **Can armies fight mid-crossing?** Yes, today: a corridor cell is a region cell, so contact there is a field battle on the region's terrain (no river
  crossing, no sea battle), and an army may end its turn aboard. A rule "no stopping aboard; a crossing is one move" would touch `CGrid.find_path` and the
  step costs (a crossing as one edge between the landings), `CRules.plan_path` / `_can_move6` (a destination on a water cell refused), zone of control (nothing
  aboard), the AI's reach (`CAI`, `csight`) and `CRules.fix_positions` (armies already aboard in old saves): it moves every campaign pin, the rules hash and probably needs `CState.VERSION` for saved armies on water cells.
- Open: the ferry is dark against deep water at map zoom; stage huts take the region owner's colour, grey for independent land; no phone check.

### The mini map (as built, 2026-11-19, view only)

The owner: "We also need a mini map". `game/campaign/mini_map.gd`, one Control made by `campaign_screen._build_ui` (`mini_map`, in `ui`).
- **Place**: the top right, just under the top bar (`TOP_H + 6`, 8 px from the edge). The bottom corners hold the map key, the hint and End turn (and the
  command bar), the top left the lesson card and the story strip, the right edge the side panel. When the side panel opens the chart moves left of it; it is
  tried at the right, then at the left, and hidden when neither spot is clear of the side panel, command bar, End turn row, key panel, selection capsule, toast,
  hint, lesson card and story strip (so a phone portrait with a wide lesson card or panel loses it for that moment), and while a dialog, the hand-over cover or a
  replay is up. Lessons do not hide the interface, so the same rule covers them; story mode and both packs use the same screen.
- **Size**: the chart's long edge is 22 % of the shorter side on a phone (shorter side under 600; 96 px at least), 28 % clamped to 180-220 on a tablet or desktop;
  a 4 px wood frame with a brass line, the fold tab (44 x 24) hangs below its right corner.
- **Shows**: sea and land in two inked tones, each territory tinted by `FogView.shown_owner` (never seen: plain parchment; independent: grey wash), the coast and
  the borders in ink; armies (squares) and fleets (sails) only where `FogView.army_seen` / `fleet_seen` say so (ours and our team's with a parchment edge),
  a pending battle (`battle_seen`) as a red cross, a hurricane's disc and its forecast band (`CStorm`), the selected army / fleet (and the set) ringed, and the
  main view's rectangle (the screen under the top bar, above the command bar, left of the side panel) as an outlined box.
- **Input**: a tap centres the main map on the point (no easing); a drag pans it continuously with the box under the finger; wheel and pinch do nothing; the
  control stops the mouse and touch events it takes, so nothing falls through, and a touch that began on the map never reaches it (Godot keeps it with the
  control it began on).
- **Fold**: the tab folds it to a small tab and back; stored in `user://settings.cfg` `[ui] mini_map` (1 shown, 0 folded; no value: shown, folded on a phone in
  portrait).
- **Cost**: the land texture is painted once into a SubViewport (`UPDATE_ONCE`) from the main map's own cached meshes (`MapView.land_meshes` with the main map's
  own size key: another key rebuilds, and frees, the main map's meshes) and again only when an owner as shown, the size class (128 / 256 / 512 px) or the pack
  changes (`rebuilds`); the owners are checked every fourth frame. Marks are rebuilt every sixth frame, the box every frame it moves; a redraw is a few dozen
  primitives. Hidden or folded it paints nothing.
- **Test**: `tests/mini_map_test.gd` (a window, `--shots=DIR`).

### Harbours for the Rome pack (as built, 2026-11-26, view only)

- **The fault**: `CTown.facts` gives port and shipyard level only to the West, so Rome's fleets, yards and blockades had no harbour on the map: a fleet
  "in port" floated beside the town. `CTown.facts`, and with it `CTown.plan` / `battle_plan` (the settlement battle map), stay as they were: ungating them
  would open the walls on the sea side and move the gate of every Rome port's battle map. The change is in the map's own planner only.
- **Rule**: `TownPlan._shown(st, r, f)` (used by `facts`, `sig` and `plan`) sets `port` for a non-West pack when the region is a port by the grid
  (`CFleet.harbour(r) >= 0`) and the town is Roman, and `yard` from the state when in sight (a remembered town out of sight shows its yard as 0, as
  `facts_known` does). The harbour is then built by the West's plan logic (mouth, shore row, water spot), so `minis_layer.fleet_spot` and `map_agree`'s
  docked-fleet table use the plan's water spot (the dock cell is still drawn when the spot is more than 3 cells away). 23 of Rome's 36 towns are ports.
- **Pieces**: one table, `TownPlan.HARBOUR_KIT` (pack -> role -> kit piece, "" = none): `quay`, `pier`, `warehouse`, `slip`, `shed`, `crane`, `light`,
  `boat`, `hull`. Rome today: quay row and two piers (the mole), warehouses, `slipway` + `shed` (ship sheds), `rowboat`, `hullframe` on slips from the
  second, `lighthouse` only on level 2 (the largest) towns, no crane, no fort. New ancient models go in by changing the names there.
- **Yard levels** (`TownPlan._ancient_yard`): level 1 one slip with a shed behind, level 2 two slips and two sheds, level 3 a row of three; places along
  the shore are tried far ends first and skipped when dry land or another piece is in the way, so a short or crowded shore can show fewer. Carthago keeps
  its `cothon` landmark and also gets the quay and slips.
- **West unchanged**: the West's plan hash (items, quay, water, harbour, walls) is identical for all 49 towns x levels 0-2 x yards 0-3; its yard code is the
  old code. Rome's inland towns are unchanged.
- **Test**: `tests/town_plan_test.gd`, `tests/town_tap_test.gd` pass; `tests/cities_shots.gd --pack=rome --focus=latium,zeugitana --yard=3` shows it.
- **Rome opens in the table style; the Rome Key; the Rome chart zones (2026-11-26, view only; nothing under `sim/` or `campaign/`, the rules hash is unmoved).**
  `MapView.table_on()` is `style_pref != "relief"`: `auto` is the table style for both packs (miniature towns, inked frame,
  wooden table); relief is a Settings choice (`--map-style=relief`). `map_key.gd` rows follow the pack: Rome's fleet row and
  docked-fleet row draw an oared galley (`_galley`: hull, ram, oars, one mast, sail furled and oars shipped in port; the roundel
  count, not a pennant), the flota row shows only with `FLOTA_PARTS`, the hurricane row only with a four-number `STORM_BOX`
  (Rome's is empty, so it had been showing), the wreck row only with galleon names; the ferry row (Rome only), port anchor,
  blockade, lane, beach and cliff rows are as before. `geo_rome.gd` `CHART` is two polygons (was two small patches): the
  Atlantic west of Iberia with the Bay of Biscay and its north edge (edge 55 to 100 px off the coast, running past the rim to
  lon -14), and the Libyan sea along the south edge (lat 32 to 33.9, lon 13 to 26.5); the enclosed Mediterranean stays blue.
  Re-baked with `tools/bake_chart.gd -- --pack=rome` (`--check` PASS, 0 differing pixels); only `rome_chart_z.png` and the
  sidecar changed (the coast distance field is the same). `tests/map_style_key_test.gd`.
## Ancient walls for the Rome pack (as built, 2026-11-26)

Rome's towns took the West's walls by wall level: a palisade, a stone wall and, at level 3, the angled-bastion trace, which is
seventeenth-century work on a map of 280 BC. View only: nothing under `campaign/` or `sim/` changed (the wall level is still
`CTown.facts`' `walls`; the campaign map's walls are drawn from it alone, and the battle map's walls are a separate plan).

- **Kind by pack**: `TownPlan.WALL_KIT` is the one table that names the wall pieces by pack and wall kind (`gate`, `tower`, and for
  Rome's stone kinds `gate_tower`, `every` (metres between towers), `arx_tower`, `arx_gate`, `keep`). The West rows are what its
  walls always drew (pixel-identical pictures, three West towns at walls 3). To point Rome at new models, change the names there.
- **Level 1** (Rome): the palisade with the timber gate, as before. **Level 2**: a stone curtain (the ring mesh's "stone") with
  `stone_tower` every 35 m of wall (and at a sharp corner after 19 m), one `stone_gate` on the landward road flanked by two towers.
  **Level 3**: a higher, thicker curtain (ring kind `stone_hi`: 4.4 m thick, body 10.2, walk 11.6), a tower every 22 m, a gate
  flanked by two towers on every road that leaves the town (up to four, 26 m apart at least, never on the harbour opening), and a
  citadel (`_arx`): a square walled enclosure (kind "stone") of 12.4 to 16 m a side with a `stone_tower` at each corner, a
  `stone_gate` on the side towards the plaza and the keep (`tower_rome`, only where the plan stood one) inside, on the plan's highest ground (`s["fort"]`; it
  slides up to 30% towards the centre to fit inside the curtain, and the houses it stands on are dropped). No bastions, no star trace,
  no glacis.
- **Trace**: the same loop, harbour opening and sea cut as the West's (`_walls`); `_ancient` only changes what stands on it. A tower or
  gate flank is not placed on an open edge or where the ground depth is under 1.5.
- **Left out**: ditch line on the palisade (never drawn on the map), a taller tower for level 3 (no model: the kit's `tower_rome`
  with its cone roof reads as a house-sized lantern at this scale; see the hand-back for the models wanted).
- **Tests**: `tests/town_plan_test.gd`, `tests/town_tap_test.gd`; `tests/look_prof.gd --walls=3` puts every town at that wall level.

## The towns pass, piece 1: the colonial town's houses and churches (as built, 2026-11-26, view only)

The owner asked the main session for "a pass at the models for the cities in the overworld". The kit's colonial houses were
5 x 4 m boxes with 3.8 m walls under 4.6 m pyramid roofs, the churches Gothic spires, every roof flat faction colour: a town
read as a pile of toy castles. Piece 1 rebuilds the commonest pieces as buildings of their place and time, inside the same
footprints (`CTown.PD`, which the plan lays the pieces out by: no row changed, nothing under `campaign/`):

- **Houses of one storey** (`house_s_*`, one form by wall colour, as the plan already picks the colour by a hash): `wh` a
  hipped tile roof over a plinth, framed door and shutters; `oc` a gable with a portal (a veranda on posts under its own
  strip of tiles); `bl` an L with a rear wing, a yard wall and an orange tree; `co` a flat roof (azotea) with a parapet, a
  rooftop room and an awning in the owner's colour.
- **Houses of two storeys** (`house_m_*`): `wh` a wooden balcony across the front under a strip of tiles; `oc` a balcony that
  turns the corner, the door in the owner's colour; `bl` an arcade (portales) under a terrace, shutters in the owner's
  colour; `co` a tower house with a look-out (mirador) over a flat roof.
- **The mansion**: an arcade below, a gallery above, a trim band, the owner's flag on the ridge.
- **The chapel**: a mission church under a bell gable (espadana) with two bells, a sacristy lean-to, buttresses.
- **The church**: nave, stepped facade with a cross, one bell tower with an open belfry under a tile cap, a low dome
  over the sanctuary.
- **The cathedral**: two towers, aisles under their own tiles, transepts, the crossing dome with a lantern, an apse.
- Proportions are true before the kit's height exaggeration: a storey is 2.7 to 2.9 m, a tile roof rises about 2 m. Houses
  take a little more exaggeration than the rest of the kit (`ZEXP` in `gen_spec.py`: 1.95 and 1.9 against 1.7) so a town
  still stands up from the map. Churches and the mansion are rendered at eight yaws (they were four): a tower on one
  corner and a flag are not the same from behind.
- **Roofs** are `roof_tile`: the tile keeps its own shade and carries a partial primary mask (`spec.json` "tints",
  `build.py` `TINT`; 0.8), so the minis shader lays the owner's colour over it as a glaze: the owner is still read from the
  roofs, the tile warms and softens it. Flags, awnings, some doors and shutters carry the full colour.
- Pipeline: the models are the block "The towns pass" in `tools/structures/gen_spec.py`; rendered at both atlas sizes and
  packed with `pack.py --append` (the big atlas 2048 x 1280 -> 1472, the small 384 -> 448; 192 sprites replaced or
  added). The battle's 3D houses are another kit and are unchanged.
- Open: the shadow length still comes from the old heights in `CTown.PD` (a little long); the English, French and Dutch
  builders' houses and churches, the Rome cultures' kits, the taverns and warehouses in this style; how the town sits in
  the land around it (the owner: "the city integration into the environment").

## Marks keep their place across the zoom (as built, 2026-11-26)

Owner (2026-11-26): "It would be nice if the army position stayed in the same place when you zoomed in and out [on] the overworld map." View only (`map_overlay.gd`, `minis_layer.gd`); nothing under `campaign/` or `sim/`, the rules hash does not move.

- **The rule.** Every mark has a **foot**, the point of the map it stands on, chosen from the state alone (the army's cell or town, its slot in a stack, the fleet's cell or the port's water spot) and never from the zoom. The mark keeps a readable screen size (`mk()`, the standard's floor `sm = max(mk, 0.8)`, a ship's `Minis.ship_px(zoom)`) and scales about its foot. A banner's foot is the bottom of its pole, `BANNER_FOOT` (-9, 8) from the banner's centre in marker units; `army_feet()` / `fleet_feet()` return the feet in map px and `army_positions()` (the banner centres) and `fleet_positions()` (the ships' feet) are those points on screen, so every caller (taps, the halo, paths, the figures) keeps its meaning. At zoom 1 the picture is what it was.
- **Why they moved** (measured with `tests/army_pin_test.gd` before the change; worst slide from the zoom 1.0 place, map px, zooms 0.37 to 2.5, a stack inside Havana / a docked fleet / three armies on one road cell / besiegers of a town): (1) offsets in screen px that scale with the marker, not the zoom: a stack's spacing and a banner's pole foot (`(-9, 8) * sm` from the centre), a fleet's slots beside each other: the whole slide of the open cases (three armies side by side 26 px at 2.5, a pair of fleets 15 at 1.8); (2) the besiegers' ring nudge (`_ring_nudge`) and its collision tests ran in screen px on screen-sized rects with a per-zoom land cache: a besieger's spot changed with the zoom (up to 158 px, the worst of all); (3) the level of detail of the town under it: the garrison's centre and the fleets' water spot came from the plan only while `Minis.on_sites` (zoom 0.55 up), so below it a stack stood on the site point and docked fleets on the dock cell (stack 36 px, docked fleet 45 px off at 0.37); (4) the story figures' feet (screen offsets from the banner, 38 to 53 px); (5) counter-scaling about the wrong pivot: the roundel and bar mixed `m` and `sm` (bar and badges on the `m` rect while the pole used `sm`), and a ship's count roundel hung on `label_lift` (sqrt of the zoom, and 0 below 0.55) while the ship scales with `ship_px`. Not causes: rounding (the batch glyphs stamp at float positions), the atlas set switch (see Left).
- **What now.** (a) Slots are fixed map offsets: armies side by side `SLOT_X` 42 map px, a town's stack `SLOT_Y` 36 below each other, fleets `FLEET_SLOT` 48 (docked 0.8 of it). (b) The town's anchor comes from the plan at every zoom (`Minis.plans_on`, `plan_centre`, `fleet_spot_map`; the plan is kept at every zoom, `on` only hides the drawing). (c) The ring nudge works in map px with a banner taking its size at `REF_ZOOM` 0.8 (no two banners overlap from zoom 0.8 up, a little between 0.4 and 0.8), the tents likewise, the land test at the zoom 1 size, kept for good. (d) A banner's roundel, bar, stance badge, tower and canoe are all in `sm` units from the foot; a ship's roundel is `ROUNDEL_UP` / `ROUNDEL_SIDE` ship px from the ship's foot, without the old `label_lift` term. (e) The figures stand `FIG_FEET` (-23.4, 5) map px from their army's foot, a further one `FIG_SLOT` each; the figure's size scales about its feet. (f) The route preview's start is the banner's foot; a tap picks the nearer of the banner's centre and its foot (so a tap on the foot is that army at any spacing).
- **Spread.** A stack spreads in map px, so from zoom 1.2 up three armies of one town stand 43 px or more apart (they were 26 to 30): the room a banner needs at zoom 0.8. Besiegers of a fully ringed town (8) reach about 128 map px out (they reached 96).
- **Left, by design.** Names, the siege ring and tents, blockade and dock-mark glyphs, the harbour anchor and the town's own marks hang on the town or harbour cell with offsets in screen px (a label above the model, a ring round the site) and scale about it: they are marks of the town, not of an army. The merge / link lines run between banner centres (a few px off the foot between zoom 0.4 and 1.4). The selected standard lifts 3 px (a selection cue, not a placement). A ship's sprite anchor differs by about one sprite px between the small and the big atlas (switch at zoom 1.09: up to 1.6 map px at 1.1); `game/minis_atlas.gd` is not ours. The sail glyph (no painted ship, zoom under 0.35 or the relief style) stands on its centre, not the waterline point.
- **Tests.** `tests/army_pin_test.gd` (windowed; `-- --pack=west|rome [--table]`, `--story` / `--story-open` for the hero figures): ten cases of armies and fleets, foot in map px at 0.37 (the pack's minimum), 0.6, 1.0, 1.2, 1.8, 2.5 and 50 in-between zooms (at most 1.5 map px from the zoom 1.0 place from 0.6 up, 3 below), roundel and bar offsets in the mark's own units, and a tap on the foot picks that mark. `tests/banner_test.gd` bounds the besiegers' reach in map px now.
## The towns pass, piece 2: the native villages, the buccaneers' camp, adobes, the tavern and the well (as built, 2026-11-26, view only)

The second set of the main session's models (`tools/structures/gen_spec.py`, the block "The towns pass, piece 2", which
replaces pieces by name with `repiece`; footprints stay inside `CTown.PD`, nothing under `campaign/`). The old pieces were a
flat owner-colour cone on a drum (the hut, 106 placements in the West's starting towns, the commonest piece of the pack), the
same cone scaled 1.6 for the chief, boxes for the rest.

- **Thatch** is the material `thatch_t`: straw with the owner's colour as a light glaze (spec.json "tints" 0.42, where the
  tiles take 0.8). At the tiles' strength a green or blue owner turned a conical hut into a small fir tree; at 0.42 the roof
  is straw with the owner's cast, and the owner is said again by a band in the full colour: the hut's eave ring and topknot,
  the ridge roll of the long houses, every door cloth.
- **The hut** (bohio): a round cane wall with posts and a doorway, a conical thatch in two tiers over wide eaves.
- **The chief's house** (`hut_big`, the caney): a rectangular cane house under a hipped thatch, a low porch on posts, a carved
  post with a skull by the door.
- **The palapa**: four posts, a hipped thatch, a hammock in the owner's colour and a bench.
- **The Maya house** (na): an apsidal house of limed wattle on a low stone platform, a steep thatch with rounded ends.
- **The long house** (the council's): a long cane hall under one thatch, two doors, a carved and painted post.
- **The stilt house** (shores): six posts, a plank floor, cane walls, a thatch, a ladder.
- **The shacks**: ship's planks on a tarred sill, a barrel by the door; `shack_a` under a palm-thatch gable, `shack_b` under a
  lean-to of boards with a sailcloth patch and a stove pipe.
- **The tent**: a sailcloth ridge tent, its mouth to the front, a pennant in the owner's colour, a chest and a cask.
- **The adobes** (`adobe_sa`, `adobe_wh`): a flat roof behind a parapet, the roof beams' ends along the front, a door in the
  owner's colour, a ladder, a blanket aired on the roof, an olla by the wall.
- **The tavern**: a stone ground floor, a jettied timber storey with lit windows, a tile roof, the sign over the door, casks,
  an outside stair and a chimney.
- **The well**: a stone ring and windlass under a small tile roof.

Height exaggeration (`ZEXP`) is 1.9 for the dwellings and 1.8 for the long house, tent and tavern, as the colonial houses
take 1.9 to 1.95. 93 sprites (13 pieces; the well has one yaw) were rendered at both sizes and packed with `pack.py --append`
(big atlas 2048 x 1600, small 2048 x 512). Checked on kit sheets in four owners' colours (Itza green, Miskito purple,
Brethren grey, New Spain gold) and in the game at Tayasal, Cabo Gracias a Dios and Port-de-Paix. Next pieces: 3 the
fortifications (walls, bastions, forts and towers still carry onion caps in the owner's colour), 4 Rome's dwellings and
temples and the harbour and wall pieces the Rome update asked for, 5 the harbour kit, 6 English, French and Dutch house forms.

## Towns in their land, the layout (as built, 2026-11-26, view only)

The owner: "We should work on the city integration into the environment in the overworld." Layout half (`game/campaign/town_plan.gd`);
the paint half (`town_paint.gd`, shaders) is another change. Nothing under `campaign/` or `sim/`: the rules hash does not move.
`tests/town_fit_test.gd` holds it (all towns, levels 0-2, walls 0-3, yard 0/1/3; `-- --report` prints tables).

- **F1 only the harbour stands on water.** `_fit` (after walls and siege camp): every piece whose footprint (CTown.PD half width and depth
  at its yaw, times K) has a corner on water slides inland along the shore normal (`_inland`, the depth gradient; 8 m, landmarks 34 m),
  else is dropped (houses and small pieces; never `KEEP`: landmarks, church, fountain). `_put` and `_star` fit landmarks as they are placed
  (a fort keeps 5 px more land: its rock base). Exceptions (`WET_OK`): the harbour kit (quay, pier, crane, slipway, shed, hullframe, boats,
  canoes, careened hulk, lighthouse on its mole), Carthago's cothon, San Juan de Ulua on its reef, Miskito stilt houses.
- **F2 walls follow the shore.** `_walls` pulls each ring vertex in along its ray until it keeps a margin of its kind (palisade 8 px,
  stone 9, bastioned 10: tower and gate corners stay dry with 2 m), edges with no room are left open and carry no tower, the gate moves up
  to 8 vertices to where it fits (none when nothing does). Cartagena's sea wall runs 4.4 m inside the shore, its baluartes 6.6 m. Star
  forts (`_star`) slide inland and then shrink (0.9 .. 0.6) until every vertex has 2 m + 1.5 px.
- **F7 small islands.** `_thin`: pieces' footprint area over the land within two radii on the town's side of the half way lines
  (`_land_area`, `_piece_area`; the waterline strip is not counted) is kept under 0.34: dwellings farthest first, then warehouses, taverns,
  mansion, sheds. The level 2 citadel is not built where it alone would take over 14 % of the land (Port Royal's spit).
  `town_plan_test.gd` gained `KNOWN_ROOM` (Port Royal may show fewer taverns and no citadel).
- **F4 belt of fields.** `site()` now calls `_country` once per site: `site["fields"]` is a brick grid of plots (22 x 13 m, or 18 x 11 / 16 x 10
  where tight) with 1.5 m lanes, long side along the nearest track (or contour/axis), kept on land, off roads/tracks/rivers, outside the
  footprint and on the town's side of the half way lines, taken round eight sectors, nearest ring first, at most 14. Same keys plus `crop`
  (West 0 cane, 1 maize, 2 tobacco, 3 pasture; Rome 0 wheat, 1 vines, 2 fallow, 3 pasture). The plan shows the first 6 + 3 x level (native 4 + 2 x level), skipping the siege camp's ground.
- **F3 farmsteads.** `site["farm_sites"]` (`pos`, `yaw`, `field`) along tracks (street lines when few roads), 1.2 to 2.2 radii, 4 to 8 m back,
  each with its own small field; the plan takes 1-2 / 2-3 / 3-5 by level, the culture's smallest dwelling, skipping camp, plan tracks, other
  pieces. They are in `plan["items"]`, listed in `plan["farms"]` (positions); `half_w/top/bottom` come from `_box_of` over the town alone,
  so the tap target does not grow (test: recomputed without farms). Their fields are appended to `plan["fields"]`. `clears()` (trees) also covers farm sites and tracks.
- **F5 roads.** `site["tracks"]` (the painter's `_tracks` uses it when present) run from each road reaching the town to a street at the smallest
  size; `plan["tracks"]` are the same, or in a walled town run round outside the wall to the nearest gate.
- **F6 trees.** Open towns get 3 / 5 / 8 garden trees (gaps and footprint edge, off streets and fields); walled towns none.
- Tests: `town_fit_test`, `town_plan_test`, `town_tap_test`, `map_style_key_test`, `coast_tap_probe` pass. Open: the painter should use `plan["tracks"]` and
  stop drawing a spoke from the centre to every used field; fewer farmsteads than asked where land is tight (mean 1.0 / 1.5 / 1.8 by level).

**Second pass (2026-11-26).** *Orchard sprites*: `TownPlan.ORCHARD_GAP` 9.5 px (about 1.6 crown widths), staggered rows, `ORCHARD_MAX` 12 a field (a 22 x 13 m orchard shows about 5). *Plots follow the road* (`_belt_one`, `_nearest_dir`, `_plot_ok`, `_overlaps`): a plot with a road or track within 60 m turns its long side along the nearest segment when the turned quad still passes the belt's own tests (dry land, slope, outside the footprint, off roads, rivers and tracks, clear of the plots taken), else keeps the grid's direction. *Walls-0 roads* (`_snap_tracks`): the cause was that a smaller town (level 0, native, haven) cuts its streets shorter than the site's full-size ones the tracks were made to end on, so a track ended in the air; an open town's `plan["tracks"]` now get a leg to the nearest street point of the plan (roads ending on a street or gate with walls 0: 582 of 765 -> 747 of 765, walls 3 unchanged at 747). *Port Royal keeps its fort*: `CITADEL_OK` lifts the 14 % land test for the level 2 citadel there and `_star` is skipped (no room for a star trace: the kit fort stands, Fort Charles stays at the mouth), `TAVERNS_KEEP` makes `_thin` leave two taverns; `KNOWN_ROOM` in `town_plan_test.gd` is narrowed to the tavern count.

## Towns in their land, the painted ground (as built, 2026-11-26, view only)

The owner: "We should work on the city integration into the environment in the overworld." The ground under the towns was one
texture for the whole map at 2 map px a texel (3 on Low) mixed into the land shader: at zoom 2.4 a texel was 5 screen px, so earth,
streets, fields and shadows were a blur with square steps, the fields dark brown blocks and the clearing a soft smudge. Nothing under
`campaign/` or `sim/` (the rules hash does not move); `town_plan.gd`, `town_ring.gd`, the atlas and `minis_layer.gd` untouched.
The seam with the layout agent is the plan and site dictionaries (existing keys kept; a field's `crop` is read with
`.get("crop", <the old index>)`).

- **Tiles in one atlas** (`game/campaign/town_paint.gd`). Each town is painted into a tile of one SubViewport atlas: the site's
  footprint with its clearing (1.45 radii) and every field site, plus a 10 px feather. At most 0.5 map px a texel on High (atlas 4096
  wide, up to 2048 high), 1.0 on Low (2048 x 1024); the atlas is as high as the shelf packing needs (West 49 towns: 4096 x 1240 High,
  2048 x 632 Low; Rome 36: 4096 x 928, 2048 x 472). If the towns do not fit, the largest tile takes a 7 % coarser scale, again and again,
  never the smallest (`tests/town_paint_test.gd` squeezes the atlas to test it). A tile is a Control with `clip_contents` that first
  erases itself (a `blend_disabled` shader) and then paints, so a pass is idempotent and a repaint is: queue the one tile, show it, update
  the viewport once (the other tiles are hidden for that pass and keep their texels). Repaint is by a hash of the town's plan, its ring
  trees and the pack; the layout is by the sites' rects. The first bake is spread over frames (`BUDGET_MS` 22 of tile painting a
  frame) and a tile is invisible until painted.
- **Drawn over the land, lit as the land** (`town_ground.gdshader`, `table_land.gdshaderinc`). `MapView` has a `MeshInstance2D`
  (behind the parent, right after the land): one mesh, one quad a town, uv a window of the atlas: one draw call, off-screen quads
  cost nothing. The land's whole colour pipeline moved into one function, `table_land_color(wp, tile, ...)` (ground texture, the
  landscape shadows, the tile laid on before the light, the relief bands from the real elevation, the high ground's tan, the coast
  sand, contours, grade, grain); the land shader and the tile shader both call it, so a tile cannot be lit differently from the land beside
  it (the old land shader's output is the same with an empty tile). A viewport texture has no mipmaps, so above 1.3 texels under a
  screen px the tile shader averages 3 x 3 taps spread over the footprint (rows and street edges do not shimmer on zoom out). The quad is
  opaque only where the tile has paint (alpha ramps 0 to 0.03), so the sea is never covered. A little paper tooth (the land's grain
  at 23 px) modulates the paint.
- **What stays of the whole-map texture.** The `towns` sampler is gone from the land shader. `shade` (the same size as before, 2 / 3 px a
  texel) carries only what the tiles cannot: the shadows of the landscape's own trees and rocks all over the map (`landtrees.gd`'s
  lists, painted once and again only when the landscape changes). A town's ring trees' shadows are in its tile.
- **G2, the base worked into the board.** Packed earth in the region's soil (`_soil`: pale dust on arid and dry ground, brown on
  temperate, red-brown in the jungle (green ground, forest 40 or more), the palette's rock on rocky), a core at 0.84 of the footprint, a
  wear zone to 1.0, scuffed patches (1.3 to 3.4 px, density falling outward) and worn-grass patches inside the edge, 55 tufts, all on a
  simplex-noise radius (features 3 to 6 m): no circle, no blur ring. Earth round every house, streets a shade paler with a darker verge,
  the plaza paved (joints) from level 2 and in Roman and Maya towns, tracks as paired wheel ruts over a strip fading into the map's road
  and out at the tile edge, paths from each field to the town.
- **G3, fields.** Rows along the field's `row` at 1.2 to 2.0 m (1.5 times that on Low) in a furrow tone and a row tone (cane has pale tops),
  a hedge with a pale lip, rounded corners, a hash tint per field, pasture with dots, vines dark rows on pale earth, fallow brown furrows,
  orchards and olives as rows of round crowns with their own shadows. West crop 0 to 3: cane, maize, tobacco, pasture; Rome: wheat, vines,
  fallow, pasture (`crop` missing: the old index). Colours are kept under the land's lit green after the grade (the first fallow and
  tobacco went maroon and near black under the LUT and were lifted).
- **G4, shadows.** `HEIGHT_M` (houses 6.5 and 9.5 m, mansion 9.5, chapel 12.5, church 17, cathedral 20, adobe 4: the kit's models times
  `ZEXP` / `ZEX`) sizes the cast shadow at 0.5 m a metre of height; pieces not listed keep the rule data's height at 0.34 as before. Four
  stacked hulls from the full length to the foot (0.45 dark at the foot, 0.14 at the tip), a tight dark line round every footprint, a short
  halo, walls and rings as before.
- **G5, the waterline.** `town_shore.gdshader` paints a narrow band of the coast's sand (wobbling edge) where the footprint meets the
  shore; `town_coast_mask.gdshader` (multiply blend, from the coast field the land shader reads) clears the tile over water past a
  quay's width. `tests/town_paint_test.gd` reads the atlas back: no texel above 3 % alpha more than 6 px seaward of the coast, for both packs.
- **Relief style.** It draws no town ground (never did: the `towns` texture was only in the table material); the ground mesh is hidden
  there and the style still works (`map_style_key_test`).
- **Cost** `tests/look_prof.gd` West table, High, 2000 x 923 vsync off, 100 frames, two rounds on a machine loaded by other agents, mean frame ms before -> after: 2.4: 41.8, 36.1 -> 39.3, 35.1; 1.2: 41.8, 31.8 -> 34.7, 30.7; 0.6: 34.7, 30.8 -> 32.1 (round 2 not finished); GPU median 18.4, 16.2 -> 17.9, 15.8 at 2.4. Draw calls +1 at every zoom (8359 -> 8360, 7816 -> 7817, 7828 -> 7829), primitives +98: the one mesh. Differences are inside the run-to-run spread. Texture memory by Godot's counter (it counts a viewport texture twice), whole map open, West High 107.1 -> 145.9 MB, Rome High 90.9 -> 119.9, West Low 97.7 -> 107.6, Rome Low 86.8 -> 94.2; nominal sizes: West High 8.8 MB (1880 x 1175) -> 19.4 MB atlas + 8.4 MB shade, Rome High 3.7 -> 14.5 + 3.7, West Low 3.9 -> 4.9 + 3.75, Rome Low 1.6 -> 3.7 + 1.6. Bake CPU (all tile painting; before one frame): West High 177 ms -> about 168 ms over 8 frames of at most 22 ms plus one tile, Rome High 85 -> 174 ms (the rows and scuffs; 6 frames), West Low 71 -> 146, Rome Low 48 -> 94; the worst single tile 6 to 10 ms. A town changing repaints one tile (about 2 to 9 ms). The explicit `--rendering-method gl_compatibility` run is the project's own default renderer and printed the same atlas sizes and PASS; Forward+ was not run (the web build is compatibility only).
- **Open.** The orchard crowns are painted flat; if the layout agent keeps tree sprites on orchard fields they stand on top of them. The
  taps are an approximation of mipmaps (a real chain would need a readback or a second, smaller atlas). Memory: Godot's counter reports
  a viewport texture at twice its size, the nominal sizes are in the table. Web: 4096 wide is the most the High atlas asks of the GPU
  (Low 2048); not run in a browser here.

**Second pass (2026-11-26).** *One predicate for what is drawn*: `TownPlan.drawn_at(name, pos, low)` (with `LOW_SKIP`) says whether the layer draws a plan item at this quality; `town_layer.gd` skips by it and the painter paints no shadow (`TownPaint.shadow_list`), earth lot or foot line for an item it says is not drawn (on Low the starting towns had 1,996 of 2,933 shadows bare; now 0). *Tracks come from the layout only*: the centre-to-field spokes are gone (595 at the starting towns); the painter draws `plan["tracks"]` and paints the 1.5 m lane between two facing plots as bare earth (a plot grows a lane bed towards a neighbour that faces it). *A field takes its tones from its land*: `crop_tones(ground, rome, crop, hash)` pulls the palette's ground colour towards the crop's hue and scales it so the field's mean luminance is a set fraction of the ground's (cane 1.08, maize 1.04, pasture 1.05, wheat 1.10, fallow 1.04, vines 0.92, tobacco 0.85; a 5 % hash tint on top): worst ratio over every field of the starting towns 0.67 .. 1.38 -> 0.84 .. 1.16 (measured from the painter's own colours against the palette's ground colour, `tests/town_ground_test.gd`, orchards excepted); hedges are one thin line (0.6 px) in the field's own tone darkened 28 %. `town_ground.gdshader`: when a row is under 1.5 screen px (`row_tex / fp`, fading 1.5 to 3) the 3 x 3 taps spread over at least one row period, so a field fades to its flat tone. *Orchards*: where sprites stand (High, the plan's first three orchards) the painter paints only the floor and the sprites' own shadows; where they do not (Low, other orchards) the painted crowns stay (batched polygons). *Cost*: polygons are batched (`_poly` adds a fan to one triangle array, `_f(d)` flushes before any other draw), foot lines and hedges are one command each, the lane loop works on packed arrays, Low draws fewer scuffs and coarser blobs; `stats()` has `sect_ms` by section. Bake CPU (best of 3) before the pass -> now: West High 168 -> 104..114, Rome High 174 -> 69..74, West Low 146 -> 72..77, Rome Low 94 -> 51..71 (the old painter's 177 / 85 / 71 / 48: reached on High, within noise on Low; this machine is loaded).
## The towns pass, piece 3: the fortifications in the Spanish colonial manner (as built, 2026-11-26, view only)

The third set of the main session's models (`tools/structures/gen_spec.py`, the block "The towns pass, piece 3"; pieces are
replaced by name with `repiece`, footprints stay inside `CTown.PD`, nothing under `campaign/`). Until now every wall tower,
fort and castle of the West wore a cone in the owner's colour (an onion cap on a round tower), which is neither of the place
nor of the time. A work of the 1500s and 1600s in the Indies is low and thick, and the kit now says so with one vocabulary:

- **The scarp** is battered (the renderer's `wall` shape takes a foot and a top thickness; polygons taper to their top) and
  stands on a darker foot band (`coq_dk`); **the cordon** (`coq_lt`) runs where the terreplein begins; **the parapet** is a low
  wall round a bastion and blocks with embrasures between them along a curtain (`merlons`, half an embrasure at each end so two
  stretches meet in a whole one).
- **The garita** (`garita`): a sentry box corbelled out at a salient, with watch slits, a tiled dome and a gilt ball. It is the
  mark of the Spanish works and replaces the hats; its dome takes the roof tile's owner glaze.
- **The owner** is on flags (`flag`: the owner's colour with a pale band), on banners and on the arms over a gate (`shield`),
  never on a roof shaped like a hat.

The pieces:

- **The stone curtain's tower** (`stone_tower`, the level 2 wall of both packs until Rome has its own): a battered drum a
  storey above the curtain, a cap band and merlons round the rim, a banner on its face, a flag. **Its gate** (`stone_gate`): a
  gatehouse with the arch, the arms over it, banners either side, merlons and a flag; both faces alike (the piece has four
  yaws: a half turn shows the same).
- **The bastion** (`bast_point`, the towers of the level 3 trace): an arrowhead with its flanks and faces, the parapet, two
  guns firing across the faces, the garita at the salient, a flag at the gorge. **The gate of the trace** (`bast_gate`): the
  rampart pierced by an arch, a portal of pale stone with pilasters, the arms and a pediment, a bell gable with its bells, a
  garita at each end. **Campeche's baluarte**: a broader bastion with three garitas, four guns and a guard house.
- **The fort** (`fort`, every colonial town's): a square of four arrowhead bastions with a garita at each salient, embrasures
  along the curtains, a gate with the arms, the commandant's house under a tile roof, the flag. **The harbour fort**: a low
  battery along the water with embrasures and guns, a tower house behind it, garitas at the ends, on its rock.
- **El Morro of Havana**: the castle on its headland with the landward front of two bastions towards the town, the barracks
  under tiles, the sea platform running out to the point and the light tower with a lantern and cupola.
  **La Fuerza**: the square castle of four bastions and the round tower with the Giraldilla on its dome.
  **The Alcazar de Colon**: two storeys of pale stone, five arches over five between solid end blocks, a flat roof, the
  owner's cloths over the upper loggia's rail (it had domes in the owner's colour).
- **The lighthouse**: a tapering whitewashed tower on a stone base, two bands in the owner's colour, a gallery, the lantern and
  a tiled cupola.
- **El Morro of San Juan, San Marcos, San Juan de Ulua, Fort Charles, the rock fort of Tortuga** keep their bodies and lose
  their hats (`decap`): a garita's cone becomes a tiled dome, a tower's becomes a cap band and merlons, a lantern tower's a
  cupola, a roof in the flat owner's colour becomes roof tile; San Marcos's moat (a blue square under the fort) is gone.

Where a piece meets the drawn curtain (`town_ring.gd` SPEC) it has the curtain's heights: the bastion's body ends at 3.6 m and
its cordon at 3.86 (the "bast" ring: 6.1 and 7.1 after the kit's 1.7), the drum tower stands over the "stone" ring's 5.95 m
merlons. The kit's cannon is a siege piece: guns on a terreplein are drawn at three quarters of the size asked. 41 sprites
(16 pieces) were rendered at both sizes and packed with `pack.py --append`. Checked on kit sheets in three owners' colours
(New Spain gold, France blue, England red) and in the game at Havana, Cartagena, Campeche, Santo Domingo, San Juan, Veracruz,
Portobelo, St Augustine, Port Royal and Port-de-Paix. Rome's stone walls show the same drum tower and gatehouse until piece 4
gives Rome its own (square towers, an arched gate between them, the citadel's keep). Next pieces: 4 Rome's dwellings, temples,
walls and harbour, 5 the harbour kit, 6 English, French and Dutch house forms.

## The towns pass, piece 4: Rome's towns (as built, 2026-11-26, view only)

The fourth set of the main session's models (`tools/structures/gen_spec.py`, the block "The towns pass, piece 4"; nothing
under `campaign/`, `CTown.PD` unchanged). Until now a town of the Rome pack was white boxes under steep red pyramids, a box
with stripes for a temple and a round tower under a cone, and its stone walls had the West's drum towers and a Spanish portal
with a bell gable for a gate. The set is a town of Italy in the third century before our era:

- **The house** (`roman_house`, the atrium house): a low block closed to the street, its roof four tiled planes falling
  INWARD to the opening over the atrium (`atrium_roof`: the outer walls carried up as a parapet, four wedges, the dark
  opening), stucco over a dark red dado, a door between two shops under a tiled pentice on posts, an upper room over the back
  corner under its own tiles. Two more kinds share its footprint row: **the shop house** (`roman_house_b`: two storeys, shops
  below, a timber balcony, a low gable) and in a city **the tenement** (`roman_house_c`: shops, two floors of small windows,
  the lower wall painted dark red, a balcony along the first floor, a hipped roof). `TownPlan._house_name` picks by the
  house's hash: a village is huts; a town is two atrium houses in three and one shop house; a city (level 2) adds one tenement
  in four.
- **The hut** (`hovel`: a village's house and the farmstead of the country): wattle and daub between posts on a stone footing
  under a deep thatch (the kit's `thatch_t`, the owner's colour as a light glaze), a cloth in the door in the owner's colour, a
  lean-to of boards, storage jars. A village growing into a town changes from thatch to tile.
- **The temple** (`temple`, and `shrine` as the same thing small with two columns and an altar with its fire in front;
  `tuscan_temple(w, d, pod, colh, cols, rows, doors, rise, ...)`): the Tuscan manner. A high podium climbed by a stair between
  cheeks on the front only (fires burning on the cheeks), a deep porch of widely spaced columns, the cella behind as wide as the
  porch with three doors, a low wide tiled roof with deep eaves, the gable in the owner's colour with a gilt disc, terracotta
  figures at the corners and a gilt one on the ridge. The shrine is rendered at four facings now (it was one).
- **The Capitol** (`capitol`, Rome's landmark): the same temple at its largest, six columns across and three rows deep, the
  four-horse chariot in gilt on the gable.
- **The basilica** (`basilica`, a city's hall): a tall nave lit by a clerestory, a colonnade open to the square along its front
  under a lean-to of tiles, a closed aisle behind, a door in each gable end.
- **The watchtower** (`tower_rome`, the tower at a city's edge and the citadel's keep): squared stone with the door a storey up,
  a timber gallery round the upper room, a pyramid of tiles, a fire basket, the standard. The model stands at 45 degrees so two
  faces show.
- **The wall's tower and gate** (new names `rome_tower`, `rome_gate`; `TownPlan.WALL_KIT["rome"]`): a square tower of squared
  stone a storey above the curtain, crenellated, an arched window in every face (the faces are one definition used four
  times, so it is the same from every side); a gate that is an arched passage through a gatehouse between two such towers, the
  same on both faces, a gallery of small arches and the owner's round shield over the arch. Heights follow the drawn curtain
  (`town_ring.gd` SPEC "stone" 4.4 / 5.1 / 5.95 m, "stone_hi" 6.0 / 6.8 / 7.7 m): tower 7.6 + 0.5 + 0.85, gatehouse 7.0 + 0.45 +
  0.8, gate towers 8.6 + 0.5 + 0.85. A square tower must stand square on its stretch of wall, so the tower is rendered straight
  and at 45 degrees and `_ancient` gives each tower the facing of its wall (`yaw_along(direction) % 2`; a gate's flanking towers
  take the gate's). The West keeps `stone_tower` / `stone_gate` (piece 3).
- **The owner** is on the tiles (the kit's tile glaze), the temples' gables, the door cloths, the shields over the gates and
  the standards (`vexillum`: a square cloth hung from a crossbar, a gilt fringe and point), not on hats.

View names without a row in the rules data stand on the row of the piece they replace (`TownPlan.pd_of`: `rome_tower` on
`stone_tower`, `rome_gate` on `stone_gate`, every `roman_house*` on `roman_house`), so the plan lays them out as before and
`campaign/ctown.gd` is untouched. New materials: `stucco`, `stucco_sh` (a wall in the shade of a porch), `dado`,
`terracotta`. 55 sprites in each atlas (11 pieces: houses and hut at eight facings, temple, shrine, basilica and Capitol at
four, the wall tower at two, the gate at four, the watchtower at one); the big atlas is 2048 x 1792, the small 2048 x 640.

Checked: town_fit_test, town_plan_test, town_ground_test PASS, town_tap_test and town_paint_test PASS in a window; pictures
of Roma, Capua, Beneventum, Tarentum, Carthago and Mediolanum before and after, and Roma and Capua as cities with walls 2 and 3.

Open: every culture of the pack still builds this Italic set (a Greek city wants a Doric temple on its steps, a stoa and
courtyard houses; a Punic one flat roofs and terraces; a Celtic or Iberian one thatch, round stone huts and a timber gate:
the next piece, a skin by founding culture at draw time); the landmarks other than the Capitol (the Acropolis, the Byrsa and
the cothon, Euryalus, Massalia's temple) are the old models; the harbour (warehouses, pier, lighthouse, ship shed) is the
West's; the palisade of walls 1 is shared with the West; the tiled planes of the big temples are flat colour (no tile rows).

## The towns pass, piece 5: the founding peoples of the Rome pack (as built, 2026-11-26, view only)

The fifth set of the main session's models (`tools/structures/gen_spec.py`, the block "The towns pass, piece 5"; nothing
under `campaign/` or `sim/`, `CTown.PD` unchanged, the rules hash does not move). Piece 4 gave every town of the Rome pack the
Italic set, so Athens, Carthage and Gergovia looked like Capua. Now a town is drawn in the manner of the people who founded
its region (`CData.region_culture`), whoever holds it: a Carthage taken by Rome keeps its cubic houses and hangs red awnings.

**How it is wired.** The plan does not change: `TownPlan` lays the town out with the Italic names, their footprints (`pd_of`)
and their rules rows. `TownPlan.SKIN` maps, for each culture, six plan names to the names drawn instead (`roman_house`,
`roman_house_b`, `roman_house_c`, `temple`, `shrine`, `basilica`); `TownPlan.skin_of(r)` is the manner of region r (0, the
plan's own names, outside the Rome pack and for the four Latin regions) and `TownPlan.skin(name, cul)` the name drawn.
`TownLayer` exchanges the name at its two sprite lookups only (`_build_cmds`, `_draw_town_body`; the cache key is the name
drawn) and falls back to the plan's sprite if an exchanged one is missing. Every piece stands inside the footprint of the
piece it is drawn for. The village's hut, the watchtower, the walls, the harbour and the landmarks are not exchanged.

- **The Greek cities** (13 regions: Apulia, Bruttium, eastern Sicily, Corsica, Ilergetia, Massalia, Macedonia, Thessaly,
  Epirus, Aetolia, Attica, Achaea, Laconia). The house (`gk_house`, `greek_house(two, shop)`): limewashed wings on a stone
  footing round a court closed to the street, a porch on posts along the main wing, low tiled gables; `gk_house_b` opens a
  workshop on the street under an awning in the owner's colour; `gk_house_c` raises the side wing to two storeys. The temple
  (`gk_temple`, `doric_temple(L, W, colh, nl, ns, rise, cr)`): three steps all round, the colonnade all round the cella
  (columns without bases, a strong taper, cushion capitals), the frieze banded in the owner's colour, low gables east and west
  in the owner's colour with gilt figures; its long side faces the square. The shrine (`gk_shrine`) is round: steps, ten
  columns round the cella, a cone of tiles. The hall on the square (`gk_stoa`): a row of nine columns along the front, shops
  behind in the shade, a long low roof. The landmark `greek_temple` (Massalia) is the same temple at ten columns by six, in
  place of the striped box.
- **The Punic towns** (8 regions: western Sicily, Sardinia, Baetica, Contestania, Zeugitana, Byzacena, Numidia, Mauretania).
  The house (`pu_house`, `punic_house(st, annex, sh)`): cubes of limewashed brick, flat roofs behind parapets used as
  terraces (`terrace`: an awning in the owner's colour on four posts, the stair hut, jars), a painted band under the parapet,
  few and small windows; `pu_house_b` is a broad block of two storeys, `pu_house_c` of three. The temple (`pu_temple`) is a
  walled sanctuary: the gate between two pylons, the chapel at the back on steps under an Egyptian cornice (`cavetto`,
  `naiskos`) with a gilt sun over its door and two free pillars in the owner's colour before it, the altar with its fire, a
  row of votive stones, a portico along one wall. The shrine (`pu_shrine`) is the chapel alone with its pillars and stones.
  The hall (`pu_hall`): a flat roofed block on square piers, stalls under awnings, a terrace above.
- **The hill peoples** (11 regions: Lusitania, Gallaecia, Carpetania, Celtiberia, Edetania, the Volcae, the Arverni, the
  Allobroges, Cisalpina, Samnium, Illyria). The house (`ce_house`, `oppidum_house(long, granary)`): posts and daub on a stone
  footing under a steep thatch that comes low, crossed gable timbers, the owner's cloth in the door, a wattle fence;
  `ce_house_b` is a round house of dry stone under a cone of thatch with a curved yard wall; `ce_house_c` adds a store raised
  on posts. The temple's plot holds the chief's hall (`ce_temple`): a great timber hall with its gable to the square, the
  thatch coming down over two low aisles, the gable wall of planks hung with shields (the owner's among them), carved door
  posts, a standard with a gilt boar and a fire before the aisles. The shrine (`ce_shrine`) is a sacred enclosure: a ring of
  carved posts, two of them a gateway under a lintel, a standing stone with offerings. The hall (`ce_hall`): a long house of
  planks raised on posts under one thatch, shields along its wall.

19 pieces, 106 sprites an atlas (the houses at eight facings, the temples and halls at four, the two round shrines at one);
the atlases are 2048 x 1920 (big) and 2048 x 640 (small). `tests/town_skin_test.gd`: every exchanged name resolves in both
atlases at every facing (a house at its own eight), no exchanged sprite is wider than 1.3 times the plan's piece plus half a
metre, the manner follows the founding culture (Attica, eastern Sicily, Zeugitana, Sardinia, the Arverni, Samnium; Latium and
Campania keep the plan's names) and nothing is exchanged in the West pack.

**Open.** The walls are the Roman set for everyone (the Greek roofed towers, the Punic rounded merlons and the hill forts'
timber gates are not built: a hill fort at walls 2 stands behind Roman stone). The old landmarks are still the old models (the
Acropolis, the Byrsa and the cothon, Euryalus). The harbour is the West's. A village's hut is the Italic one in every
culture. Samnium is drawn with the hill peoples' thatch because its culture row is the Celtic one; an Italic hill set of its
own is a possible later piece. The manner follows the region's founders and never changes with the owner, which is a choice:
say if a long occupation should rebuild a town.

## The towns pass, piece 6: the great places of the Rome pack (as built, 2026-11-26, view only)

The sixth set of the main session's models (`tools/structures/gen_spec.py`, the block "The towns pass, piece 6"; nothing
under `campaign/` or `sim/`, `CTown.PD` and `CTown.LANDMARKS` unchanged, the rules hash does not move). The four landmarks of
the Rome pack that pieces 4 and 5 left as the old models are rebuilt under their own names (`repiece`, one facing each, the
same plots):

- **The Acropolis** (`acropolis`, Athens): a flat topped rock, its walls built up sheer in pale stone; a stair of thirteen
  treads along the south flank from the east to the landing under the gate building at the west end (`stair_x`: stacked
  blocks in two alternating stones, so the profile reads as steps); the gate building with a columned wing to the town; the
  great temple along the south edge (`pc_parthenon`: piece 5's `doric_temple` at nine columns by five, its long colonnade to
  the town, the gables in the owner's colour); the bronze goddess on her pedestal with shield and spear, the spear point
  gilt; behind her the old temple with its porch of maidens; an altar with its fire at the east end.
- **The Byrsa** (`byrsa`, Carthage): the citadel hill in two terraces behind limewashed walls on an ochre footing, six
  square towers with a band in the owner's colour, ten cubic houses on the lower terrace (terraces of clay, awnings in the
  owner's colour on every second one), the great stair up the south side with fires at its foot (`stair_s`), and at the
  top on its steps the temple of Eshmun: piece 5's chapel (`naiskos`) at its largest, under an Egyptian cornice, a gilt sun
  over the door, two free pillars in the owner's colour with gilt heads.
- **The round war harbour** (`cothon`, Carthage): a ring of thirteen ship sheds under tiled gables, three columns at each
  mouth, open to the south where the channel leaves between two towers; the basin; the admiral's island with six sheds of
  its own and the tower from which orders were given (a gallery, a cap in the owner's colour, a flag); a footbridge to the
  ring; four galleys on the water with a stripe in the owner's colour.
- **Euryalus** (`euryalus`, Syracuse): the battery of five towers that carried the catapults standing out before their
  curtain (a darker footing and string course, two slits a tower, catapult frames on the second and fourth), the keep
  narrowing behind them to the rear tower under a pyramid of tiles with the flag, a barracks in the court, a gate tower on
  the east flank. The three ditches cut in the rock are not shown: strips on the rock's top did not read at this size.

Helpers added: `blob(n, rx, ry, jit, seed)` (an ellipse with a fixed waver, for a rock that is not round), `stair_s` and
`stair_x`, `crenel_tower(x, y, z, s, h, m, cap, band, r)`. 4 sprites an atlas, in their old places' sizes (big 2048 x 1920,
small 2048 x 640, unchanged).

**Open.** One facing each, as before (a landmark does not turn with its town). The harbour of a Rome pack town is still the
West's (warehouses, a pier, a crane). The walls are the Roman set for every culture. Rome's own landmark (`capitol`) was
rebuilt in piece 4; `greek_temple` (Massalia) in piece 5.

## The towns pass, piece 7: the ancient harbour (as built, 2026-11-26, view only)

The seventh set of the main session's models (`tools/structures/gen_spec.py`, the block "The towns pass, piece 7"; nothing
under `campaign/` or `sim/`, the rules hash does not move). A harbour of the Rome pack drew the colonial warehouse, the same
building again as its shed, and the colonial lighthouse. Three pieces are drawn on their plots in every town of the pack:

- **The storehouse** (`horreum`, on the plot of `warehouse`): a long masonry hall on a raised floor, buttresses along both
  long walls, slits under the eaves, two wide doors on the quay side each with its loading ramp, a low tiled roof, jars
  standing in a row and sacks outside.
- **The ship sheds** (`neosoikos`, on the plot of `shed`): two slips side by side under two tiled gables, solid side walls, a
  row of piers between the slips, columns at the mouths, a galley drawn up in each with her bow and bronze ram to the water
  and a stripe in the owner's colour.
- **The pharos** (`pharos`, on the plot of `lighthouse`): a square stage tapering upward on its platform, an eight sided
  stage, a round top with the fire; a stair to the door, slits up the stage, a band in the owner's colour.

**How it is wired.** `TownPlan.SKIN_PACK` holds the names exchanged in every town of a pack whatever its culture
(`"rome": warehouse, shed, lighthouse`); `TownPlan.skin(name, cul)` applies it before the founding culture's table of piece
5. `HARBOUR_KIT` keeps the one set of plan names, so footprints, the wet-ground lists and the tests of where things stand
are unchanged. The quay, the pier, the slipway, the hull on the stocks and the rowing boat are the shared kit's (timber and
stone that suit both ages). 17 sprites an atlas (the storehouse and the sheds at eight facings, the pharos at one); the
atlases are 2048 x 2048 (big) and 2048 x 704 (small). `tests/town_skin_test.gd` checks the pack's exchange (in every manner,
a sprite at every facing the plan's piece has, none in the West pack).

**Open.** The hull on the stocks (`hullframe`) is the West's frame of a round ship, not a galley's. The pier is timber
everywhere; a stone mole with an arch is not built. The walls are the Roman set for every culture.

## The towns pass, piece 8: the walls of the founding peoples (as built, 2026-11-26, view only)

The eighth set of the main session's models (`tools/structures/gen_spec.py`, the block "The towns pass, piece 8";
`game/campaign/town_ring.gd`; nothing under `campaign/` or `sim/`, the rules hash does not move). After piece 5 a Greek, a
Punic or a hill town kept its own houses and temples and still stood behind Rome's grey curtain, square crenellated towers
and arched gate. Each manner now has its own wall at levels 2 and 3 (level 1 is the shared palisade):

- **Greek** (`gk_tower`, `gk_gate`): squared limestone in level courses, a chamber above the curtain with shuttered
  windows for the engines under a pyramid of tiles; the gate is a doorway under a stone lintel with the owner's shield
  over it and a tiled gable across the passage, between two such towers.
- **Punic** (`pu_tower`, `pu_gate`): limewashed brick on an ochre footing, the walls leaning inward, a band in the owner's
  colour, an Egyptian cornice and rounded merlons; the gate is a tall doorway in ochre jambs with a gilt sun over it.
- **The hill peoples** (`ce_tower`, `ce_gate`): a base of dry stone laced with beams (the beam ends show in rows), a
  timber stage with a plank breastwork hung with shields under a pyramid of thatch; the gate is a pair of plank doors
  between two heads of the rampart under a thatched fighting stage on four great posts.

**The curtain.** `TownRing.LOOK` holds, for each manner, what replaces a stone ring's drawing: the face, cap, walk and
parapet colours (sampled from the manner's own tower, as `SPEC`'s are from Rome's), the course spacing, and three forms:
`foot` / `foot_h` (the ochre footing under the Punic limewash), `round` (a merlon ends in a half round, drawn as a block
and a half disc of `ROUND_SEG` triangles, its thickness behind it) and `beams` (rows of beam ends in the hill peoples'
dry stone, each row set off from the one below) with `mface`, `ml` and `pitch` making the parapet a plank breastwork.
`TownRing.spec_of(kind, look)` lays a look over the kind's spec for "stone" and "stone_hi" only, and
`TownRing.cmds(ring, detail, look)` draws with it. A look never changes the thickness or the heights, so the footprint,
the cast shadow on the town's ground and the towers' places are the same in every manner.

**How it is wired.** `TownPlan.SKIN` gains three names for each manner: `rome_tower`, `rome_gate` and `tower_rome` (the
watchtower and the citadel's keep, drawn as the manner's wall tower). The plan still lays the wall out with the Roman
names and footprints; `TownLayer._ring_cmds` passes `TownPlan.skin_of(r)` as the look. 18 sprites an atlas (a tower
straight and at 45 degrees, a gate at four facings); the atlases are 2048 x 2112 (big) and 2048 x 768 (small).
`tests/town_skin_test.gd` covers the new names and checks every look on both stone kinds, with and
without detail: the same thickness and heights, the same drawn box.

**Open.** The palisade of walls 1 is one for every manner and both packs. A look does not carry the owner's colour (the
ring's vertices are plain colour). The citadel's enclosure is the same square in every manner. Samnium draws the hill
peoples' wall with their thatch.

## The towns pass, piece 9: the nations of the West pack (as built, 2026-11-26, view only)

The ninth set of the main session's models (`tools/structures/gen_spec.py`, the block "The towns pass, piece 9";
`game/campaign/town_plan.gd`; nothing under `campaign/` or `sim/`, the rules hash does not move). Every colonial town of
the West pack was the Spanish set: plastered houses under low tiled hips, portales, azoteas and balconies, whether the
flag over it was Spain's, England's, France's or the Dutch. A town founded by the English, the French or the Dutch is now
drawn in its founders' manner, whoever holds it (the rule the owner confirmed for the Rome pack on 2026-11-26: a town keeps
its founders' manner). The founder is the faction that holds the region when the campaign starts: Port Royal, Sevilla la
Nueva and Belize are English, Leogane and Nouvelle-Orleans French, Port of Spain and Cumana Dutch. Every other colonial
town stays the plan's own Spanish set; the havens and the native towns are untouched.

- **English** (`en_house`, `en_house_b`, `en_house_c`, `en_house_d`): a timber framed house of a storey and a half, close
  studding on a brick footing, the upper floor jettied over the street under a steep gable, the brick stack built against
  the end wall; a brick house with stone quoins, a band under the eaves, a stack in each gable, dormers and a hood over
  the door; the merchant's house, a brick ground floor with the shop's window and board, two jettied floors of timber
  frame under twin gables to the street, a painted sign in the owner's colour; a brick town house of two full floors
  under a hipped roof with quoins, a string course, dormers and a tall stack at each end. The brick is dark so the walls
  stand apart from England's red roofs.
- **French** (`fr_house`, `fr_house_b`, `fr_house_c`, `fr_house_d`): the Creole house on its raised brick floor, a
  gallery on posts round three sides under one roof that breaks from a steep hip to a shallow skirt; a house of colombage
  (posts set close in plaster on a stone sill) under a steep half hipped roof with a lucarne, a stone stack and a lean-to;
  the town house with a gallery on posts before each of its two floors, the stair at the end, one hipped roof over both;
  the master's house, two stuccoed floors with stone corners, an iron balcony over the door and the tall pavilion roof
  with lucarnes on every side. Shutters and doors are the owner's colour.
- **Dutch** (`nl_house`, `nl_house_b`, `nl_house_c`, `nl_house_d`): a brick house with its crow stepped gable to the
  street, white bands across the front, the loft door under a hoist beam, a lean-to at the side; the plastered house of
  the islands, ochre edged in white under a bell gable with scrolls on its shoulders; the merchant's house, four floors
  of brick under a tall stepped gable with the loft doors one above the other in the owner's colour; two narrow houses
  wall to wall, a yellow brick one under a stepped gable and a taller plastered one under a neck gable.

**How it is put together.** The plan does not change: `TownPlan` lays the town out with the Spanish set's names,
footprints and rules rows. `TownPlan.SKIN` gains the manners 4 (English), 5 (French) and 6 (Dutch), each mapping the ten
house names of the plan (`house_s_` and `house_m_` in the four wall colours, `adobe_sa`, `adobe_wh`) to two low forms and
two tall ones. `TownPlan.SKIN_NATION` names the manner of a faction key; `skin_of(r)` in a pack other than Rome builds the
founders' table once for the pack from the faction rows' `regions` (a story campaign with its own start has its own
founders) and returns the region's manner; in the Rome pack it is the founding culture as before. `TownLayer` already
exchanges the name at its two sprite lookups; a manner above 3 has no `TownRing.LOOK`, so the West's walls are untouched.
Roofs are `roof_tile` (the owner's colour as a glaze): an English town taken by Spain keeps its gables under Spain's
roofs. New helpers in the kit: `gable_roof` (gable walls in the wall's material, a tie beam, a king post and struts),
`studs`, `chimney`, `casement`, `dormer`, `quoins`, `step_gable`, `bell_gable`, `neck_gable`, `hoist`. 12 pieces, 96
sprites an atlas (every house at eight facings); the atlases are 2048 x 2240 (big) and 2048 x 768 (small).
`tests/town_skin_test.gd` checks that every exchanged name resolves in both atlases at every facing with a sprite of its
own, that none is much wider than the plan's piece, that the seven towns are drawn in their founders' manner and no
other town of the West is exchanged, and that switching back to the Rome pack gives its own manners again.

**Open.** The church, the mansion, the warehouses, the forts and the walls are the Spanish set in every nation's town.
Sevilla la Nueva was a Spanish foundation and is drawn English because England starts with it. The Brethren's havens
have one manner. A town built up by a new owner does not mix manners.

## The towns pass, piece 10: the churches of the West's nations (as built, 2026-11-26, view only)

The tenth set of the main session's models (`tools/structures/gen_spec.py`, the block "The towns pass, piece 10";
`game/campaign/town_plan.gd`; nothing under `campaign/` or `sim/`, the rules hash does not move). After piece 9 an
English, a French or a Dutch town had its own houses round the Spanish church: a bell gable, a domed sanctuary, two
towers under tile caps. Each nation now has its chapel, its parish church and its great church on the plan's three plots
(the plan's `chapel` at town level 0, `church` at level 1, `cathedral` at level 2).

- **English** (`en_chapel`, `en_church`, `en_cathedral`): squared pale stone on a darker plinth. The chapel: a steep roof
  between stone gables, a gabled porch, a bellcote under a lead cap astride the front gable, buttresses, an east window.
  The parish church: a west tower with string courses, angle buttresses, a clock, bell openings on every face,
  battlements, corner pinnacles and a flag in the owner's colour; a buttressed nave with tall windows; a lower chancel.
  The great church: a taller tower under a lead spire with a gilt cock, the nave's clerestory over lean-to aisles, a
  chancel with an east window of three lights.
- **French** (`fr_chapel`, `fr_church`, `fr_cathedral`): limewashed walls on a stone sill, stone dressings, steep roofs.
  The chapel: a round apse under its cone, the door in a stone surround under a round window, a needle spire with a
  cross riding the ridge, a sacristy under a lean-to. The parish church: short transept arms, a round apse, a front
  between stone pilasters with a rose, and the clocher on the ridge: a square stage, an open lantern with the bell, a
  tall needle. The great church: a front of four stone pilasters under a pediment with a rose, between two towers each
  capped a l'imperiale with a lantern and a small needle; a tall nave over lean-to aisles, a transept as high as the
  nave, a fleche over the crossing, a round apse.
- **Dutch** (`nl_chapel`, `nl_church`, `nl_cathedral`): brick with white bands and white window frames. The chapel: a
  preaching house between two stepped gables, the door in the owner's colour under a round window, an open bell turret
  under a pear shaped lead cap astride the ridge. The parish church: the eight sided preaching church, a tall window on
  every side, the roof rising to an open lantern under a pear shaped cap and a gilt cock, a porch under a white
  pediment, the consistory behind under a stepped gable. The great church: a brick tower banded and quoined in white
  with a clock, crowned by a white balustrade, two open lanterns one above the other and a pear shaped cap; a tall nave
  ending in a stepped gable, each bay of the aisles under its own cross gable.

**How it is put together.** `TownPlan.SKIN` manners 4, 5 and 6 gain `chapel`, `church` and `cathedral`. The plan, the
plots, the footprints (`CTown.PD`) and the shadow heights (`TownPaint.HEIGHT_M`) go by the plan's names and do not
change; every new piece keeps to the Spanish piece's footprint (the test's bound on a sprite's width holds at every
facing). Tiled roofs and spires are `roof_tile` (the owner's colour); the lead caps, the English spire and the Dutch
turrets are a new material `lead`, the English stone `ashlar` on `ashlar_dk`. New helpers in the kit: `battlements`,
`pinnacles`, `needle` (a spire with a cross or a gilt cock), `onion`, `open_lantern`, `clock_s`, `rose_s`, `framed` (a
tall window with a mullion and a transom), `step_gable_x` (a stepped gable that faces east or west), `_en_tower`. 9
pieces, 72 sprites an atlas (eight facings each); the atlases are 2048 x 2496 (big) and 2048 x 896 (small).
`tests/town_skin_test.gd` checks that each nation's three churches resolve in both atlases with a sprite of their own at
every facing, that none is much wider than the plan's piece, and that a town of no nation's founding keeps the plan's
own church (6 manners, 1,116 sprite lookups).

**Open.** The mansion, the warehouses, the forts and the walls are the Spanish set in every nation's town. The shadow a
church casts on the town's ground is the Spanish piece's height. The havens have one manner.

## The towns pass, piece 11: the great houses and the warehouses of the West's nations (as built, 2026-11-26, view only)

The eleventh set of the main session's models (`tools/structures/gen_spec.py`, the block "The towns pass, piece 11";
`game/campaign/town_plan.gd`; nothing under `campaign/` or `sim/`, the rules hash does not move). After piece 10 an
English, a French or a Dutch town had its own houses and churches round the Spanish governor's house (coquina under a
low tiled hip, an arcade, a long balcony) and plank warehouses on its quay. Each nation now has its great house on the
plan's `mansion` plot and its warehouse on the quay's `warehouse` plots.

- **English** (`en_mansion`, `en_warehouse`). The King's House, brick in the artisan manner of the 1650s (Bacon's Castle
  in Virginia, St Nicholas Abbey and Drax Hall in Barbados): two floors between coped end gables, each carrying a stack
  of three diagonal shafts; a porch tower of two floors under its own gable before the door, the flag on it; a gabled
  bay each side of the porch; stone quoins, a string course, mullioned windows. The wharf warehouse: a brick ground
  floor under a boarded loft, the lucam (the boarded hoist house) jettied out on struts over the cart doors and gabled
  through the eaves, the cart doors in the owner's colour, casks on the wharf.
- **French** (`fr_mansion`, `fr_warehouse`). The governor's hotel: a corps de logis of three bays standing back between
  two pavilions, each pavilion under its own tall roof with a lucarne and two lead finials; a perron to the door in a
  stone frontispiece, the window of the great room over it behind an iron balcony, a pediment with a round eye breaking
  the eaves; stone corners, shutters and doors in the owner's colour, a tall stone stack each side, the flag on the
  ridge. The King's storehouse: a long stuccoed range on a stone sill under a steep hipped roof with a lead finial at
  each end of the ridge, three arched doors in the owner's colour, small barred windows, a loading lucarne with its
  hoist over each outer door.
- **Dutch** (`nl_mansion`, `nl_warehouse`). The governor's house in the manner of a town hall at home: two floors of
  brick on a high basement between stepped end gables, white bands, a double stair with an iron rail to the door, a
  stepped gable over the door with the arms on it, cross windows whose lower shutters are in the owner's colour, a loft
  door in each end gable, the flag. Three pakhuizen wall to wall on the quay, each with its gable to the water under a
  spout: red brick, dark brick and yellow IJssel brick, the middle one a floor taller; under each hoist a column of
  loft doors in the owner's colour over the wide door.

**How it is put together.** `TownPlan.SKIN` manners 4, 5 and 6 gain `mansion` and `warehouse`. The plan, the plots, the
footprints (`CTown.PD`) and the shadow heights (`TownPaint.HEIGHT_M`) go by the plan's names and do not change; every
new piece keeps to the plan's piece's footprint (the great houses 8.0 to 8.4 m by 5.0 m, the warehouses 11.6 m by 6.6
to 6.8 m). New helpers in the kit: `coped_gable` (a gable wall standing above the tiles under a stone coping, for a
ridge along x or y), `diag_stack` (a brick base carrying square shafts set on the diagonal), `mullioned` (a stone
window of several lights under a transom), `kruis` (the Dutch cross window, its lower half shuttered), `spout_gable`,
`epi` (the lead finial of a French roof). 6 pieces, 48 sprites an atlas (eight facings each); the atlases are 2048 x
2688 (big) and 2048 x 896 (small). `tests/town_skin_test.gd` checks that each nation's great house and warehouse
resolve in both atlases with a sprite of their own at every facing, that none is much wider than the plan's piece, and
that a town of no nation's founding keeps the plan's own (6 manners, 1,212 sprite lookups).

**Where they show.** The plan places a great house only in a town of level 2 that has room for it, and a warehouse
only where the quay has room. Of the seven towns in a nation's manner, a new campaign's plans at walls 2 show the
great house at Belize, Nouvelle-Orleans and Cumana and a warehouse at Nouvelle-Orleans (level 2) and Cumana (level 1);
Port Royal, Leogane and Port of Spain have room for neither.

**Open.** The forts, the walls, the market, the tavern and the shed by the slipway are the Spanish set in every
nation's town. The shadow a church or a great house casts on the town's ground is the Spanish piece's height. The
havens have one manner.

## A ring squeezed onto a spit is not drawn (as built, 2026-11-26, view only)

`TownPlan._walls` lays a loop round the town, pulls every vertex in off the coast and opens the edges that have no room.
On a spit of sand the loop shrinks and what stays closed is a tight curl of grey crenellated curtain: a fan beside the
houses (Port Royal and Sevilla la Nueva). The rule (`TownPlan._wall_verdict`, pure geometry, called once in `_walls`
before the Rome branch): a stretch is a maximal run of closed edges of the final `open` array, after the gate is placed
(it may wrap past vertex 0). Only the longest stretch (the first in loop order on a tie) can be drawn; every other stretch
is opened. With `len` its length in px, `share = len / perimeter` and `bend = len / (edges * TAU / N)` (the radius of the
arc it would be of a circle), the verdict says `short` when `len < 30` (`WALL_MIN_LEN`) and `curl` when `share < 0.70`
(`WALL_MIN_SHARE`) and `bend < 20` (`WALL_MIN_BEND`). `_walls` hides a ring that is `short` (any pack, any kind), and a
ring that is a `curl` only when it is the West kit's masonry curtain (kind stone or bast, not laid by `_ancient`). The
Rome pack's walls (`_ancient`) and the palisades are exempt from the curl test: in pictures with every ring drawn they read
as the place's wall at the same numbers (Olisipo, Corinthus, Capua, Rhegium, Cabo Gracias a Dios). A ring that is not drawn
leaves nothing: no curtain, gate, tower or cut circle; a loop with no open edge is never touched; the fort, star forts,
sea walls, Campeche's bastions and the Rome citadel at walls 3 are not the ring and stay.

Hidden (24 of 690 rings, five West towns): Port Royal and Sevilla la Nueva at levels 0 to 2, walls 2 and 3 (curls);
Pensacola level 0, walls 2 and 3 (curl, 46 px, share 0.60, bend 18.8); San German level 0, walls 2 and 3 (short);
Port of Spain levels 0 and 1 at every walls and level 2 at walls 2 and 3 (short, 7 to 27 px). The Rome pack hides nothing;
it changes only where a second stretch of 3 px is opened (Attica, levels 0 to 2, walls 2 and 3). The town's fort stands for
its defences where there is one (the star forts of Port Royal's neighbourhood, Pensacola, San German, Port of Spain).

Measured and ruled out: the share of its intended radius that the ring keeps after the coast pull-in (Port Royal keeps
0.95, Olisipo 0.90, Sevilla la Nueva level 2 0.99, Attica level 2 0.63) does not separate the cases, nor does the count of
houses beyond the wall. `tests/town_wall_rule_test.gd` works `short`, `curl` and the drawing out again from the probe
(`TownPlan.wall_probe`) for every region, level and walls of both packs.

**Open.** A straight landward wall with a gate across the spit was considered and not built. Attica's wall at level 0 is a
41 px stub beside the acropolis and is left as it was.

## Cell size, stage 3: the view

The campaign grid went from 20 px to 10 px cells (`CGrid.cell_px()` 10, `CGrid.s()` 2). The view keeps its drawing choices
in map px (the picture the 20 px game drew) and draws what follows the rules (reach, fog and zone edges, the coast, where a
tap lands) from the finer grid, smoothly. This stage was view only (nothing under `campaign/` or `sim/` changed); what the rules did is in `campaign_rules.md`, "The switch to 10 px cells (stage 2, 2026-11-26)".

- **Scaled to keep their size in map px** (old, new): fleet tap snaps `SNAP_WATER` 5, `SNAP_LAND` 1.5, `SNAP_SHORE` 4 old cells,
  times `CGrid.s()` (10, 3, 8 cells); `LANE_END_CELLS` 3 old cells (60 px); the lane smoothing's port skip and clearance
  (`lane_curve`, `_curve_ok`: 60 px and 9 px, were 3 and 0.45 of a cell); `SHADE_BLUR` 2 samples to 4 and the slope gain
  times `s` (the relief shade's blur and strength per map px); the coast dressing's bucket search of 2 old cells (`range(-m(2), m(2) + 1)`);
  `landscape.gd` `BLUR` (2 old cells, times `s`), `TREES_PER_CELL` (per old cell: a cell gets 1 / `m2(1)`), the speck rates (same),
  the valley window (+-2 old cells) and its count threshold `m2(7)`, the ground grain and the tree clusters (hashed on old
  cells), the river reach (`river_dist` in old cells), the bare strip round roads, rivers and towns (whole old cells),
  the coast test (+-1 old cell); the fog blur (radius `s` cells, the same softness in px); the landing / boarding squares
  (the old cell's size, one per old cell's block of cells, at the block's centre); hill hatches (old size, one per block);
  roads (cell points thinned to the old spacing before the waver and the curve); the blockade ring and radius
  (`CGrid.m(BLOCKADE_CELLS)`: the view compared the raw number with `cheb`), the "In the harbour" list (`m(PORT_CELLS)`),
  the ferry stage offset, the story rings.
- **Left finer, drawn smoothly**: the outlines of reach, rings, the fog's zone and the unions (`MapView.outline`): the cells'
  edge midpoints, then a pre-smoothing that adds the spread a 20 px cell's segments had (one 1-2-1 pass and one 1-1 pass at
  `s` 2: `_presmooth`), then the two Chaikin rounds as before, so the rounding radius is the same in px and the line is the
  10 px truth. The lane smoothing falls back through smaller radii and the route thinned to the old spacing
  before the cells' own line. A lane's port skip is three old cells (60 px) but at most a quarter of the lane's chord
  (`MapView._lane_skip`, read by `_curve_ok` too): the lane San Juan - San German has its ports 98 px apart, so the whole curve
  had gone unchecked and ran straight over the west end of Puerto Rico (the lane's cells do not change).
- **Texts keep the player's unit, the old cell** (about 20 px): movement points are shown divided by `s`; "Out of movement
  after N cells" and "Out of sailing after N cells" count old cells (a part of one counts as one: `RoutePreview._old_cells`); "within N cells of its
  harbour", "Canoes keep within N cells" and the story's "within 3 cells" show the data's old-cell numbers (they are what
  `CGrid.m` multiplies). No new word.
- **The view mirrors the contact disc (2026-11-26).** Every test in `game/campaign/` that mirrors a "next to" rule calls
  `CGrid.touch` (or `touch_cells`), as the rules do: the merge and join taps and their toasts, `merge_why`, the merge marks
  (an army touching a cell the march reaches: `touch_cells`), an army at a town (the recruit and retrain rings, `siege_of`, the
  city card's armies list, the withdraw test, the autoplay), the Join action between fleets, `join_fleet`, and `_own_fleet_beside`
  (landing beside a fleet, as `CFleet.landing_cell`). The view draws no ring of an enemy's zone; the march is planned by the
  rules (`held_zones`). Left: reaches above 1 (`PORT_CELLS`, blockade radii, `m(6)` in the tutorial), `map_overlay` army grouping
  (`< CGrid.s()`, drawing), nearest-army sorts, and the autoplay's "fleet already within a cell of the aim" (movement).
  Proof: `tests/touch_view_test.gd` (a window). Open: the wider merge reach has not been looked at on the map by eye; a docked
  fleet's marker can sit on the garrison's banners where town plans are off; two tap rows snap far (an island or lagoon in Rome, one
  West place).
- Proof tools: `tests/cell_reach_shots.gd` (`--tag=scenesX` takes eight scenes by map position; `--only=`, `--wait=`),
  `tests/cell_tap_table.gd` (taps along the coasts of each pack).

- **Selection time, stage 3b (2026-11-26).** Selecting a fleet or an army cost 2 to 4 times what it did at 20 px (West fleet 88 ms
  to 322 ms). Profiled (`tests/hv_profile.gd`, same scenes as `cell_reach_shots`; ZProf keys `p_*`): most of it was the rules'
  `CFleet.reach` (it follows the cells reached, about 4 times the cells), the view's own part was the outlines (`MapView.outline`:
  a pass over every cell of the grid, a Dictionary of edges, 3 outlines per fleet), the masks built with a loop over the whole
  reach, the triangulation (the fill is checked once at set time and again at every draw) and, at draw, the lines' tessellation of
  twice the points. Done in the view, the picture the same to a quarter px: `outline` finds the runs of cells with the array's own
  searches (`find`) and makes edges only along the outline's rim (a vertex's two possible edges take fixed slots, so loops come out
  as before: checked on 60 random masks against the old code, equal to the point), masks are made by `MapView.mask_turns`
  (searches by value, not a loop over the grid), the outline's last Chaikin round keeps only the points at 3/4 of each segment
  (`_smooth_late`: the old spacing of 5 px, a quarter of the points of 10 px cells), the fleet's fill is triangulated once
  (`_sea_reach_idx`, `OvBatch.draw_triangulated`). Select plus refresh in ms (20 px / 10 px before / 10 px after, measured at 3b;
  the view's own part after in brackets): West fleet 84 / 322 / 258 (37; 30 at 20 px), Rome fleet 27 / 105 / 78 (16; 16), West army
  5 / 37 / 4, Rome army 5 / 24 / 8. The first redraw after a fleet is selected: reach part 270 ms to 117 (107 at 20 px). What was
  left at 3b was the rules' `CFleet.reach` (216 ms West and 61 ms Rome at 10 px); stage 2s made it about 60 and 18 ms
  (`campaign_rules.md`, "Speed on the fine grid"), so a fleet selection is now faster than these 3b figures, which were not
  measured again. An army's reach fill is still triangulated at every draw.
- **Warm-up while the map is idle.** The campaign screen calls `CAI.warm_next()` once a frame (`_warm_tick`) when nothing is
  going on: a map loaded, no dialog, battle, replay or resolving turn (also online: `online._resolving`), no touch, button, drag
  or camera move, and `WARM_IDLE_MS` (400 ms) since the last input or camera move. It stops when the call returns false and starts
  again for another campaign or pack. The first End turn on West took 556 ms cold and 296 ms warmed (Rome 467 / 181), measured at
  3b. Since stage 2s every build step of the grid, the sea tables and the water steps is a slice of about 8 ms (West 173 steps,
  Rome 105), so the first water field no longer hitches the frame (it was 70 ms West, 45 ms Rome); the steps still above 16 ms are
  the sea lanes' (`campaign/clanes.gd`, up to 175 ms West), about five times that on a phone, not yet split.

## The towns pass, piece 12: the forts of the West's nations (as built, 2026-11-26, view only)

A West fort on the chart is not a piece. The plan stands a star trace for it (`TownPlan._star`: the battle's "fuerza"
trace as a ring of ramparts, `TownRing` kind "star"), keeps the fort piece under it for the ground it takes (the plan's
`hidden` positions) and does not draw it; a flag stood on the empty parade. Every harbour fort is a star, and every
citadel but Port Royal's, which has no room for one on its spit (`CITADEL_OK`). Until this piece the ramparts were
coquina in every nation's town. A nation's fort is now made of two things, and a third at Port Royal:

- **The ramparts in the founding nation's manner** (`TownRing.LOOK_STAR`, laid over the "star" spec by `spec_of` as `LOOK`
  is over a stone curtain's: the thickness and the heights stay the kind's, so the footprint, the cast shadow and the
  trace do not change). English (manner 4): dark brick in close courses under a stone coping and a stone walk. French
  (5): pale stone in large courses over a dark footing. Dutch (6): an earth rampart under grass over a brick foot, a
  white band where the brick ends (`band`, `band_h`), the inside of the rampart plain grass (`inner_plain`). A town of
  no nation's founding keeps the coquina star. The town curtains (`stone`, `bast`) are not changed by a nation's manner.
- **A keep on the parade, the flag on it.** `TownPlan.star_draw` says what the layer draws of a piece standing at a
  star's centre: "star_keep" for the fort piece (exchanged by `skin()` for the founding nation's), nothing for the flag
  item. A keep is round or eight sided, because the star turns to face the town and a piece has one facing: a round
  tower stands true any way. `star_keep` (the Spanish towns and every other): the tower of the Fuerza at Havana, a
  round coquina tower with a cordon and merlons, a bell lantern under a tiled dome, the weathervane on it. `en_keep`: a
  round tower of dark brick with two stone bands, a stone cap and battlements, a stair turret under a tiled cap.
  `fr_keep`: a round tower of pale stone with a gallery corbelled out at its head, a tall pepper-pot roof with a
  lucarne, the banner on its finial. `nl_keep`: an eight sided brick tower with white bands and white framed windows,
  the door in the owner's colour, a white balustrade, a smaller stage, an open lantern and a pear shaped lead cap with
  a gilt cock. A keep's foot is inside a 3 m radius (the small star's parade is 8 m across).
- **`en_fort`**, the plan's "fort" where it is drawn as a piece (Port Royal at city level): a square redoubt of dark
  brick with a round bastion at each corner, stone copings, merlons, a gun on each platform, the gate under the arms
  and a round tower in the middle.

Five pieces, one facing each (5 sprites an atlas; the atlases are 2048 x 2752 and 2048 x 960). `TownPlan.SKIN` 4 gains
`fort` and `star_keep`, 5 and 6 gain `star_keep`. The plan, the plots, the footprints (`CTown.PD`), the painted shadows
and the taps go by the plan's names and do not change; nothing under `sim/` or `campaign/` is touched.

How it went. The first version of this piece was six whole forts as sprites (a citadel and a harbour fort for each
nation: arrowhead bastions, a gate pavilion, a post mill on a Dutch bastion). The in-game pictures showed none of them,
and only then was `_star` read: the star stands for the fort piece everywhere but at Port Royal. Five of the six were
dropped (the block is kept outside the repo, `~/.cache/sc_city/src/old/`). The probe of the same day that listed "where
the nations' forts show" had counted the plan's items and not its `hidden` list.

`tests/town_skin_test.gd` (6 manners, 1,290 sprite lookups): the English fort piece and each nation's keep resolve to
their own sprite in both atlases; `star_draw` puts the keep for the fort piece and drops the flag; a keep's sprite is
under 9 m wide and over 12 m high; in every West plan (each town at levels 0 to 2 and walls 1 to 3: 282 stars) one fort
piece and one flag stand at each star's centre and nothing else; a nation's look changes a star's colours and neither
its thickness, its heights nor the box it is drawn in, and changes no town curtain. Pictures of ten towns at city level
(Belize, Sevilla la Nueva, Port Royal, Nouvelle-Orleans, Leogane, Cumana, Port of Spain, Santa Marta, Maracaibo,
Trujillo).

Open: the town curtains, their towers, gates and bastions are the Spanish set in every nation's town; a keep casts no
painted shadow; the parade's ground is the same in every manner; a harbour fort's star (0.74 of the trace) holds the
same keep as the citadel's; the market, the tavern and the shed by the slipway are the Spanish set; the havens have one
manner.

## The mini map reads only a state of the loaded pack (as built, 2026-11-26, view only)
After a switch of map pack the map overlay holds the other pack's state for a frame. The mini map checks `MiniMap._state_fits` (the state's "regions" array has CData.region_count() entries) before it reads anything by region index: `_owner_sig` returns an empty signature, `_update_texture` and `refresh_marks` return early, so it draws nothing new until the state is the loaded pack's.

## Banners and ships on their own element (as built, 2026-11-27, view only)

The marks' places were laid on a straight stack or row from the state alone and never looked at the ground. A garrison of three at Havana put its third banner in the harbour; a row of three armies on a coast cell put an end banner in the sea; Rhegium's first banner stood in the strait; a second docked fleet could stand on the quay. The rule now (all in map px, from the state alone, so a foot never depends on the zoom or the screen; `tests/slot_land_test.gd`, `tests/army_pin_test.gd`):

- A foot on land is `CGrid.passable(cell_of_point(foot))`; on water the cell is on the grid and `CGrid.region(cell) == -1`.
- A town's stack (`MapOverlay.stack_feet(first, n)`), slots (col, row) in units of (SLOT_X, SLOT_Y):
  0. The first place p0 is `first` if on land; else `land_near(first)`: for d in 6, 12 ... 42 px, the directions up, up-right, up-left, right, left, down-right, down-left, down, the first point on land; none: `first`.
  1. Slot (0,0) = p0. Each next banner takes the first slot of the list that is not taken, is on land and touches a taken slot (|dcol| <= 1, |drow| <= 1) with the straight line between the two feet on land (`line_on_land`, a sample every 6 px, ends excluded; tier 1); if no slot fits, the list is searched again in tier 2: the slot must be on the first banner's landmass (`land_id_at`), no line needed; so a stack never jumps a strait and a jagged coast does not drop banners in the sea; after each banner the search starts at the top again, so the stack is one clump. The list: column 0 down (0,1) .. (0,n-1); column -1 and -2 (rows 0 to 3); (1,1) (1,2) (1,3); column -3; (1,0), the slot on the town's model, late; column +2; the row above (-1,-1) (0,-1) (-2,-1) (1,-1), last because it covers the town's name.
  2. No slot fits: the banner takes the next slot down column 0 below the lowest taken one, on land or not (the fall-back; the test counts it).
  An inland town (the column down wholly on land) is the straight column from `first`, for every n.
- A row of free armies or besiegers (`row_feet`, after `_ring_nudge` chose the group's point): straight if every foot is on land; else shifted along x by +0.5, -0.5, +1, -1 ... slots (up to n), the first shift with every foot on land; else a column down, then up; else as before.
- Fleets: docked, the first n of `spot + (side * j * 0.8 slot, 0)`, j = 0 .. 11, that are on water; sharing a sea cell, the row if on water, else the same shifts with the water test; else as before.
- The room a group takes (`placed`) is the box of the feet chosen (`feet_rect`). Everything that reads the feet goes through `army_feet` / `fleet_feet`; the figures follow them.
- With town plans off a fleet in a harbour or dock cell whose foot is within 30 px of a banner foot of the town's stack moves along x in steps of half a fleet slot, on water only, at most 6, until 30 px clear (`clear_of_banners`).
- The selected army's reach fill is triangulated once in `MapView.set_reach` (`fill_mesh`) and drawn with `draw_mesh`.

Tests: tests/slot_land_test.gd: every banner after the first touches an earlier one; stacks with a banner off land (printed with the towns, not above the second pass's 24 a pack: now 1 and 2: the fall-backs of Port of Spain n4 and Bruttium n3, n4); no banner on land on another landmass than the first's; Bruttium n = 2 on land; the towns whose first place moved (offset at most 43 px, on land); no banner at (1,0) while an earlier slot of the list fitted; Havana with 4, plans on and off, on land within 2 slots in x; inland towns equal to the old column for n = 1 to 6.

Open: a small land with no slot across land (Rhegium's toe with 3 or more, Port of Spain n4) puts the fall-back column in the sea; a coast cell's banner place can be in the sea (rows); the fog markers keep the straight row; fleets in narrow straits.

## A town's name keeps clear of the marks

A town's name is drawn above its model (`name_places`). Banners, fleet markers, besiegers and armies in the open stood over names. Every mark the overlay draws is a box with an owner (`marks_all`: `banner_box`, one box per army; `ship_boxes`, two per fleet, the ship's body and its count roundel, the gap between them is free; at the cached `_positions()` / `_fleet_positions()`; owner = the town an army stands inside, or whose harbour or dock cell a fleet lies in, else -1). For each name, in the order of the towns:

0. The normal place, if its box grown by 2 px meets no mark.
1. If it meets a mark of its own town: straight up, above the highest mark it meets (own or another's), at most two moves and 90 px at every zoom, taken if clear of every mark and of the names placed.
2. Else below its town: the top of the text 4 px under the town's model (`Minis.model_rect`) or symbol circle (`_town_floor`); if that meets a mark, 4 px under the lowest mark it meets, at most two moves and 90 px below the model; taken if clear of every mark and of the names placed. A name that meets only another town's mark comes here directly.
3. Else the normal place; the old dodge between names runs after each step.

`MapOverlay.names_clear = false` gives the old placement (tests, pictures). No mark moves; size, font, colour and zoom rules of the names are unchanged; a name is not a tap target.

## A town's banners and name keep off a neighbouring town

(As built, 2026-11-27, view only: `game/campaign/map_overlay.gd`. Three passes, each judged by before / after pictures: the first built the banners' rule; the second let a name keep off another town's symbol, painted models included, which moved Roma and Larissa for nothing; the third keeps the names off marker dots only. Carthage with three armies, the case first named for the banners' rule, was measured and is not a fault: its third banner stands 40.7 px from Hadrumetum.)

Banners: stack_feet gets avoid, the other towns' marks in map px (model centre and first banner's foot). A slot whose foot is within AVOID_R (34) of one is skipped in tiers 1 and 2; tier 3, after them, is the old tier 2; then the fall-back column. The first place never moves; an empty list gives the old places; rows in the open and of besiegers are not covered.

Names: symbol_boxes() lists the marker circle of each town drawn as a marker; a painted model gives no box, because its rectangle is far larger than the painting (Etruria 122 x 102 px, Macedonia 108 x 154 px: their bottom 2 px met the normal places of Roma and Larissa, which rule 1 could not rise above within 90 px, so rule 2 put the names below their towns with nothing visible covering them). name_clear(..., syms) gets the dots of the other towns: a name that meets one at its normal place and no banner or ship of another town goes to rule 1 (straight up, two moves, at most 90 px), then rule 2, then rule 3; in every rule clear means clear of banners, ships, other towns' marker dots and the names placed. A town's own dot is never tested. MapOverlay.neighbour_rule (static, default true) false restores main's behaviour for both rules (pictures: slot_shots --old). The headless count test has no town plans, so it sees no name lifted over a painted town; the pictures and slot_shots --why are the evidence.

Tests: slot_land_test (stacks with a banner within 34 px of a neighbour West 6 -> 0 of 116, Rome 17 -> 0 of 96; off-land and fall-back counts unchanged), name_clear_test (zooms 0.85 and 2.0 added, a header note says it runs headless without town plans: every town is a marker and a name stands at its marker, so it does not see a name lifted over a painted town; at all five zooms covered names any / own / another's 1968 / 1840 / 128 off, 54 / 42 / 12 on; names on another town's marker dot 0 off and 0 on at every zoom; no name at rule 0 to 2 meets a marker dot; slot_land_test, name_clear_test, army_pin_test, touch_view_test, multiselect_test, mini_map_test headless PASS 6 of 6). The pictures and slot_shots --why are the evidence for Port Royal (rule 1, above Sevilla la Nueva's dot at both zooms), Roma and Larissa (rule 0, normal place, at both zooms).

Open: Port Royal's name stands directly under Sevilla la Nueva's at zoom 2.0; Carthage with three armies was measured and is not a fault (the third banner is 40.7 px from Hadrumetum, outside AVOID_R); row_feet (armies in the open) does not use the banner rule; at zoom 0.85 six Achaea states have a rule 0 name that the dodge between names pushes onto a mark (reported, not asserted, not checked against main).

## A fleet's plain tap on a port with an army on it

**An empty fleet's plain tap (as built, 2026-11-28).** A plain left tap (no mode armed) with one of our fleets selected, by case:
(a) an empty fleet, our port, no army on it: orders the dock (`fdock`), as before.
(b) an empty fleet, our port with an army on it: orders the dock (before: selected the army). Needs a town under the point, no cargo, not a flota, `CFleet.can_dock`; `_empty_dock_tap` in `_tap_fleets`.
(c) a fleet with troops aboard, our port: without an army the tap is the loaded fleet's landing or sail order (it docks only after the Dock button), with an army it selects the army; unchanged.
(d) any fleet, a tap on an army's banner that is not over a town: selects the army; unchanged.
(e) an empty fleet, a port it cannot dock at (not ours, no harbour, a flota) with an army on it: selects the army; unchanged (the blockade of an enemy port by a plain tap still needs no army on it).
The right-click and the armed Dock / Blockade modes order on a town whatever stands on it. The player gives up selecting a garrison by a tap on its port while an empty fleet is selected; he taps the fleet's own marker (or closes the panel) first.

## The founder of a town is not always its first holder (2026-11-30)

A West town is drawn in its founders' manner, whoever holds it. The founder was read as the faction whose row lists the region at the start. When Tierra Firme was merged into Spain, Santa Marta went to England, Maracaibo to France, Coro and La Guaira to the Dutch, so the rule would have given Spanish-founded towns English, French and Dutch houses. `TownPlan.SPANISH_FOUNDED` (view only) lists these four; `skin_of` leaves them the plan's own Spanish set. Seven towns are exchanged (Port Royal, Sevilla la Nueva, Belize, Leogane, Nouvelle-Orleans, Port of Spain, Cumana). A town that really changes founder in a later data change needs a line in that list or a founders' table in the data.
