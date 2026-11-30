# Art pipeline (sprites, battle kit, battle look, characters)

Moved verbatim from `docs/DESIGN.md` on 2026-10-22 (the docs split; index in `docs/DESIGN.md` and `docs/design/README.md`). Design sections first, then the "as built" sections in date order.

## 8. Art

**Faction crests** (view only, `game/faction_crest.gd`): painted crests for all 16 factions of both packs, FLUX.2 Klein 4B (Apache-2.0) editing our own drawn mark (the West emblems; a faction-colour shield for Rome, which has no drawn emblem) into a heraldic crest, picked by eye of four, flattened to gold / ink / the faction colour / bone, 256 px and 64 px files in `assets/ui/crests/<pack>/`. `Kit.faction_mark` returns the crest under the painted emblems setting (the 64 px file at 64 px and below) and the drawn emblem or swatch under drawn or when a file is missing. Army banners keep the drawn marks (they do not go through `faction_mark`; the crests are readable at 24 px by silhouette and colour but the drawn flags read better there). Route and prompts: `tools/menu_art/README.md`; sheet `docs/screenshots/crests.png`.

**Faction crests, as built 2026-11-26** (view only, nothing in `sim/` or `campaign/` moved, so the rules hash is unchanged). The flatten took one colour besides gold / ink / bone, the faction's map colour, and the Dutch crest (map colour teal, flag orange / white / blue) and the Miskito turtle (map colour purple, shell green) do not contain it: the flag blue fell to ink, the orange to gold, the turtle green to gold / ink (the committed Dutch crest had no orange or blue, the Miskito 2 % green). `tools/menu_art/crest_flatten.py` now takes one to three accents (comma list) and `tools/menu_art/crest_regen.py` holds, for every faction, the chosen Klein candidate (found again by silhouette: each committed crest matches one candidate's outline exactly) and its accents: the map colour where the crest is built on it (Rome's eight shields, England red, France blue, Itza jade, Tierra Firme orange), the flag's colours where it is not (Dutch orange e8731a + blue 21468b; Miskito green 5e9a3c; New Spain the Burgundy-cross red b3262b, which the crest had lost to ink: red 2 % -> 29 %). `crest_regen.py regen` rebuilds all 32 files from the candidate PNGs (no model, no service: PIL, numpy, scipy), `audit [DIR...]` prints each crest's colours (share of the crest, 2 % counts as present) and flags a missing expected colour. Result: Dutch orange 16 % / blue 23 %, Miskito green 37 %; every other crest keeps its colours (the 13 untouched factions differ only in median-filter tie-breaks of a few pixels). Miskito candidate 3 also has the drawn mark's lagoon-blue ring; not picked (it would change the design pick). Rome: the references are a plain gold-rimmed shield in the map colour, so the model painted a motif from the name alone; the proper fix is one drawn mark per Rome faction (eight, like the West's `faction_emblem.gd` ones, which Rome now has for banners) rendered with `render_refs.gd` and a Klein re-run of 8 x 4 candidates, then picked by eye (about 10 s a candidate).

- Placeholder top-down sprites, tinted per faction, until the game is proven fun.
- Per unit type: idle, walk, attack, die. One sprite sheet each.

Ground: a topographic-map look from one shader (see "Terrain height: as
built"): thin 2 m contours, soft hill shading from the upper left, a subtle
tint by height, the faint 50 m grid. Screenshots in `docs/screenshots/`.

Milestone 2 placeholder: one procedurally drawn atlas with nine top-down
greyscale sprites (sword and shield, spear, long pike, bow, javelins, horse
and rider, gun crew, bolt thrower, stone thrower; cells 6 x 2.5 m), tinted per side and state in the shader; each sprite has its own
quad size so pikes and horses are long. Still one MultiMesh draw call for all
soldiers, plus one for missiles in flight.

Soldier rendering has two paths with identical output (`game/soldier_layer.gd`,
`game/soldiers.gdshaderinc`, `game/projectiles.gdshaderinc`):

- **Texture (default, cheapest):** per tick the sim's int arrays are copied
  as raw bytes into an RGBA8 data texture (one texel per int32); the vertex
  shader fetches and decodes them per instance (texelFetch) and interpolates
  between ticks. About 0.23 ms a tick at 4,000 men natively.
- **CPU-fed (compatible fallback):** the same arrays are converted to floats
  and interleaved into the MultiMesh buffer, one bulk upload per tick
  (positions, previous positions, facing, state through the instance
  transform, read back as MODEL_MATRIX with `skip_vertex_transform`; sprite
  and side / selected / under fire in INSTANCE_CUSTOM, filled per unit run);
  missiles are re-uploaded only when one is fired or lands, and only the
  slots in use. No texture fetch, uniform array or int uniform in the vertex
  stage. About 0.5 ms a tick at 4,000 men natively.

Chrome on an Adreno 650 tablet (ANGLE on GLES) drew nothing from the texture
path (Firefox on the same tablet did). A battle's self-check renders only the
soldier layers around the biggest unit offscreen ~30 frames in (telemetry
`soldier_probe` with `drawn`, `men`, `path`); zero pixels with men alive on
the texture path switches to the CPU-fed path at once, probes again, and
remembers it in `user://settings.cfg [video] soldiers=cpu` for later
battles. The home menu's "Soldiers: auto / compatible" button sets the same
preference; `--soldiers=cpu|gpu` (or `?soldiers=` in the URL) forces a path
for testing and `--soldier-probe-fail` fakes a failing texture path.

Icons (2026-10-09, phase 1): every UI icon is drawn in code by
`game/ui_icons.gd` (80 icons, no asset files), one line style matching the
unit glyphs: round-capped strokes 0.16 of the half-size, the glyph filling
90% of its cell, one colour. An icon is a `VecIcon` (a Texture2D drawing
vector strokes through the RenderingServer), so it is crisp at any UI scale,
sits in a Button's `icon` and takes the button's icon colour per state
(Kit sets them to the text colour; disabled is an opaque grey). Size follows
the text (13 px text: 18 px icon, 15: 20, 17: 22). Kit helpers:
`icon_button(text, icon, ...)`, `set_icon`, `tint_icon`, `icon_label`,
`label_icon` (a content margin plus a draw hook: the label keeps its name,
text and wrapping) and `section(text, icon)`. Text stays beside the icon
everywhere except Undo, Deselect and Menu (bare, with tooltips). The top bar
reads faction, season icon + year, treasury, income; Deselect / Undo / End
turn are one bottom-right row. Gallery: `tests/icon_gallery.gd` writes
`docs/screenshots/icons.png`; before / after: `docs/screenshots/icons_*_phone_*.png`.

West icons (2026-10-21; owner: "Arrows and shield don't quite fit" the Caribbean): the West pack's unit rows
carry their own glyphs in `game/unit_icons.gd` (display only, the sim never reads "icon"): 23 musketeers (a
musket: thick stock, thin barrel, the cock, a ramrod), 24 rodeleros (a round targe with a boss, a sword behind
it), 25 cutlass men (a cutlass crossed with a boarding axe), 26 buccaneers (a plumed wide hat over a long fowling
piece), 27 lancers (horseshoe, a lance with a swallow-tailed pennon), 28 pistoleers (horseshoe, a flintlock
pistol), 29 culverins (a cannon on a wheeled carriage, muzzle up-left), 30 the fort gun (the same on a
parapet), 31 light guns (a short piece on a spoked wheel), 32 native warriors (a macana and a feathered arrow),
33 native bowmen (a short slanted bow, a fletched arrow), 34 the West general (a tricorne over crossed cutlasses;
`icon_of` maps the shared general row's 15 to 34 while `CData.pack` is "west"); pikemen keep 3. UI icons with a
bow, arrow, crested helmet, Roman shield, spear or ram have a "_w" twin in `game/ui_icons.gd` (`WEST_NAMES`:
cl_missile, range, fire, hold_fire, barracks, general, workshop, tr_siege, stance_default, cl_spear,
tr_anti_cav, tr_ap, tr_long_range, ammo); `UiIcons.resolve(name)` (used by `draw_rid` and the icon raster atlas)
picks it while the West pack is active. Movement arrows (move, merge, skirmish, bound, undo...) stay. The West's
buildings keep the Rome chain names (Barracks, Range, Stables, Workshop); only their icons change. Gallery:
`tests/icon_gallery.gd` also writes `docs/screenshots/icons_west.png` (glyphs at 16 / 24 / 48 px on both sides,
tier marks, the twins beside the Rome icons).

### Characters (as built)

The three Hunyuan characters (tools/hunyuan: the Captain, Captain Rook, Mercy
Teague) are wired in as view-only art, nothing in `campaign/` or `sim/`:

- **Busts as story portraits.** `game/bust_portrait.gd`: the 256 px
  `assets/portraits/NAME.png` fitted inside the code-drawn frame of
  `game/story_portrait.gd` (`StoryPortrait.draw_frame`, the character's colour),
  the same outer square as `make_control`, so no layout moves. `BUSTS` maps the
  story keys `captain`, `partner` (Captain Rook) and `mercy`; a `crop` rect per
  key is there for a bust that reads small (all full for now: head and
  shoulders already fill the frame at 36 px). Every other key keeps the
  code-drawn portrait or the badge. `StoryView.portrait()` and the choices'
  speaker pictures both go through `_face`. Portrait textures are imported
  with mipmaps and the control draws with mipmapped filtering.
- **Figures beside the banners.** `game/campaign/minis_layer.gd` (child
  `_figs`, no ship material, under the overlay): in a story campaign the lead
  human's faction gets the captain, the second human's Rook, the faction
  `CHARS["mercy"]` marks gets Mercy (the same faction as the captain in the
  Brethren story: a second slot, further left). The army: the one a hero
  character rides with, else the faction's largest on land; an army in a city
  stands beside its banner there too; carried on a fleet: none. The figure
  stands left of the banner, feet on the banner's base line, 58 px tall at
  marker scale 1 (scaled with `mk()`), the 48 px sprite below 0.6 and on
  Quality Low. Positions are the overlay's cached, fog-filtered banner
  positions (an army out of sight has none, last-seen markers get no figure);
  one `draw_texture_rect` per figure, redrawn only when the overlay's epoch,
  transform or zoom changes. No taps: `army_at` is unchanged. The masks (coat,
  sash) are not used yet.
- **Export.** `assets/characters/*` (the 4.7 MB glb meshes) is in every export
  preset's exclude filter; only the PNGs ship (about 0.25 MB imported).

### Sprite pipeline (step 1a, 2026-10-13)

Owner's direction: all art made by us from text, consistent across frames
and angles because it comes from 3D. `tools/sprites/` (README there):
`spec.json` describes units as parts lists over a shared rig; `build.py`
(Blender 5.2, headless, EEVEE on the GPU) builds each part as a chunky
low-poly mesh (bmesh boxes with bevels, spheres, cylinders, cones, a curved
scutum), rigidly parents it to a bone (no skinning), keyframes the actions
from pose functions shared by every humanoid (and one set for horses: a
rider's bones live in the horse's armature, prefix `r.`), and renders each
frame orthographic at 24 px per metre (`ATLAS_PX_PER_M`) in three passes:
**shade** (toon lighting in three flat bands with an ambient floor, a key
light fixed in camera space from the top left, a mild lighter-when-higher
term; faction parts white), **mask** (R primary, G secondary, B accent) and
**pattern** (the cloth check). `pack.py` (stdlib Python) hardens the alpha,
adds a 1 px dark outline, crops each action to its frames' union, packs one
shade + one mask sheet per unit (mask A = 255 - 128 x check, never 0) and
writes `assets/sprites/manifest.json` (frame rects, anchor = the man's
feet, fps, loop, palettes). Recolour: `rgb = shade x ((1 - r - g - b) +
r x mix(primary, pattern, check x pattern_k) + g x secondary + b x
accent)`.

Built: Heavy Swords (Roman: curved scutum with rim and boss, crested
helmet with neck guard, plated shoulders, gladius), Spearmen (hoplite:
round shield with rim and emblem, Corinthian helmet with a tall crest,
2.9 m spear), Shock Cavalry (horse with a saddle cloth and trim, rider
with crested helmet, round shield, 3.6 m lance). Actions: idle 1, walk 6
(leg and arm swing, shield bob, body bob), attack 4 (wind-up, twist and
thrust, recover), death 3 (falls on his back; the horse rolls on its
side). Palettes: Rome red / gold / bronze; Carthage white / Tyrian purple
/ silver; the Gauls green / ochre / iron with a blue check on cloaks and
saddle cloths. The same models render isometric: the Heavy Swords walk at
32 degrees elevation in 8 directions (`iso_heavy_swords_*`), so a bird's-eye
view is a camera change, not new art. Total output 184 KB; a full build
takes about 14 s. Preview: `tools/sprites/preview/preview.tscn` (1x, about
12 px a man, about 7 px a man, rotated blocks, iso). Wired into the battle
in step 1b (below).

### Sprite pipeline (step 1b, 2026-10-13)

The rendered sprites are in the battle. **Art fixes** first (owner's
notes on 1a): the horse is chunkier from above (broader barrel, chest and
rump, thicker neck and head, a larger muzzle and ears) and its legs splay
outward as they swing, so hooves show beside the barrel; the death no
longer rolls the horse onto its side (which read as a standing horse in
profile) but sinks it flat on its belly, legs splayed out both sides, neck
and head laid down on their side, the rider thrown clear. (1a built the
right legs on the left legs' bones, so they moved as one pair; fixed: the
gait is diagonal now.) Infantry heads and shields are a few % bigger to
read at 7 px a man. A fourth set, **Pikemen**, is the Spearmen with a
5.6 m sarissa and a smaller shield.

**Atlas.** `pack.py` packs every set's frames into one pair,
`assets/sprites/atlas_shade.png` and `atlas_mask.png` (1024 x 332; every
frame starts on a 4 px step with a 4 px gutter so mip levels up to 2 never
mix frames; imported lossless with mipmaps). It also generates
`game/sprite_atlas.gd` (the frame table, the palettes) and
`game/sprite_frames.gdshaderinc` (the same table as shader constants).
The table: per set and action (idle, walk, attack, death) frame 0's rect
(x0, y0, w, h) and (anchor x, anchor y, step, frames); frame k is at x0 + k
x step. The manifest keeps the same numbers for tools.

**Which set.** A display field on the unit rows, `sprite_set` (0 = the
procedural sprite, `sprite`): 1 Heavy Swords for the heavy and light
lines, 2 Spearmen for spear lines, 3 Pikemen for pike lines, 4 Shock
Cavalry for every horse row (cavalry, missile cavalry, generals). Archers,
javelins, slingers, camels, elephants, dogs, artillery crews and engines,
wagons and characters keep their procedural sprites until their own sets
are built (`tools/sprites/README.md`).

**Palettes per faction**, not per side: Rome, Carthage, Macedon (saffron,
crimson), Epirus (violet, cream), the Greek League (sky blue, white),
Syracuse (teal, gold), the Iberians (undyed white with a crimson check),
the Gauls. A campaign battle passes CBattle's `unit_faction` to the
battle; a unit without one takes its side's (the most common among its
side's units, else the faction whose roster alone has its units, else Rome
for side 0 and Carthage for side 1: scenarios and custom battles). The
side shows by the unit markers and the selection tint, not on the men.

**Shaders** (`game/soldiers.gdshaderinc`). An atlas man's action comes
from his state: dead, the death's last frame (the corpse layer); knocked
down, its middle frame; fighting, or his unit shooting while he stands,
attack; moving (more than 2 cm a tick) or routing (1.6 x faster), walk;
else idle. The frame comes from the view clock `now` (ticks, interpolated:
the soldier materials get it with `alpha`) plus a phase fract(index x
0.618), so a block does not step in lockstep; nothing is written to the
sim. A powder-weapon man (flag 32 gun) never plays attack frame 1, the
muzzle flash, unless his unit fired in the last 0.3 s (flag 16 fired, from
the overlay's shot tick; battle_sim.md "Firearms"): aiming and reloading
cycle frames 0, 2, 3 slowly.

**The muzzle flash is the man's own (2026-11-06, owner: "I want to verify the muzzle flash is only taking place when a soldier
fires").** The paragraph above lit the *unit*: flag 16 fired showed attack frame 1 on every man of a gun unit for 0.3 s after any
shot of it (a countermarch's front rank of 25 flashed all 100 men, a brace of pistols all 60, a man behind cover with them).
Measured (`tests/muzzle_flash_probe.gd`, both soldier paths, both views): the sim's shots that tick against the men the old flag
lit, musket 25 of 100 against 100, pistols 21 of 60 against 60. Now the soldier layer never sets flag 16 (the bit and the shader's
`fired` stay, always off: a gun man cycles frames 0, 2, 3); the flash is the overlay's, one per shot, started in `_tr_note` from
the missile's own start (`Overlay._flash_add`: a half metre ahead of the man who loosed it along the ball's flight, in the
oblique view at 1.1 m up with the tongue along the shot's screen direction), drawn by `GunSmoke.flash` after the smoke, aged by
real time: 0.12 s a musket or arquebus (0.34 m glow scale), 0.06 s a rider's pistol (0.22 m), none for a man without powder (bows,
slings, javelins: no gun row, no flash), a gun engine's or ship's flash stays the main puff's (0.09 s; the ring and dust puffs
and the men's bank puffs no longer carry one). The puff bank is as before (one puff a cell a second). Same pixels on the CPU
path (the flash is not in the soldier shader). `battle_screen_test` checks the flashes shown equal the sim's gun shots on every
fire tick and none a second later; bows make none.
Known: the sim records no per-man fired flag (the missile's start position stands for the man; a man leaning out of cover shoots
from his lean spot, which is where the flash shows); the pistol brace a melee man fires at contact is a sim effect with no missile,
so it has no flash; the old frame-1 recoil pose is gone with it.

The texture path reads the table from a uniform array (`frame_tab`),
the unit's set, palette and shooting from its flags (bits 12-15, 16-19,
3); the CPU-fed path from constants (an if chain, as `sprite_rect`), with
INSTANCE_CUSTOM.z = set + 16 x palette and .w = the instance's index. The
fragment stage recolours by the mask from a 4 x 8 palette texture with the
1a formula and folds the state tints (routing, knocked down, under fire,
selected, corpse) into one multiply-add. Still one MultiMesh draw call per
soldier layer; the probe is unchanged. Rendering only the soldiers of one
frame offscreen on both paths gives identical pixels (sub-pixel edge
differences far from the origin predate the atlas). Frame time at 4,000
men is unchanged within noise on this desktop; Graphics Low keeps the
animation (holding it measured no cheaper).

**Men turn to their march (2026-10-22, owner: "it looks like the units just
enable a walking motion and then slide to the area as a group"; view only).**
The drawn heading is no longer always the sim's facing. `SoldierLayer.
_update_yaw` (once a tick, from the sim's arrays; nothing is written back)
keeps per man a drawn yaw. A formed man is *large-moving* when he moved at
least 0.6 m over the last 0.5 s (a ring of 6 position snapshots) and either
his unit has an order (a move the sim does not snap: more than 12 m from the
anchor, an attack advance) or his place in the formation is 8 m or more
away (a big re-form). A large-moving man is drawn along his own movement;
anyone else at the sim's facing. The drawn yaw chases that target at most 34
angle units (1024 a turn) a tick, 120 degrees a second, so a unit whose sim
facing flips (the sim turns a marching unit at once, then to its final facing
at the last stretch) wheels visibly instead of snapping, and men return to
the unit's facing smoothly on arrival. Only men still off the sim's facing
cost anything: a unit with no order, settled, not turning and with no man
overridden is skipped (a 4,000-man march costs about a millisecond a tick).
Passing it to the shaders needs no new data: the state word (texture block 5,
CPU `[1].y`) is `state + 16 x hd`, hd 0 = the sim's facing, else yaw (10
bits) and this tick's step (7 bits), interpolated like the positions (yaw -
step x (1 - alpha)). **Short re-forms** (dressing the line, the snaps of 12 m
or less, the last metres to a place) keep the facing and the shader picks
the gait from his velocity against his heading: forward as before; a side
step plays the **sidestep** action and a back step the **backstep** action
(2026-10-22, below). Both shader variants share the
code (`soldiers.gdshaderinc`); texture and CPU paths draw identical pixels
(`tests/soldier_facing_test.gd`, 0 px differ on a marching column and a
dressing line). Frame time, 1080p vsync off, mean over 8 s from tick 600
(old / new, two runs): bench_2000 texture 3.06 / 3.13, 3.03 / 3.04 ms, CPU
3.19 / 3.20, 3.00 / 3.05; bench_4000_city texture 5.33 / 5.54, 5.46 / 5.55,
CPU 5.57 / 5.47, 5.57 / 5.60: within noise.

**Side and back step frames (2026-10-22, view only plus the sprite tables).** The
walk-cycle stand-ins for a re-form are replaced by two real action rows on
the three humanoid foot sets (heavy swords, spearmen, pikemen; the cavalry,
elephants, camels, missile and West sets keep the walk, and a horse does not
side-step). `spec.json` `actions` gains `sidestep` and `backstep` (6 frames,
8 fps, loop) with a `units` list; `build.py` renders them for those units
only (`humanoid_pose`: sidestep = the legs open and close along y with a
small sway and the guard held to the front, rendered as a step to the man's
left; backstep = short steps backwards, shield tucked, the weapon forearm
raised so the blade foreshortens from above), timeline 41-46 and 51-56, same
scale, light and ink. `pack.py` packs them (atlas 1024 x 1804 -> 1024 x
2016, PNG 907 -> 949 KB) and points the other sets' rows at their walk, so
the frame table is 6 actions a set (`((set - 1) * 6 + action) * 2`, new
`ACTIONS` constant in `sprite_frames.gdshaderinc`). The shader (`atlas_frame`)
takes the new action for a formed man whose velocity is against his heading
(along it less than half his speed: sideways -> sidestep, mirrored in the
quad (lp.y negated) for a step to his right; backwards -> backstep) when his
set's row differs from its walk row, else the old slower / reversed walk;
the march is unchanged. Both paths share the code. `SoldierLayer.step_action`
mirrors the choice for `tests/soldier_facing_test.gd` (lateral, mirrored
lateral, backward, march, turned heading; a heavy swords line mid-shuffle
and mid back step on both paths, 0 px differ). The mirror swaps his weapon
hand for a right step (a top-down man at 12 px; accepted). Frame time, 1080p
vsync off, mean over 8 s from tick 600 (HEAD / now, two runs): bench_2000
texture 2.88 / 2.86, 2.82 / 2.83 ms, CPU 2.88 / 2.76, 2.79 / 2.79;
bench_4000_city texture 5.19 / 5.27, 5.26 / 5.32, CPU 5.00 / 5.01, 5.02 /
5.24: within 0.25 ms.

**Missile sets (step 1c, 2026-10-13).** Four more sets on the shared
humanoid rig, each with a pose variant (spec `pose`) replacing the shared
attack: 5 **Archers** (cloth tunic, coloured cap, quiver, bow in the off
hand; attack = draw, full draw, release, recover; the string is a V to the
drawing hand and the arrow is aimed at the bow, both re-aimed per frame by
build.py "cord" parts), 6 **Javelinmen** (leather cap with a band, small
round shield, two javelins in the off hand and one in the throwing hand;
attack = wind-up behind the head, step, release (the javelin vanishes),
follow-through), 7 **Slingers** (the javelin body without shield or
javelins; cord and pouch on a new `weapon.R` bone that whirls overhead for
the shot; a stone bag), 8 **Gastraphetes** (the archer body behind a stocked
belly-bow held in both hands; a lean and a kick). `sprite_set` 5-8 sit on
the archer, javelin, slinger and gastraphetes base rows (tiers, Cretans and
faction rows inherit); camel archers, hero rows, dogs and engines stay
procedural. Testing aid: `--factions=syracuse,carthage` sets the two sides'
palettes in a sandbox battle.

**Beasts, engines and wagons (step 1d, 2026-10-13).** Seven more sets and
three props. 9 **War Elephant** (a rig of its own: barrel body, thick legs,
a three-bone trunk curled forward, flapping ears, tusks; a faction
caparison and bronze frontlet, a howdah with shields hung on its sides, a
driver on the neck and two javelin men standing in the howdah; build.py
units may carry several `riders`, each with its own pose (`stand`,
`fall: roll`); walk = a slow lateral amble with ear flap, trunk and tail
sway; attack = trunk up and across, then the head down for the tusk gore
with a lunge, the crew throwing; death = the whole beast, head and trunk
included, rolls onto its side, legs out, the crew rolled off with the
howdah; amok reuses the walk at the routing rate), 10 **Camel** and 11
**Camel Archer** (the horse's animation on a camel rig: hump, long neck;
turbaned rider with sword and shield, or the archers' rider with the
archer pose), 12 **Engine Crew** (the javelin body without weapons; attack
= cranking the winch; on every battery, tower engine and wagon crew row),
and three **engine sets** on a new display field `engine_set`: 13 Bolt
Thrower (tripod, stock and slide, two springs with bronze washers, arms, a
V string to the claw, a faction plate; also the tower bolt thrower), 14
Stone Thrower (onager: wheeled frame, skein, one arm with sling and stone,
padded faction buffer, spoked winch; also the tower onager), 15 Scorpion
(the bolt thrower at 60 %, carried shoulder high on two poles, legs
folded, while it moves). Engines: walk = packed / carried; wrecked = the
death's last frame (toppled, an arm snapped, scorched); the **firing cycle
follows the sim**: the view gives each working engine of a shooting unit
a state 9-12 from its `e_reload` (0 loaded, 1 just shot, 2 / 3 winding),
so the release frame shows on the tick the bolt or stone leaves (view
state only, read from the sim). An abandoned engine is a state of its own
(8: idle frame, darkened, on the corpse layer) instead of drawing as a
wreck. Texture path: flags bits 20-23 = engine set; CPU path: the engines'
runs carry engine set + 16 x palette in INSTANCE_CUSTOM.z; the procedural
engine sprite stays the fallback (engine_set 0). **Props** (`atlas.props`:
hand cart, wagon, draught horse; fixed colours, no faction mask) are
packed in the same atlas but drawn by `game/overlay.gd` from the shade
sheet (a child node with mipmaps under the overlay's lines; `PROPS` in
sprite_atlas.gd): the cart or the wagon (walk frames while it moves, the
wreck), its horses ahead (a dead horse lies, the death's last frame); the
stock bar stays. The atlas is 1024 x 1184 (15 sets + 3 props): the 4-bit
set fields are full, so a further set needs a wider field (palette and set
share bits 12-19). Still procedural: dogs, characters, and the siege
equipment drawn in overlay.gd (ladders, ram, siege tower, mantlets: the
next step, as props like the wagon).

### Battle kit walls, towers and gates (as built, Level 1 phase 1, 2026-10-14)

Look: variant A (grounded painterly) by the user's choice; B (tabletop diorama) stays an option
for a later `[video] battle_look` setting, so `game/battlekit.gdshader` keeps `rim`, `outline`,
`sat`, `contrast`, `amb`, `key` as uniforms (A is the default; B's values are in the shader header).

The settlement's walls, towers and gates on the battle map are Blender kit pieces
(`tools/battlekit/build.py`: `wall_<t>_<pp>` for the sim's five (thickness, parapet) pairs, `pal_<t>`,
`tower_round` / `tower_sq` / `tower_timber`, `gate_c|o|b`, `pgate_c|o|b`; `bastion` is packed but unused:
the map generator has no star trace yet). `tools/battlekit/pack.py` crops and packs them into
`assets/battlekit/atlas_albedo.png` + `atlas_nrm.png` (8 px/m; normal xy, height, mask class) and
the 4 px/m pre-lit `atlas_low.png`, and writes `game/battlekit_atlas.gd` (anchors, rects).
`game/battlekit.gd` (child of `CityLayer`) turns `sim.map_info["city"]` into instances: walls tiled
along each polygon edge (x scaled to the edge, the variant picked so the walkway sits where men stand),
a gate piece over the wall at each gate (state from `sim.g_state`, a flash while struck), towers
from the sim's tower list (the gate towers are in it). High: one MultiMesh and `battlekit.gdshader`
(NW key, normal turned by the instance angle, culture palette by the mask class: Latin, Greek, Punic,
Celtic, Spanish colonial, native). Low / CPU path: the same instances through `draw_texture_rect_region`
from the pre-lit atlas, no shader, no shadow layer. `game/battlekit_shadow.gd` bakes a cast shadow + AO
from the pieces' heights (0.5 m grid, one multiplied sprite), re-baking only the window round a gate
that breaks. Since 2026-10-20 the walls are not tiled pieces but one mitred strip mesh per ring (`BattleKit._wall_ring`: a quad per stretch from the repeating `assets/battlekit/strips/ws_<t>_<pp>` / `ps_<t>` texture, outer and inner edges meeting the neighbouring stretch's at the mitre, bevelled beyond 2.5 thicknesses), drawn between the houses and the gates / towers. Stairs and banners are drawn above the kit (`CityDraw.draw_over`); the campaign's city
preview keeps the old polygon drawing (`draw_static` without `kit`). Testing aids: `--no-kit` (old
look), `--no-kit-shadow`, `--kit-culture=N`, `--city-info`. The crenellated round tower is the
default; the roofed round tower (read as a ball at game scale) is not used. View only.

### Battle look: diorama default, kit houses / trees / rocks, splatted ground (as built, Level 1 phases 2-6, 2026-10-14)

`[video] battle_look = diorama | painterly` in user://settings.cfg (default **diorama**; `--battle-look=` for
a session; a "Battle look" button on the settings row in `game/main.gd`; read at battle start; `game/battle_look.gd`
holds the values: diorama amb 0.50, key 0.88, rim 0.22, outline 0.55, sat 1.22, contrast 1.12; painterly 0.66 /
0.55 / 0.05 / 0.24 / 0.86 / 1.04). All view only.

- **Houses and props** (`battlekit.gd` `_build_houses`): every `lay["buildings"]` footprint (rect, quad or round) gets a
  kit piece scaled and turned to it (long axis along the footprint's long side, a hash flips it 180 degrees): gable /
  hip / L / long houses by aspect and size, `hut_round` / `hut_thatch` for round shapes and Celtic / native styles,
  `temple` (Latin, Greek, Punic) / `church` (Spanish colonial) / `longhouse` for the shrine, `longhouse` for
  barracks, stables, range, a gable_l workshop, a grid of `stall` over a market; a `well` over the agora's fountain and
  four stalls at its corners. Culture palettes through the mask classes (`i_cul` per instance; `--kit-culture=N`
  forces one). The old polygon houses are no longer drawn on the battle map (`draw_static` with `kit`).
- **Streets** (`city_streets.gd`, under the kit): one 0.5 m texture painted from the sim's own `lay["streets"]` segments (gate to plaza, main streets, lanes; width from the segment) and the agora square, plus the lanes between blocks (free ground within 3 m of any footprint); cobbles with a curb for Latin / Greek / Punic / colonial towns, packed dirt for Celtic / native. Houses are chosen by footprint aspect (hip, gable s / m / l, longhouse) so nothing is squashed; markets are filled with scaled stalls. build.py's `house()` bug (ridge along y swapped the roof against the walls) avoided by making the long side x. Hill shade is softer in the diorama look (no dark band).
- **Rocks and cliffs**: a second `BattleKit` (`setup_land`) under `land_layer.gd`: one rock piece per boulder
  (a / b / c by radius), cliff pieces laid along each cliff's brow every 6.5 m, the piece's lower side to the downhill
  normal. `--no-kit` keeps the drawn ones.
- **Trees** (`tree_layer.gd`, `trees_kit.gdshader`): the woods and orchards keep their positions, clustering, fading over
  men and occupancy texture; each instance is now a kit tree (broadleaf a / b / c, pine a / b, bush, palm a / b)
  by kind and shade, lit by the normal atlas, tinted toward the palette's tree colours, its cast shadow sampled from
  its own silhouette shifted south-east; palms replace broadleaf / pine / olive when `CData.pack == "west"` (or
  `--tropic`). The ground cover under the men (tufts, reeds) keeps the old glyph shader.
- **Shadow and AO**: houses, towers, walls, gates, rocks and cliffs are instances of the same `BattleKit`, so
  `battlekit_shadow.gd` bakes them all (0.5 m cells in a settlement, 1 m for the land kit via `shadow_cell`).
  Trees do not enter the bake (40,000 would be too slow): the tree shader draws its own shadow.
- **Splatted ground** (`terrain.gdshader`, `terrain_layer.gd` `_splat`, `tools/battlekit/pack_ground.py`): six 256 px
  tiles in `assets/battlekit/ground/` (grass, dry, dirt, rock, sand, plough; 64 m a tile, mipmaps made at load): grass
  or dry grass modulates the palette colour; dirt for settlement ground, streets and plazas; plough on fields; rock where
  the existing slope / height rule says; sand on wet ground; contours and the 50 m grid fade back. At most 2-4 tiles per
  pixel. Graphics Low: no tiles (the flat ground as before).
- **Board** (`board_layer.gd`, diorama only): a wooden table 900 m beyond the field and a 4 m bevelled board edge
  lit from the north-west with a soft shadow; **light depth of field** (`battle_dof.gd`, High only, diorama only): the
  outer part of the screen blurred a little, under the HUD. `--no-board`, `--no-dof`, `--no-splat`, `--no-kit` test
  switches.
- **Low / CPU path**: houses, rocks and cliffs draw from the pre-lit `atlas_low.png` (roof palette tint by modulate), the
  trees from the same low atlas in `trees_kit.gdshader` (no normals, own shadow), no baked shadow, no splat, no DoF.
- Atlas now 1024 x 1024 with 47 pieces (`pack.py`; frames rendered with `build.py --ppm 8`): about 4 + 4 MB albedo /
  normal, 1 MB low, ground tiles about 2 MB with mipmaps.

### Battle look: relief, cliff faces, fields, Punic roofs, board (as built, 2026-10-14, second pass)

- **Ground relief** (`terrain_layer.gd`, `terrain.gdshader`): the dark ring round hills was the valley darkening
  (ground lower than the 24 m round it, so every hill foot got a band, plus the grade darkening): it is off in the
  diorama look (`valley_max` 0, 0.07 painterly). The hill shade is a clearer NW hillshade from the 2 m height field
  (diorama relief exaggeration 5.5, shade 0.95; painterly 4.2 / 0.8, softer and realistic); shaded slopes darken
  less than lit ones brighten. Diorama only (`terrace` uniform): stepped height bands on the 2 m contour lattice (a
  band's own elevation tint, a touch lighter each step, a lit or shaded riser at each edge by the hill shade),
  and a slope tone (steep grass turns to earth before it turns to rock). Bands fade where they crowd (zoomed out).
- **Cliffs** (`land_layer.gd`): one continuous face along the cliff polyline, corner-cut (Chaikin x2) so curves stay
  curved: lit brow line, rock tile (the ground `rock.png`) mapped along the length, darker toward the foot, strata
  courses, ribs, a talus gradient with fallen stones, soft drop shadow; drawn with `draw_primitive` quads (no
  triangulation). Rocks stay kit pieces; `battlekit.gd` `setup_land` no longer places `cliff_m`. `--land-info` prints
  each cliff's start.
- **Fields** (`city_draw.gd` `draw_surround`): furrows, rows and edges follow the field's long axis; plough = ridge and
  furrow, crop = shaded green rows, stubble = pale dashes, fallow = weeds; a headland and a hedge of round bushes or a
  post-and-rail fence round every field (drawn, not kit pieces). All of a field is batched into a few
  `draw_multiline_colors` calls and one mesh (single draw calls cost 5 ms a frame on bench_4000_city).
- **Punic houses**: `house_flat_s` / `house_flat_m` in `build.py` (plaster block, parapet, earth roof deck, cornice,
  roof stair head or a smaller upper room, a water jar), packed (49 pieces, atlas still 1024 x 1024), used for culture
  style 2 (`_house_piece`). Shader tables are 64 entries now (`rects[]`, `anch[]`), no longer 48.
- **Board** (`board_layer.gd`): bevel 6 m in two faces with a flat lip, mitred corners, grain, a pale rim on the
  lit sides, a soft shadow on the table (28 falloff rings, drawn as rings only), table of planks with seams and grain
  (detail to 450 m out; the board's own span is not painted, it is under the ground).
- Frame time bench_4000_city High GPU paused (1920x1080, mean of 8 s): 4.76 ms before, 4.8 ms after.

### Seven Caribbean sets and the 6-bit set field (2026-10-23)

- **The field.** Sprite set ids are 6 bits (up to 63; 33 used). Texture path: unit flags bits 12-17 set, 18-21 palette
  (16 palettes), 22 fired, 23 gun unit (the flash bits moved up one; all below 2^24, exact in the float decode); the
  engine-set block is masked with 63. CPU path: `INSTANCE_CUSTOM.z` = set + 64 x palette (was 32). Touched: `soldiers.gdshaderinc`,
  `soldier_layer.gd` (`_unit_look`, `_unit_elook`, `_upload_gpu`), `pack.py` (limit 63), `spec.json` atlas `_doc`.
  `tests/soldier_facing_test.gd` now draws every set (palette 10) on both paths and compares pixels.
- **Sets** (ids in `atlas.sets` order): 27 grenadiers (fur-and-plate cap, turnbacks, grenade pouch, musket slung on the back;
  pose `grenade`: attack 1 is the release, the grenade shows in frames 0-1 with an ember), 28 dragoons (mounted, round hat with
  cockade, short musket across the saddle, rider pose `musket`, flash on frame 1), 29 coureurs (fur cap with a tail, hide
  coat with fringes, sash, long musket, pose `musket`), 30 boarding_grenadiers (cutlass body, wide sash, grenade in the off hand;
  pose `boarder`: the cutlass cut with the off hand throwing the grenade, released at frame 1), 31 canoe_raiders (native
  warriors body, feather headband, a javelin in hand and two across the back; pose `javelin`), 32 holcan (quilted cotton armour,
  a tall fan of feathers, a long macuahuitl in both hands; pose `twohand`: raised overhead, cut at frame 2), 33 mortar (engine
  set, rig `mortar_engine`, anim `cannon`: short fat barrel elevated 65 degrees on a wooden bed with painted rails; attack 1 is
  the recoil and flash). Atlas 1024x2156, 1.2 MB of PNG. New poses in `build.py`: `grenade`, `boarder`, `twohand`.

### Seven more Caribbean sets, batch 2 (2026-10-24)

- **Sets** (ids in `atlas.sets` order, appended; 40 of 63 used): 34 mounted_arquebusiers (horse rig and rider as the dragoons;
  morion with a comb and plume, buff coat with linen collar and cuffs, a long arquebus across the saddle; rider pose `musket`,
  flash on frame 1), 35 marines (musketeers' body re-dressed: round hat, short sea coat, linen crossbelt, cartridge box, cutlass
  and scabbard at the belt; pose `musket`), 36 naval_gun (engine set, rig `cannon_engine`, anim `cannon`: a long heavy gun low on
  a timber sledge with runners, a rope breeching, hauling ropes and a hand spike; attack 1 is the flash; its crew is the existing
  w_crew set 25), 37 colonial_militia (straw hat, linen shirt, patched vest, breeches, powder horn, a shorter musket; pose
  `musket`), 38 maroons (bare chest and a torn shirt on one shoulder, head cloth, rope belt, machete in hand, a short musket
  slung on the back; the default melee pose), 39 atlatl (Itza body of the canoe raiders, a light fan of four feathers, an atlatl
  and dart in the throwing hand shown in attack frames 0-1, a bundle of darts across the back; pose `javelin`), 40 w_slingers
  (native body of the bowmen with one feather, sling and stone bag of Rome's slinger set; pose `sling`). No new poses or shader
  changes; sets 1-33 are pixel-identical (every frame rect of the old atlas compared with the new one, shade and mask).
  Atlas 1024x2460, 1.4 MB of PNG. Build: the seven units about 2 s each; the new sets need `sprite_set` (and `engine_set` for
  the naval gun) on their unit rows in `sim/unit_types.gd`, not done here.

### Four character sets, batch 3 (2026-10-24)

- **Characters are not drawn by a set in Rome**: `UT.CHARS` rows carry `"sprite": 0` and no `sprite_set`, and are drawn
  by the procedural path (their story busts / figures are the view-only art of "Characters (as built)"). These four sets
  exist so the batch-3 rows can point at them with `"sprite_set": N`; wired 2026-10-24 (the four West character rows carry sprite_set 41-44, battle_sim.md "The Caribbean roster, batch 3 (as built)").
- **Sets** (ids appended; 44 of 63 used; one man each, no new poses, default melee pose with the right forearm holding the
  weapon): 41 sea_captain (broad hat with plume, long laced sea coat, sash, crossbelt, two pistols at the belt, drawn
  cutlass), 42 privateer (dark coat, tricorn with cockade, sash and neck scarf, knife in the right hand and a pistol in the
  left), 43 missionary (brown hooded habit with a rope cord, tonsured bare head, book and a tall cross held up; unarmed),
  44 shaman (bare painted torso, tall fan of eleven feathers, bone necklace, feathered cape, a rattled staff and a gourd
  rattle). The musket / pistol and assassin / diplomat / chieftain poses the plan hoped for do not exist; the melee pose is used.
- Sets 1-40 are pixel-identical: Blender re-renders of old units differ by a few EEVEE noise pixels (max channel delta 9 in
  archers, gastraphetes, crew, atlatl), so the new atlas has every old frame rect overwritten with the old pixels (a Godot
  script, kept out of the repo) after pack.py; 2236 shade and mask rects compared, 0 differ. Atlas 1024x2540, 1.4 MB of PNG.



### The torch raiders' set (native siege, 2026-10-29)

- **Set 45 torch_raiders** (appended; 45 of 63 used): the native warriors' body (bare painted torso, paint bands, baldric,
  loincloth, armbands) with three feathers of the warriors' nine in the headband, a trade axe in the right hand (wooden
  haft, iron head, a rope lashing), a burning torch in the left (stick, charred wrap, an ember-coloured flame cone) and
  two clay fire pots at the belt; the default melee pose (the axe). `spec.json` unit `torch_raiders`, `atlas.sets` +1;
  the row carries `"sprite_set": 45`. The palette is the faction's (the Miskito's purple) as for every set.
- Sets 1-44 pixel-identical, as before: a full rebuild (Blender 5.2.1, about 2 s a unit) differed in 11 frames by 3-6
  bytes (EEVEE noise: gastraphetes, cannon, shaman), so the old pixels were put back over every old frame rect after
  pack.py (a Godot script kept out of the repo); 2,444 rects compared, 0 differ. Atlas 1024x2564, 1.5 MB of PNG.

### The battlefield ground, painterly (as built, 2026-10-27)

Part 5 of the visual pass (`overworld_view.md`). View only: the ground reads the sim's `veg_d` density (the vegetation texture's
R channel, density / 3) and height grids and writes nothing; no file under `sim/` changed and no hash moved.

- **Ground patches** (`terrain.gdshader`): two octaves of value noise (17 m and 6.5 m, the second domain-warped by the fine
  noise) give patches of lusher grass (`+7 %` brightness) and bare earth (`earth_col`, the palette's base mixed 45 % with its
  sand, `0.92` x; up to 34 % mix), on top of the existing lush / dry patches. A brushed grain: noise stretched 11:1 along the
  NW-SE diagonal (the hill shade's light), fading out when zoomed far out (pixel above 0.2 m). The hill shade, contours and crest
  line are unchanged and apply after. Graphics Low: one octave, no brush grain, no crown shadow.
- **Crowns** (`crown_at()` in the shader, `crown_centre()` in `tree_layer.gd`): one jittered crown per 5.5 m cell (3 x 3 cells
  searched), radius `5.5 m x (0.46 .. 0.60) x (0.55 + 0.6 x density)`, so a thin wood has small crowns and a dense one merged
  clumps; the floor darkening and shadow are gated by `smoothstep(0.04, 0.14, density)`, the lit disc and rim only by `smoothstep(0.18, 0.30, density)`, so in thin or open vegetation only the slightly darker floor and the edge shadow remain, no discs. Each crown is shaded from
  the upper left (lit side, darker scalloped rim, 0.22 to 0.52 at the wood's border where density is low), tinted from the
  palette's two tree colours (x 1.3) with a per-crown random; between crowns the floor is 20 % darker; a soft shadow (the crown
  field shifted 1.5 m, 1.7 m to the lower right) darkens the ground outside the crowns by up to 36 %. The kit tree sprites keep
  their draw order and look and none is dropped (test_woods: 1338 trees, as before); `tree_layer.gd` places them clumped: each tree leans 70 % of the way to its crown's centre (the
  same hash as the shader's, mirrored in GDScript), so the trees bunch on the crowns. Cover, line of sight and
  the sim's woods are untouched (the sim never reads a tree).
- **Edges** (`city_draw.gd` `draw_surround`, the decals): fields get two faint bands (8 % and 14 % alpha, 2.2 m and 1.2 m
  out) beyond the headland and tracks two wider faint bands under the dirt, so the field and the track blend into the grass in
  a short ramp. The settlement's own streets and plaza keep the vegetation texture's linear edge.
- Web: nothing beyond the existing shaders' set (no `textureQueryLod`, no bit ops, constant loop bounds, one extra
  `texture()` read for the shadow).

### The tabletop battlefield (plan, 2026-10-27; agreed with the owner)

The owner: "I really really like the direction toward miniatures on a
tabletop" and, for the battlefield, "really focus on reworking the visuals
to look like miniatures on a tabletop ... I assume it will take many passes".
The overworld reached that reading with the painted-miniature towns, the
chart sea and the parchment table (overworld_view.md, the visual pass of
2026-10-27); the battlefield follows, in passes, each view only (no sim rule,
no hash, no lockstep change) and each checked on the phone. Every soldier
and every kit piece is rendered from our own Blender models (the sprite
pipeline above), so an oblique view is a camera change in the build, not new
art; that decides the order.

1. **Trays and bases.** A thin movement tray (dark card edge, a faint
   bevel) under every unit's formation footprint; a round base with a
   faction-coloured rim under every figure (the basing convention), a soft
   contact shadow; the unit's standard on a pole at the tray's corner (the
   overworld's pennant language, with the unit number on a roundel); the
   state tokens (shaken, disordered, out of ammunition, Hold / Use now) as
   small plastic counters on the tray's edge instead of bars; casualties
   as toppled figures left on the table (the death action's last frame,
   kept, fading slowly); routed units lifted off the tray. The cheapest
   pass and the strongest "these are miniatures" cue.
2. **The terrain board.** Hills as stepped foam terraces with bevelled,
   lit risers (the relief pass's bands and risers, made literal); flock and
   static-grass texture on the ground pass of 2026-10-27; model trees on
   felt patches; roads as sand strips, rivers as poured resin with a
   painted bed, fields as flock squares with a card edge; the table's lamp
   light (a warm key with a soft vignette and the tilt-shift of the
   overworld frame); the board's bevelled edge and the wooden table beyond
   it, already drawn, tied to the overworld's table tone.
3. **The oblique camera.** Every sprite set re-rendered at about 40 degrees
   elevation in 8 directions (the pipeline's `iso_` variant generalised;
   the owner asked that the kit houses, walls, towers and gates be
   re-rendered at the same angle, in the same build), figures drawn upright
   on a foreshortened board (the ground, the decals and the overlay
   squashed by the camera's cosine, heights lifting by its sine), taps and
   drags mapped through the same transform, the HUD untouched. The big
   pass; it waits for 1 and 2 and for the overworld's performance pass
   (the West table at about 39 ms a frame on the desktop before any pass of
   2026-10-27: profile and cut the polylines and whole-map redraws first).
   Two characters are modelled in this build, for the asymmetry rather
   than for flavour: a **native war chief** (an aura that hides and
   ambushes harder near him; orders the feigned retreat once the native
   ambush play exists) and a **European engineer** (faster siege works and
   batteries, the only one who raises the star-fort tier).
4. **Painted figures.** A shading pass in `build.py` / `pack.py`:
   black-lining, edge highlights, a varnish gloss term, flock on the bases.
5. **Furniture and motion.** A brass ruler for the deployment line and the
   range rings, cotton smoke everywhere (the diorama's already is), the
   dive from the overworld onto the table as the battle opens, and, rule of
   cool, a die that rolls across the table on an auto-resolve. (Built
   2026-10-30: "Pass 5, furniture and motion" below.)

**Client (the owner deferred the decision; decided 2026-10-27).** Web first
stays: the measured lag is our own drawing cost and a native build would
carry it unchanged; the phone and friends joining by link are the loop. A
native desktop export preset is added beside the web one (no code change)
for the owner's desktop sessions and for profiling; a native-only direction
reopens only if a pass needs true 3D that the phones cannot take.

**Goals noted 2026-11-06 (the owner).** Three goals for the board and the figures, kept here as plan, no code yet:

- (a) A weather pass, in two halves, Company of Heroes 2's blizzards as the model (the owner's goal, here in our words).
  The look first: rain and snow as particle layers over the board (all three views), the
  sky and the one lamp dimmed, lightning as a lamp spike, fog as a distance fade, a season tint on the board and the kit's
  roofs from the campaign's two-turns-a-year seasons (the stamp table of "Tracks on the board" below is the hook for snow
  and mud). Then the rules: rain fouling powder, snow slowing the march, fog cutting sight, storms stopping landings and
  lobs; weather becomes a battle parameter taken from the campaign state (sim state, hashed, lockstep input).
- (b) An animation pass, later (the owner's goal, in our words): idle motion for the men, attack variation, and a real crouch pose
  for suppression (the crouch is a squash today, no sheet has crouch frames).
- (c) The long goal. The owner: "1 on 1 to 1 on 3 situations where we can start to get individuals fighting with each
  other on the ground": the figure rig's duel animations (strike, parry, hit, fall, the pairs and the three on one) and the
  sim's melee pairing (a man picks one enemy, up to three on one, deterministic) so that a fight reads as men fighting men.

### Pass 1, trays and bases (as built, 2026-10-27)

Pass 1 of the tabletop plan above. View only: nothing under `sim/` changed, no hash moved, no lockstep input; `game/campaign/`
(`map_overlay.gd`) is untouched. Code: `game/tray_layer.gd` + `tray.gdshader` (new, the trays), `game/soldier_bases.gdshaderinc` +
`soldier_bases.gdshader` / `soldier_bases_cpu.gdshader` (new, the bases), `game/soldier_layer.gd` (the base layer, the casualties),
`game/soldiers.gdshaderinc` (a dead man's fade), `game/tabletop_marks.gd` (new, the standard and the token drawing),
`game/glyph_bake.gd` (new, one-shot texture bakes), `game/overlay.gd` (`_draw_standards`, `_tokens`), `game/battle.gd` (wiring),
`tests/battle_screen_test.gd` (`_casualty_cases`).

- **Trays.** One MultiMesh quad per visible unit under the men (between the works and the soldier layers); the card is drawn in the
  fragment shader from the pixel distance to the edge: a 1.5 screen px dark edge (the ink tone), a faint lighter bevel line just
  inside, a 12 % dark translucent fill. The quad is the footprint's rectangle (files x ranks from `u_files`, `u_alive`, the type's
  `file_sp` / `rank_sp`, 0.6 m margin) at the unit's anchor and facing, **interpolated between ticks like the men** (previous
  anchor kept per unit; a jump over 14 px, or the deployment, is not interpolated), so it turns with the facing and shrinks with
  the alive count. None for a unit routing (lifted off; it returns on rally), off the field, reserve, or an enemy not seen
  (`hidden_from`: the last-seen ghost keeps its own outline). `TrayLayer.quads[u]` (front left, front right, rear right, rear
  left) is what the standards and tokens sit on. First tried as polylines in `_draw`: each polyline or polygon cost about 0.35
  ms a frame for 19 units, so the whole layer is a shader.
- **Bases.** A third MultiMesh layer on the soldiers' own MultiMesh, drawn first (under corpses and men), with its own small shader
  pair (texture-fed and CPU-fed like the men's; Tab S7 path included), not a second instance per man and not part of the men's
  quad: a darker ring in the faction palette's primary (x 0.4), the colour at 50 % saturation inside, a lit top, a soft contact
  shadow to the lower right. **Diameter 1.0 m (radius 0.5), not the planned 0.7 m**: the top-down figure (a head, shield and
  shoulders about 0.9 m wide) hides a 0.7 m base completely; at 1.0 m the ring shows round the shield. Horse and rider and camel 0.65
  m radius, elephant 1.1, dog 0.36. Graphics Low (`base_low`, set at battle start): a plain dark ellipse, no ring. Cost within
  noise (0.05 ms): the vertex work is a small second pass over the same instances.
- **Standards.** The overworld's pennant language (`Overlay.draw_banner`: pole, swallow-tailed pennant, parchment roundel, gold rim
  when selected, the faction crest where `FactionEmblem` has one) at the tray's rear-left corner (the pole's foot on the corner),
  upright, drawn in the overlay above the men. 29 px tall at zoom 1 (the banner's own size), scale `clamp(zoom, 0.62, 2.0)`, so
  never under 18 px. The pennant is the unit's palette primary (the men's main colour), the roundel the card number (`u + 1`). If
  its box would touch the marker's selection ring (1.7 r) it moves to the rear-right corner. **The drawing is copied into
  `tabletop_marks.gd` (not moved out of `map_overlay.gd`)**, so the campaign file does not change while the overworld is being
  profiled in another tree; merge them later if wanted. The marker disc stays where it was and is still the only tap target
  (`input_test` PASS). Routed units keep a standard (at the men's centroid) but no tray.
- **Tokens.** The card strip's states (`Battle._card_states`, passed to the overlay as a Callable: hold fire, a non-default stance,
  an ability on Hold or Use now, in its order, the glyphs the strip uses) plus out of ammunition (`ammo`, struck through), shaken
  (morale - fright < 450; a zigzag) and disordered (`u_disorder >= DISORDERED`; scattered dots), as round plastic counters (dark
  rim, body colour, a lit arc, a shadow) along the tray's front edge from the unit's left, as many as fit. Own ready units only.
  **14 px across at zoom 1, never under 12 (the plan said 8 / 6: at 8 the glyphs could not be read on the 886 x 409 phone, 14 px
  reads at 4 x magnification and next to the 22 px marker)**. The lists are rebuilt every 6th frame.
- **Casualties.** `SoldierLayer._casualties` (once a tick, inside `upload`): a man seen dead (state 4) keeps his last frame and base
  for 600 ticks (60 s), at most 40 a unit and 2000 in all, the oldest first; the remaining life rides in the state word's heading
  code (`4 + 16 x fade`, fade 1..32; the shader fades the sprite and the base, and greys the dead a little more), men past a limit
  or their time are sent off the field (state 5), and a routed unit's casualties are not drawn while it routs. Cost 50 us a tick. The
  sim keeps its dead; before this pass every corpse stayed for the whole battle. **Superseded 2026-11-06: bodies now stay for the battle, see "Bodies lie where they fell".**
- **Baked draws.** The vector drawing is cheap to look at and dear to run (a standard 36 us, a UI icon 280 us, a counter with its
  icon 280 us), so `glyph_bake.gd` renders a standard (per colour, number, rim, crest) or a token (per glyph and colour) once in a
  SubViewport and the overlay draws the texture (one call). While a bake is pending (two frames) and in headless runs a plain
  pennant or disc is drawn.
- **Cost** (desktop RTX 3070, 1280 x 720, vsync off, 8 s after tick 600, mean frame ms, 3 runs each, before = de2f911):

  | scenario, zoom, path | before | after | delta |
  |---|---|---|---|
  | bench_4000_hills, default fit, GPU, running | 6.03 | 6.50 | +0.47 |
  | bench_4000_hills, default fit, GPU, paused | 5.63 | 5.98 | +0.35 |
  | bench_4000_hills, default fit, CPU path (`--soldiers=cpu`), running | 6.01 | 6.46 | +0.45 (+7 %) |
  | bench_4000_hills, default fit, CPU path, paused | 5.59 | 6.01 | +0.42 (+7 %) |
  | bench_4000_hills, zoom 2.0, running | 6.07 | 6.25 | +0.18 |
  | test_woods, default fit, GPU, running | 1.16 | 1.20 | +0.04 |
  | test_woods, zoom 2.0, running | 1.08 | 1.12 | +0.04 |

  Under the 1 ms and 20 % limits. On the first build (trays as polylines, standards and counters as vector draws) the same bench
  was +1.5 ms: the lesson is in "Baked draws" and "Trays".
- **Checked:** scripts clean (warnings as errors); `battle_screen_test` (casualty caps, fade, lifted when routed, none past 60 s),
  `hud_fit_test`, `lockstep_test`, `determinism_test`, windowed `input_test` PASS; `git diff --stat sim/` empty.
- **Open.** The owner's eye on the base size (1.0 m), the tokens' size and the standard against the marker on the phone; the Tab S7
  (the CPU-fed base shader runs on the desktop's `--soldiers=cpu`, not on the device); the standards and tokens are screen-scale
  marks and will want their lift and anchor reworked with pass 3's oblique camera; the standard's pennant for the Rome pack has
  no crest (as on the overworld); the tray's fill is faint on dark ground.

### Pass 2, the terrain board (as built, 2026-10-29)

Pass 2 of the tabletop plan above. View only: nothing under `sim/` or `campaign/` changed, no hash moved; the shaders read the sim's
height and vegetation textures (built once per battle) and write nothing. Diorama look only (a `board` uniform set with the splat in
`terrain_layer.gd _splat`); the painterly look is exactly as before. Code: `game/terrain.gdshader` (foam steps, flock, tufts, felt,
sand streets, resin water), `game/terrain_layer.gd` (the flags, `apply_quality`), `game/city_draw.gd` (`draw_surround(..., board)`: sand
tracks, flock-square fields), `game/battle_dof.gd` (the lamp, vignette and tilt-shift joined to the existing edge blur), `game/board_layer.gd`
(the table's tone and grain). No new file, no new asset.

- **Foam terraces.** In the terrain block: the step tops are flat (the hill shade is cut to 40 % where bands are resolved, `tshade`; the
  old in-band gradient is gone), and each band edge gets a **riser** on its upper side, `clamp(0.2 / fwidth, 2, 8)` px wide (crisp, a
  fixed screen width), a **lip** (a thin pale line along its top edge) and a **foot** shadow line (about 2 px, 30 % dark) just below the
  edge. A riser is lit or shaded by the way the face looks, from the height gradient of the four nodes (`dot(grad, (0.71, 0.71))`: the
  ground falling away to the upper left is lit, +26 %; to the lower right shaded, -42 %; a hair of foam cream, 7 %), not by the smoothed
  hill shade, so even a gentle hill steps (a floor of 45 % on the old grade gate). Fades out where bands crowd (`fwidth(lv) > 0.1 .. 0.2`),
  so a far-out hill is the continuous hill shade as before. On Graphics Low too (the Low flag leaves `terrace` alone).
- **Flock.** `flock_mul()`: two grids of round specks (0.16 m a cell, snapped to an octave of the pixel size so a speck is never under
  about 1.6 px, the second grid 1.43 x larger and rotated so there is no lattice), a colour multiplier in two greens and a straw tone,
  `0.95` strength, fading out between 1.3 and 2.6 m a pixel (far out). Mask `open_m`: off on streets, plazas and paved ground, water, the
  ford, bare rock (85 %), wet sand (70 %) and the felt (80 %); on in fields. **Static grass** (`tuft_at()`, High only): one in four 0.9 m
  cells holds a tuft of three thin vertical blades (leaning a little, lighter to the tip and on the left), multiplied green over the
  ground; fades out between 0.3 and 0.5 m a pixel, so it shows from about zoom 0.25 of the default fit up (**not at the default fit**,
  where a pixel is 0.8 m: there the flock grain is the texture).
- **Felt under the woods.** The vegetation density's own 0.075 contour (wobbled by noise, 0.035) is the sheet's cut edge, crisp to a
  pixel; inside, a flat dark green (`felt_col`, with fibre grain, a little deeper with density) over the forest floor, a thin lighter rim
  at the cut and a dark shadow line just outside it. The crown discs and the kit trees are unchanged on top. The sheet follows the sim's
  `veg_d` (the cover), so what is felt is what is wood.
- **Roads as sand.** Tracks (`city_draw.gd`): a 3.7 m strip of sand (the ground mixed 14 % in), a light line shifted a little to the
  upper left and a dark one to the lower right under a slightly narrower body (the faint raised edge), a pale centre line; Low keeps its
  flat tint. Streets and plazas (shader): lighter and warmer sand (the pave tone 35 % / 45 % toward `(0.80, 0.69, 0.48)`), a lit / shaded
  line along the mask's edge for a raised edge.
- **Rivers and the sea as poured resin.** `wr` (the raw water mask) gives the pixel distance to the shore line: a crisp dark meniscus
  line there, the painted bed (sandy teal, `bed`) showing through the water's rim (by `wr`, so it scales with the mask's ramp), the
  animated foam band cut to a quarter, and on High a glossy band 1.4 to 12 px inside the edge, brighter on the banks that face the lamp,
  and a broad stretched sheen across the surface. The derivatives are taken outside the water branch (uniform flow).
- **Fields as flock squares.** The decal is translucent (62 %), so the ground's flock grain and plough tile show through; a soft contact
  shadow to the lower right, a thin dark card edge (0.2 m) and a pale line inside it on the upper left; the soft bands of the painterly
  ground are replaced; rows and hedges are as before.
- **The lamp** (`battle_dof.gd`, one pass; the existing edge blur stays and the whole is still High only and diorama only): a key tint
  from the upper left (`+6 %` red, `+3.5 %` green, `-3 %` blue at the corner, mirrored to a cooler lower right), a vignette (the overworld
  frame's shape, `0.2`), and the **tilt-shift** of the frame on the top and bottom thirds (blur radius growing to the edges; the screen
  texture is blurred with 16 taps where the blur is on, none elsewhere). It sits under the HUD (the same layer as before). **Decision
  beyond the plan:** one shader with the DoF, not a second full-screen pass (each pass copies the screen), and the old pass's alpha blend
  is now an opaque result. The board layer's table is `Kit.WOOD_BAND` x (4.0, 4.4, 5.2), the same brown as before (the band was derived from
  it), now read from the overworld's constant, with a finer grain (strokes 1.3 to 3.9 m apart, was 2.2 to 6.2).
- **Quality Low:** terraces and flock only (no tufts, resin gloss, lamp, tilt-shift or edge blur); the felt, sand and card edges stay (they
  cost nothing). **Painterly:** unchanged.
- Web: nothing beyond the existing set (no `textureQueryLod`, no bit ops; the loops have constant bounds, `exp2` / `log2` / `dFdx` are
  core GLSL ES 3.0).
- **Cost** (desktop RTX 3070, 1280 x 720, vsync off, `--quality=high`, 8 s after tick 600 with the sim running, mean frame ms, 2 runs each, before = f3dee69):

  | scenario, zoom, look | before | after | delta |
  |---|---|---|---|
  | bench_4000_hills, default fit, diorama | 6.55 | 6.58 | +0.03 |
  | bench_4000_hills, default fit, painterly | 6.50 | 6.45 | -0.05 |
  | bench_4000_hills, zoom 2.0, diorama | 6.33 | 6.33 | +0.00 |
  | bench_4000_hills, zoom 2.0, painterly | 6.31 | 6.21 | -0.10 |
  | test_woods, default fit, diorama | 1.23 | 1.26 | +0.03 |
  | test_woods, zoom 2.0, diorama | 1.15 | 1.16 | +0.01 |
  | west_town, default fit, diorama | 3.75 | 3.80 | +0.05 |
  | west_town, zoom 2.0, diorama | 3.42 | 3.48 | +0.06 |
  | (painterly: test_woods, west_town) | within +-0.02 | | |

  All within noise (the limit was 1 ms). The frames are bound by the CPU side here, so a weak GPU (the Tab S7, a phone) is the
  open question: the ground shader gained about 3 hashes a pixel for flock (more with tufts) and the lamp pass about 2 taps more
  than the old blur where it blurs (16 instead of 8), none elsewhere.
- **Checked:** scripts clean (warnings as errors), `battle_screen_test` PASS, windowed `input_test` PASS, `determinism_test --only=flow`
  PASS, `git diff --stat sim/ campaign/` empty. Shots (1280 x 720): hills at the default fit and zoomed on a terrace edge, woods,
  the West town with its sea, painterly hills, Low.
- **Open.** The owner's eye on the strength of the flock, the riser contrast and the lamp at the phone's size (the tilt-shift softens the
  top and bottom thirds, where the HUD bars sit over it only partly); tufts are not visible at the default fit by design; the felt reads
  as a darker floor rather than a sheet at the default fit (the crowns cover it), its cut edge shows from about zoom 0.3; rivers were checked
  on the sea only (no battle map with a river crossing was shot); the bed tint scales with the water mask's ramp (4 m texels on the sea,
  2 m on a river); the Tab S7 for the extra shader work; pass 3 (the oblique camera) will want the tufts redrawn as upright blades.

### Pass 3, the oblique sheets (contract, 2026-10-29)

The agreed interface between the art build (`tools/sprites`, `tools/structures`) and the view (`game/`): both are built against it.

Oblique sheets live beside the top-down ones and never replace them. **Units:** `assets/sprites_ob/atlas_shade.png`, `atlas_mask.png`,
`manifest.json` with the same unit keys, actions, fps, loop and palettes as the top-down manifest, each action's frames listed per
direction: `"frames": {"S": [[x, y, w, h], ...], "SW": ..., "W": ..., "NW": ..., "N": ..., "NE": ..., "E": ..., "SE": ...}` with 8
compass directions of the unit's facing (S = facing the camera, the camera looking north from the south as the kit does; sprite
direction 0 = S and clockwise through SW, W, NW, N, NE, E, SE), the anchor per action at the figure's feet in sheet pixels, the
elevation in the manifest header (`"elevation_deg": 40`), the same `px_per_m` 24 on the ground plane (so a man's feet-to-feet spacing
matches the top-down sheet; a figure's height on the sheet is sin-stretched by the camera), the mask semantics unchanged. **The kit:**
`assets/kit_ob/atlas.png` (+ the shade / mask passes the kit uses today) and `manifest.json` with the same piece keys as the
top-down kit, each piece rendered once at the same yaw convention as today plus the 180-degree flip the kit's hash uses, at 40
degrees elevation, with the piece's footprint rectangle on the ground plane (in metres, the same as the top-down manifest) and the
anchor at the footprint's centre on the ground, so the view places it by footprint and draws it upright. **Generated GDScript
tables:** `game/sprite_atlas_ob.gd` and `game/sprite_frames_ob.gdshaderinc` beside the existing ones (same shape, the frames per
direction), never touching the existing two files.

### Pass 3, the oblique sheets (as built, 2026-10-29)

Art half only (no `game/` or `sim/` change besides the two generated tables); built against the contract above.

- **Units.** `build.py --oblique` (or `--oblique-only`; `--units a,b`, `--out-ob DIR`) renders every unit of spec.json (45 sets, 3 props)
  in all 8 directions for every action into `tools/sprites/_frames_ob/<unit>/<action>_d<k>_<i>_<pass>.png` (git-ignored): same meshes,
  poses, three passes, camera-space key light, 24 px/m on the ground, `spec.json` `"oblique": {"elevation_deg": 40, "directions": 8}`.
  Direction k = armature yaw -90 - 45k degrees (k 0 = S, facing the camera). The camera box per unit is its top-down `render_box`'s
  radius by the highest mesh point over all frames (`ob_extent`); `info.json` holds the feet anchor. Cost: 48 units, 46 CPU-minutes
  serial; in 5 parallel Blender processes (units split by index mod 5, see "Run") **583 s wall** on the RTX 3070 (a foot set with
  sidestep / backstep about 45 s, a horse 18 s). Run:
  `~/.local/bin/blender -b --factory-startup -P tools/sprites/build.py -- --oblique-only --units a,b,c` (several in parallel, disjoint units).
- **Pack.** `python3 tools/sprites/pack.py --oblique [--mirror] [--steps] [--units a,b] [--jobs 8]` (about 55 s with `--mirror`, 2 min
  without; atlas 4096 wide, since the 8-direction set is 25000 rows tall at 2048) writes `assets/sprites_ob/{atlas_shade,atlas_mask}.png`,
  `manifest.json` (header: `elevation_deg` 40, `px_per_m` 24, `directions`, `mirror`; per unit per action `frames` per direction,
  one `anchor` and one frame size per action for all directions: the crop is the union over the directions and frames, and always
  holds the anchor, the scorpion floats above its origin), and the generated `game/sprite_atlas_ob.gd` and
  `game/sprite_frames_ob.gdshaderinc` (entry `(((set - 1) * 6 + action) * 8 + direction) * 2 + j`, j 0 rect of frame 0, j 1 anchor, step,
  frames; shader names end in `_ob`). The top-down pack is unchanged (`git diff --stat assets/sprites game/sprite_atlas.gd
  game/sprite_frames.gdshaderinc` empty; a re-render shifted 24 noise pixels in gastraphetes, crew and atlatl, the committed atlas was kept).
- **What differs from the contract.** (1) **Mirrored by default: `"mirror": true`**, only S, SW, W, NW, N rendered; SE, E, NE list the
  frames of SW, W, NW and the view draws them flipped horizontally about the anchor. Size: 8 directions would be 16.2 MB of PNG
  (shade 11, mask 5), the mirrored set is 8.9 MB (shade 6.2, mask 2.7), still over the 4 MB guide. The key light is fixed in camera space
  from the top left, so a flipped E, NE, SE figure is lit from the top right and its weapon hand is swapped; accepted at this size.
  More levers, measured: 5-bit shade and 3-bit mask posterising 5.5 MB; a per-direction crop (one anchor per direction) about -15 %
  (the 5.6 m pikes make their sets the biggest, 20 % of the atlas); a 4-frame walk. (2) sidestep and backstep are not packed for the
  three foot sets (they play the walk, as the other sets already do; `--steps` keeps them). (3) The kit is the **structures kit**
  (`p_<piece>` minis pieces: houses, walls, towers, gates, trees, rocks); the battle's own kit is the next bullet. (4) Kit files are `atlas_shade.png` and `atlas_mask.png`, not `atlas.png`.
- **Kit.** `build.py --oblique` (structures; `--ppm`, `--zex` options) renders each `p_<piece>__y0` and, where the top-down kit
  has one, `__y4` (the 180 degree flip) at tilt 50 from vertical (elevation 40; the overworld's own is 52, 38 degrees) and **8 px/m,
  true heights (zex 1.0, the overworld exaggerates up to 1.7)**: 160 sprites in 71 s into `tools/structures/_frames_ob/`;
  `python3 tools/structures/pack.py --oblique` writes `assets/kit_ob/` (2048 x 1280, 1.8 MB: shade 1.5, mask 0.3): per key `rect`, `anchor`
  (the footprint's centre on the ground, px from the rect's top-left), `footprint_m` [x0, y0, x1, y1] relative to the anchor (x east, y
  north, front south), `size_m`, `height_m`, `px_per_m`. The footprint is the bounds of the standing parts on the ground; the
  ground's vertical screen scale is sin(40) x px_per_m. The kit is 8 px/m against the men's 24: draw it scaled by the metres.
- **The battle kit (`tools/battlekit`), 2026-10-29.** `blender -b --factory-startup -P tools/battlekit/build.py -- --oblique` renders every piece
  (94 of the atlases' pieces: walls, palisades, towers, gates, bastion, houses, church, temple, stalls, trees, rocks, cliffs, the West
  town pieces, the magazine, the `lm_*` landmarks and `cv_*` civic forts; 106 built) at yaw 0 and yaw 180 into `tools/battlekit/_frames_ob/`: the same
  four G-buffer passes (albedo, world normal, height / 20 m, mask) from the 40-degree camera, 8 px/m, a canvas that is the piece's
  own projected bounds (47 s for 212 renders), the piece turned about its origin (y0 = outer face +y, away from the camera, as today; y4 = outer
  face to the camera). `python3 tools/battlekit/pack.py --oblique` (10 s) writes `assets/battlekit_ob/` (2048 x 1920, 188 sprites): albedo
  4.3 MB, nrm 0.9 MB, low (pre-lit, 4 px/m, no AO: the height field is a top-down map) 1.3 MB, manifest 52 KB; 6.4 MB in all, not shipped on
  the web. The normal pass is the world normal, so the yawed piece is lit right with the same shader maths. Footprint = the bounds of the geometry
  up to 1 m high. The top-down battlekit atlases re-pack pixel-identical (checked). The strips (`ws_*`, `ps_*`) are not rendered: the view
  builds the walls from the mitred strip mesh, which an oblique pass will want redone as upright sprites or a raised mesh.
- **Preview and test.** `python3 tools/sprites/preview/ob_contact.py OUT.png [--scale 2]` (units in 8 directions on a metre cell with
  the anchor dot, kit pieces at the same world scale with their footprint rectangle). `tests/oblique_sheets_test.gd` (the three manifests
  against the top-down ones, the rects, anchors, table length; PASS, 32631 checks).
### Pass 3, the oblique view (as built, 2026-10-29)

Pass 3 of the tabletop plan above, the view half (the oblique sheets are the art pass's, built in parallel against the
contract above). View only: nothing under `sim/` or `campaign/` changed (`git diff --stat sim/ campaign/` empty), no hash, no
lockstep input; the view reads the sim's positions, facings and heights and writes nothing. A setting, **`[video] battle_view =
top | oblique`** in user://settings.cfg (`game/board_view.gd` `pref` / `save_pref`; `--battle-view=` for a session, `?battle-view=oblique`
on the web), a **Battle view** capsule (Top / Oblique) beside Battle look's in the Options rows (`game/menu/options_rows.gd`), read at battle
start; the default stays **top**, which draws exactly as before. (The capsule shares the Battle look row: a row of its own made
the Options page scroll at 1024 x 576, menu_test.) Code: `game/board_view.gd` + `board_view.gdshaderinc` (new: the
transform), `board_lift.gdshader`, `board_ground.gdshaderinc` / `board_ground.gdshader` / `board_ground_mul.gdshader` (new: the ground
layers), `game/sprite_ob.gd` (new: the figure sheets), `game/kit_ob.gd` (new: the kit sheet), `game/kit_occluder.gd` (new: the kit's
nearness), `soldiers_ob*.gdshader`, `soldier_bases_ob*.gdshader`, `projectiles_ob*.gdshader` (new: `#define OBLIQUE` wrappers), and
changes in `battle.gd`, `overlay.gd`, `soldier_layer.gd` + `soldiers.gdshaderinc` / `soldier_bases.gdshaderinc` / `projectiles.gdshaderinc`,
`battlekit.gd` + `battlekit.gdshader`, `tree_layer.gd` + `trees_kit.gdshader` / `trees.gdshader`, `terrain_layer.gd` + `terrain.gdshader`,
`tray_layer.gd` + `tray.gdshader`, `city_layer.gd`, `city_streets.gd`, `game/campaign/tutorial_battle.gd` (its pointer).

- **The board transform.** One mapping for the whole battle view, in world pixels before the camera's zoom and pan (the Camera2D
  works in board pixels): a ground point (x, y) at height h goes to **(x, y x OBLIQUE_COS - lift)**, lift = (h - base) x px_per_m x
  OBLIQUE_SIN, `OBLIQUE_COS = 0.6427876` and `OBLIQUE_SIN = 0.7660444` fixed constants. **Decision beyond the plan:** the plan's
  formula reads "cos(40 deg) / sin(40 deg)", but the contract's sheets are rendered with the camera **40 degrees above the horizon**
  (`elevation_deg`, as `tools/sprites/build.py` `setup_camera_light` means it), which squashes the ground by sin(40) and shows heights
  by cos(40); so the constants are cos / sin of the **50 degree tilt from the vertical** (= sin / cos of the elevation), and a figure's
  base, a house's footprint and the board foreshorten alike. **Heights:** one coarse lift grid per battle (`BoardView.begin`: at most 29
  x 29 nodes, a node every max(20 m, field / 28), each the mean of 5 x 5 samples of the sim's `height_at` round it, the map's commonest
  height (1 m bins) as 0), bilinear between nodes. Every layer shares it (the shaders read it as a uniform array, `ob_lift[211]`, packed
  four to a vec4; no vertex texture read), so the figures, trays, overlay and kit meet the ground exactly; the ground's own shading (hill
  shade, terraces, contours, flock) still comes from the fine 2 m height texture. Hills rise toward the camera by up to 15 m x 0.77 on
  the test maps (battle_2000 on a hill: 15.6 m; bench_4000_hills 9.8 m; the West town 6.4 m). **The inverse** (`to_world`,
  `ob_world`): the board point to the ground plane at h = 0, then Newton steps along y (the lift is linear along y inside a cell, so a
  step inside one cell is exact): 3 for taps, 4 per pixel in the ground shader. Nearness along the view (what draws over what):
  y x OBLIQUE_SIN + h x OBLIQUE_COS (`near_px`, `ob_near`).
- **The ground.** `terrain.gdshader`: in the oblique view its rectangle covers the field's board area (`BoardView.board_field`, the
  lift's range above and below) and every pixel finds the ground under it (`ob_world`), then shades as before in that point's world
  coordinates (the derivatives, so the screen-width lines and the fades, follow); outside the field it is transparent (the board
  layer's edge and the table show). **Draw-based layers** (the board edge and table, the decals, the cliffs, the works, the city's
  own drawing, gates, stairs and banners, the landmark pieces, the rubble, the overlay and its wagons) get `board_lift.gdshader`
  (`BoardView.lift_node`): every vertex goes to its board point (squashed and lifted, so long straight lines are exact only at their
  ends); their cull rect is widened (`canvas_item_set_custom_rect`), since the drawing moves on screen. **Textures on the ground** (the
  streets, the Paths hatch, the kit's baked shadow: Sprite2D quads) use `board_ground.gdshaderinc`: the quad stretched over the area its
  ground can rise to, each pixel sampling the texture at its own ground point, as the terrain does. The streets lose the dark footing
  under a house (the house stands up; its ground is the lane's).
- **The overlay.** The ground marks lie on the board (footprints, the order preview, the selection box, the ghosts, range rings,
  the deployment zones, waypoint chains). The screen-scale marks stand **upright**: `Overlay._up(anchor)` sets a draw transform
  carrying a mark (`BoardView.up_xf`: scale (1, 0.999), origin anchor x 0.001) that the lift shader recognises, drawing the following
  items unsquashed at the anchor's board point: unit markers (floating `marker_dy(r)` = 2.2 r + 1.7 m above the unit's centre, over the
  figures), standards, tokens, the last-seen ghost marker, free engines and towers, and every label (`_dstr`). The marker is still the
  tap target: `Battle._marker_unit` measures on the board (`marker_board`).
- **Input.** `_screen_to_world` = the canvas inverse then `BoardView.to_world`; `_screen_to_board` for zoom and pan (`_zoom_at`,
  `_clamp_camera` to the board field); `_cam_to(world)` for every "centre on" (`--cam`, `--cam-unit`, cards, the demo aids); the fit
  frames the armies' box on the board; a box selection is tested on the board; a three-finger or mouse group move's screen drag is
  divided by OBLIQUE_COS along y. `Battle.world_to_screen` and `marker_screen` serve the tests and the tutorial's pointer.
- **Upright figures.** `SoldierLayer` in the oblique view uses the `OBLIQUE` shader variants (both data paths): each man an upright
  quad standing at his feet's board point (plus his wall walk's height for a unit on a wall: `wall_h`, texture block 8 + 64 x dm / the
  CPU path's sprite column + 16 x dm), his frame by his drawn heading against the camera (8 directions, 0 = S facing it, clockwise;
  the sheet's mirror honoured), his action as on the top-down sheet (idle, walk, attack, death; the side and back steps play the walk,
  slower, a back step reversed). **The CPU-fed path needs no texture read in the vertex stage:** the vertex stage only places the set's
  quad (`ob_cell[set]`: half width, above and below the feet in sheet px, the frame counts per action packed 4 bits each); the fragment
  stage looks the frame's rect and anchor up in `ob_tab` (RGBA float, nearest) and clips to it. An action without upright frames
  (the stand-in's death) is the top-down sprite lying on the board: the casualties lie as their last frame. The **bases** are the
  pass 1 circles squashed into ellipses under the feet; the **missiles** fly a real arc over the board (height up to 0.28 of the range
  for a stone, 0.18 an arrow, 0.08 a javelin, 0.03 a bolt), turned along their board path.
- **The sort.** Nearer over farther. **Texture path:** a per-tick order (texture block 9, the instance's man): every man (and engine)
  sorted by ground y with native calls only: a 64-bit key, y in the high half and the index in the low, built by blitting the y
  column next to a fixed index column of an RGBA8 image, `to_int64_array().sort()`, the low halves read back (110-200 us a tick for
  4,000 men; `order_us`, printed by `--frame-stats` in the oblique view). **CPU-fed path:** the buffer reordered a unit at a time with
  native blits (units by their centre's y; a unit facing the camera has its rows reversed, so its rear rank draws first): about 110 us
  a tick. The two paths draw the same pixels for a standing line (tests/soldier_facing_test.gd with `--battle-view=oblique`: 0 px of
  8,202 differ) and differ by 48 to 361 px of 20,000 to 33,000 for marching or stepping men, where the per-man and per-unit orders
  part (the CPU path's sort is the coarse one; it is the fallback for the tablets).
- **The sheets and the fallback.** `game/sprite_ob.gd` loads `assets/sprites_ob` by the contract (the top-down sheets' unit keys
  mapped to the set numbers through `SpriteAtlas.SETS`; per action "frames" by direction S..SE, "anchor" per action or per direction;
  "mirror"; a warning when `elevation_deg` is not 40). Until it exists: a warning once, and the **stand-in**, tools/sprites/iso's
  `iso_heavy_swords` sheet (32 degrees, 8 directions, the walk only; d0 faces east, counter-clockwise, so contract direction d is its
  (6 - d) mod 8) loaded from the file (it is not imported: desktop runs from the project only), for every set but the engines (drawn
  flat); idle is its first walk frame. Without either, every figure is flat. **The kit sheet:** `game/kit_ob.gd` loads `assets/kit_ob`
  (atlas.png, manifest.json: per piece "rect", "anchor" at the footprint's centre on the ground, "foot" in metres, "px_per_m"); until
  then the stand-in. Testing aids: `--sprites-ob-dir=` and `--kit-ob-dir=` point the loaders at another folder (both paths were run on
  synthetic sheets made from the iso and top-down atlases).
- **The kit upright.** `BattleKit` in the oblique view draws every piece (houses, towers, gates, rocks, the West town's stakes and
  bastions) upright at its ground point: the kit sheet's frame with its anchor there (unturned, scaled by the instance's footprint
  scale), else **the stand-in, the top-down piece stood up with its lower edge at the footprint's centre**. **Decision beyond the
  plan:** the strip rings' **walls are extruded** in the shader instead of drawn from sheet pieces (a piece rendered once at 40 degrees
  cannot follow a wall at any angle): per stretch of at most 8 m (none in a gate's opening) a front face (the side the camera sees)
  and a top, as MultiMesh rows already on the board, shaded as dressed stone in courses with a darker foot and a lit lip (a palisade:
  pointed stakes), a parapet along the top's front edge. Pieces and wall rows are **one MultiMesh sorted by nearness** (farther
  first), so a nearer house hides a farther one; the gates' and fallen buildings' rows are rewritten in place (`_ob_slot`). Graphics
  Low draws the same order from the pre-lit atlas, the walls as flat-shaded quads.
- **Men behind the kit.** The soldiers draw after the kit, so a man in front of a house covers it; a man behind one must not show:
  `game/kit_occluder.gd` draws the kit's sorted MultiMeshes again every frame into a screen-sized SubViewport of its own world with the
  main view's canvas transform (synced at `frame_pre_draw`), each opaque pixel coloured with its nearness (16 bits in R, G; the
  nearest wins, the MultiMesh being sorted); the figure and base shaders read it at `SCREEN_UV` and drop a fragment where a nearer
  piece is. A man on a wall walk is nearer than the wall under him (his height counts), so he stands on it. Not on Graphics Low (no
  MultiMesh there: the men draw over the kit). `--no-occluder` turns it off.
- **Trees.** The kit trees stand up at their feet (sorted by y once at build, the woods and the orchards each), the crown unturned
  above a trunk drawn in the shader, no cast shadow of their own (the ground's crown shadows lie under them); each part of a tree fades
  by the men on the ground it hides (the occupancy sampled behind it), so men in or behind a wood show as under a canopy in the top
  view. They draw after the men (not in the occluder: 40,000 trees twice would cost too much). Ground cover lies on the board.
- **Quality and cost** (desktop RTX 3070, 1280 x 720, vsync off, `--quality=high` unless noted, 8 s after tick 600 with the sim running,
  mean frame ms; each view at its own default fit, which in the oblique view is closer since the board is shorter; HEAD = this tree
  with `--battle-view=top`, identical to the top view before):

  | scenario, zoom, path | top | oblique | delta |
  |---|---|---|---|
  | bench_4000_hills, default fit, GPU (3 runs) | 7.00 | 7.07 | +0.07 |
  | bench_4000_hills, default fit, CPU path (3 runs) | 7.21 | 7.25 | +0.04 |
  | bench_4000_hills, zoom 2.0, GPU (2 runs) | 7.22 | 7.16 | -0.06 |
  | bench_4000_hills, default fit, Graphics Low (2 runs) | 6.55 | 6.56 | +0.01 |
  | west_town, default fit (2 runs) | 4.23 | 4.25 | +0.02 |
  | west_town, zoom 2.0 (2 runs) | 3.70 | 3.93 | +0.23 |
  | test_woods, default fit (2 runs) | 1.34 | 1.36 | +0.02 |

  Under the 1 ms limit everywhere; the sort is 0.1 to 0.2 ms a tick (once in 6 frames at 60 fps); the town's +0.2 ms at zoom 2 is the
  occluder pass and the extruded walls. These frames are bound by the CPU; the GPU cost a phone would see is the ground's per-pixel
  inversion (4 Newton steps of 4 uniform reads each), the figures' two table fetches a pixel and the occluder pass.
- **Checked:** scripts clean (warnings as errors); `battle_screen_test` RESULT PASS (the whole run twice, the second in the oblique
  view, 148 checks, the battles opening in that view with the order block); windowed `input_test` RESULT PASS in both views (393 checks
  each; with `-- --battle-view=oblique` every tap, drag, pinch, box, chip and card step; its world-to-screen helpers go through
  `Battle.world_to_screen` / `marker_screen`, the gate-marker set-up places the unit under its marker by the board, and the Shift + right
  drag line expects the facing of the line's own ground); `soldier_facing_test` RESULT PASS (top view; the oblique numbers above);
  `menu_test` RESULT PASS (the new capsule sets its value; the Options page still fits 1024 x 576); `lockstep_test` RESULT PASS; `git diff --stat sim/ campaign/` empty. Shots (1280 x 720, the stand-in sheets): the field battle at the
  default fit, zoomed in on a line, the West town with its fort.
- **Open.** The real sheets: `assets/sprites_ob` and `assets/kit_ob` (until then heavy swords for every set, engines and the dead flat,
  houses as stood-up roofs, trees as stood-up crowns); the stand-in is not in a web export (tools/ is not packed), so the web shows
  flat figures in the oblique view until the sheets land; the default view (top until the owner flips it); the Tab S7 for the uniform
  arrays read in the CPU path's vertex stage (the kit trees already do so) and the per-pixel ground inversion; smoke, fire and the
  effects still lie flat on the board; pass 2's tufts want upright blades; the standards and tokens float with the marker but ignore a
  wall walk's height; long overlay lines across a hill follow the ground only at their ends; the CPU path's coarser order.

#### The real sheets (2026-10-29)

The view switched from the stand-ins to the art pass's sheets (above). View only; `sim/` and `campaign/` untouched.

- **Figures.** `game/sprite_ob.gd` reads `assets/sprites_ob` (the manifest's header: `elevation_deg` 40 above the horizon, the 50 degree
  tilt the board's constants already use; `px_per_m` 24, the board scaling it by px_per_m / 24): every one of the 45 sets has its
  8 directions; `"mirror": true` is honoured (SE, E, NE list the SW, W, NW frames and are drawn flipped about the anchor: before, the
  loader flipped only a direction that was missing). Texture first (`ResourceLoader.exists`), then the stand-in, then flat; the web
  export leaves the folder out, so it prints one notice and falls back (stand-in on desktop runs from the project, flat on the web).
  The engine sets (bolt, stone, scorpion, cannon, mortar, naval gun) stand up too now; the dead lie as the death's last frame.
- **The kit.** `game/kit_ob.gd` now reads **`assets/battlekit_ob`** (the battle's own kit: albedo / world-normal / low passes, `<piece>__y0`
  and `__y4`, the anchor at the footprint's centre, 8 px/m): every piece the battle draws is in it (the 62 block 1 pieces, walls to trees and
  rocks, and the 32 landmark and civic pieces), so **`assets/kit_ob` (the structures kit, the overworld's minis) is not used by the
  battle**: no battle piece maps to a `p_` key only. A piece's row carries code 100 + its sprite (a table of up to 192 in
  `battlekit.gdshader`), its footprint's centre and its x scale; the shader lights it from its own normal pass exactly as the top-down kit
  (the normal is the world's, so no turn), culture tint, rim, outline, the look's saturation and contrast. **y0 or y4:** the 180 degree
  render when the instance's image right points west (`i_e.x < 0`: the hash flip, or a footprint turned past 90 degrees), else y0. A
  piece turned near 90 degrees shows its yaw 0 / 180 sprite (only two renders): its width is then the piece's, not the footprint's.
  The town plan's landmarks (`lay.pieces`) join the sorted MultiMesh as sprites (no longer drawn flat by `_PieceDraw`). The walls stay
  extruded. Graphics Low draws the sheet's pre-lit pass (rects halved). The trees (`tree_layer.gd`) draw the sheet's tree sprites
  (yaw 0) at their feet with the same lighting; the stand-in trunk is gone.
- **The sweep.** `tests/oblique_sets_shot.gd` (windowed, `-- --out=DIR`): every set on flat ground, a unit's men in a row facing S, SW, W,
  NW, N, NE, E, SE, a set a row at zoom 2, nine frames put together into `p3b_sets.png`. Feet on the ground for all 45 (the contact
  shadow under each); horses, camels and the elephant stand taller than the men by the sheets' true heights (the elephant's howdah
  about twice a man); the mirrored E, NE, SE are lit from the upper right and carry the weapon in the other hand (the art pass's
  accepted cost); pikes and lances read at full length.
- **Checked:** scripts clean; `battle_screen_test` RESULT PASS (both views, 148); `input_test` RESULT PASS in both views (393 each);
  `soldier_facing_test` RESULT PASS (top; with `--battle-view=oblique` a standing line 0 px differ, moving men 36 to 873 px of 18,000 to
  37,000: the CPU path's per-unit order); `lockstep_test` RESULT PASS.
- **Cost.** The machine was shared during this round (load 12 to 21 from other processes), so the frames are noisy: bench_4000_hills at
  the default fit, interleaved, best of 10 each: top 6.22 ms, oblique 6.32 ms (+0.10; the clean round above: top 7.00, oblique 7.07);
  the sort 104 to 217 us a tick, as before. The bigger atlas (4096 x 5248, no mipmaps) shows nothing measurable
  on the desktop; a phone's texture limit (4096 on many) and memory are the open questions (the sheets are not shipped on the web).
- **Open.** A phone build of the sheets (size, the 4096 limit, mipmaps), the owner's eye on the kit's yaw choice for turned houses and on
  the baked top-down shadow under the upright houses, the CPU path's order.

#### The on-demand pack for the web (2026-10-29)

The web export keeps `assets/sprites_ob` and `assets/battlekit_ob` out of `index.pck` (the "Web" preset's `exclude_filter`, unchanged; the
main pack's size does not move) and `tools/export_web.sh` now also writes **`build/web/oblique.pck`** with the "Web oblique pack" preset
(`--export-pack`: the five atlas PNGs with their imports plus the two manifests; `assets/kit_ob` stays out, the battle does not use it).
View only; `sim/` and `campaign/` untouched, the native builds unchanged (the files are in their pack).

- **Fetch.** `game/oblique_pack.gd` (a node on the root, so it outlives scene changes): on the web, with the Battle view Oblique and
  `res://assets/*_ob/manifest.json` absent, `ObliquePack.ensure()` downloads `<page directory>/oblique.pck?v=<ob token>` with an
  HTTPRequest (the body written to `user://oblique.pck`; the web build does not honour `download_file`), mounts it with `ProjectSettings.load_resource_pack` and calls `SpriteOb.reset()` /
  `KitOb.reset()` (they forget a failed decision) so the next `ensure` finds the real sheets. Triggers: the start screen (`main.gd`, deferred),
  the Battle view row picking Oblique, and the battle's `_ready` (which also waits for a running download, so the first oblique battle
  already draws the real sheets). A bar on its own canvas layer shows "Downloading the oblique sheets, 15 MB  42%" with a Cancel button.
  A failed or cancelled fetch (HTTP error, network, a pack that will not mount or lacks the sheets) leaves the loaders' one notice and the
  flat figures; the next `ensure` (another Oblique pick, the next boot) tries again. Once mounted it stays for the session.
- **Cache.** The server answers every file `Cache-Control: no-cache` with an ETag (a 304 after the first time); `build_stamp.txt` gains an
  `ob:<sha1 of the sheets>` token, used as `?v=` so a URL changes only when the sheets do. No server change: `web.go` serves any file of
  `build/web`, `.pck` as `application/octet-stream`, compressed on request.
- **Tests.** `tests/oblique_pack_test.gd` (the state machine against a stubbed request: absent, downloading, loaded, cancel, HTTP and
  network failures, an unmountable pack, a pack without the sheets, retry, `wait()`, the URL); `server/cmd/webcheck -oblique`.

#### Walls as a mesh, the ghost and the default (2026-10-30)

The owner's look at the oblique view: "oblique as default and keep working on it; the walls need some sorting to look
right; and we need to work out how we are going to see inside the walls". View only: `sim/` and `campaign/` untouched
(`git diff --stat sim/ campaign/` empty), no hash, no lockstep input. Code: `game/battlekit.gd` (`_ob_walls`,
`_ob_wseg_rows`, `_ob_face`, `_ob_top`, `_ob_fill`, `ob_fade_update`, the Low path's `_wall_row`), `battlekit.gdshader`,
`kit_occluder.gd`, `soldiers.gdshaderinc`, `soldier_bases.gdshaderinc`, `board_view.gd`, `oblique_pack.gd`,
`menu/options_rows.gd`, `battle.gd`; `tests/oblique_pack_test.gd`.

- **Walls as one mitred geometry per ring.** The per-8 m slabs (a front face and a full-thickness top each, unmitred, so
  they overlapped and fanned at every bastion and corner: "a pile of paper cards") are gone. Each ring's outline (the
  sim's polygon, merged and counter-clockwise as `_wall_ring` takes it) is offset to four lines across the sim's
  thickness t: the outer face, the merlons' inner edge (+ pp, the sim's parapet), the walk's inner edge (+ 4 m,
  `MapGen.WALK_W`) and the inner face, each **mitred at every vertex** exactly as the top view's strip is (a mitre longer
  than `MITRE_MAX` thicknesses bevelled, the wedge filled with its own rows). The cross-section is the battle kit's own
  (`tools/battlekit/build.py` `b_wall_sim`): the body to the walk's height h, merlons 1.2 m above it on the outer edge
  (1.1 m wide every 2 m, as the strips), the 4 m walk, the inner rampart 1.1 m lower. Per standing stretch of at most
  8 m (`WALL_SEG`, kept only for the sort's locality: subdividing a mitred band along both its lines is exact) the rows
  are: the outer face (0 to h + 1.2, the gaps between the merlons cut out), the merlons' inner face, the step down from
  the walk, the rampart's inner face, the walk's top (outer edge to the walk's inner edge), the merlons' tops, the
  rampart's top, and **end caps** where the ring is cut. Every face is exactly its edge between two lines' points, so
  adjacent faces meet with no gap and no overlap. **Cuts:** a gate's opening (the gate piece stands in it), a tower's body
  (0.8 of its radius: the wall ends inside the tower sprite) and a **breach** (the sim's `C_RUBBLE` cells sampled every
  metre along the centre line): the walls are rebuilt when `sim.rub_n` changes, so a breached stretch is a gap with
  capped ends and the rubble lying in it. A palisade is the same geometry with pointed stakes (0.46 m) for merlons, a
  plank walk and an earth bank (`--kit-palisade` draws any ring as timber, a testing aid: no scenario has a palisade).
- **The rows.** Still rows of the one nearness-sorted kit MultiMesh (no separate ArrayMesh: a canvas has no depth buffer,
  so only one sorted draw lets a nearer tower or house cover a wall and a nearer wall cover a house). A row carries
  world px in its transform (a face: its ground edge A, B and its top; a top: three corners) and small numbers in its
  custom data: **the compatibility renderer keeps a MultiMesh's custom data in half floats** (found here: a code of
  1000 + 128 x height decoded to nonsense), so the code is 400 + kind + 8 x height dm (exact below 2048, above the kit
  sheet's 100 + 288), the top's fourth corner an offset from the third, the culture a uniform. The shader puts every
  vertex on the board through the shared lift grid (per corner, so a wall follows the ground) and computes its
  nearness per vertex for the occluder. **Sort keys:** the stretch's centre's nearness, then within it the faces turned
  away, the tops lowest first (rampart, walk, merlons: the merlons stand on the walk's outer edge and must cover it),
  then the faces toward the camera. A tower sorts by its front (centre + 0.8 r toward the camera) and a gate by the
  wall's half thickness, so the wall beside a tower draws under it and the wall in front of it over it.
- **Shading.** Dressed stone in 0.55 m courses (the old pattern), each face lit by its own ground normal against the
  kit's key light (upper left; half-Lambert so a face toward the camera sits in half shade), a darker foot, a lit lip
  along the top of the solid part (the crenel bed in the gaps, the merlons' tops); the merlons' tops lighter, the walk
  darker than the faces (worn flags, a lit lip at its inner edge) and the rampart darker still, so the wall reads thick
  but walkable; the look's saturation and contrast as the kit's. **Graphics Low** draws the same rows flat-shaded (by
  the same face direction) as polygons in the sorted order (merlons as a solid band); edge-on faces and bevel corners
  are skipped (no "Invalid polygon" from the walls).
- **Seeing inside: the ghost** (the main session's decision, built as given). A man whose pixel is behind a nearer kit
  piece or wall (the occluder's nearness, as before) is no longer dropped: he is drawn as a **ghost**, his figure flat in
  his unit's faction colour (the palette's primary, the standard's colour, lifted 15 % toward grey so a black faction
  still shows) at 40 % with a 1 px lighter outline (a neighbour pixel one screen pixel away outside the figure: four
  extra fetches, only on ghosted pixels), in both data paths (`soldiers.gdshaderinc`, so `soldiers_ob.gdshader` and
  `soldiers_ob_cpu.gdshader`); a flat figure (no sheet) ghosts without the outline; his base is not drawn; a corpse
  behind a piece is not drawn either (a field of grey dead read as noise). Only the part of a man that is behind the
  piece ghosts, so a man half behind a parapet shows his head and shoulders and his legs as a ghost.
- **Seeing inside: the fading face.** Past camera zoom 1.5 (`FADE_ZOOM`), every 6 frames, each on-screen stretch whose
  face toward the camera (|normal.y| > 0.3) has a unit box (its living men's bounding box, 9 sample points; not on a
  wall; not hidden from the viewer) from its far face to 10 m beyond it (`FADE_BEHIND`) fades; a fading value moves
  over 0.3 s, written into the stretch's rows' custom data every frame while it moves (a clock in the shader would
  need seconds in a half float). **Decision beyond the plan: the whole stretch fades, not only the face.** Seen from
  40 degrees the face of a 6 to 9 m wall covers only the wall's own body on the screen; what hides the ground behind
  it is the walk and rampart tops (the top of a 7 m wall covers about 8 m behind its inner face), so fading the face
  alone showed nothing; towers and houses never fade. The faded stretch draws at 55 % alpha; the occluder writes the
  fade in its B channel, and a man behind a fading stretch is drawn in full colour at 60 % alpha mixed from his ghost
  by the fade, his base too: he shows through the wall. `--no-wall-fade` turns it off (screenshots of the ghost alone).
- **The kit's turned houses (pass 4's renders).** `KitOb.MAX` and the shader's `ob_krect` / `ob_kanch` grew to 288;
  `_ob_sprite` picks the render whose yaw is nearest the instance's (`KitOb.index_yaw`, the yaw from the image right
  `i_e` with y negated), so a house turned near 90 degrees shows its y2 / y6 render at the footprint's width; pieces
  with only y0 / y4 draw as before. (The landmark pieces still use `KitOb.index`.)
- **Oblique as the default.** `[video] battle_view` defaults to **oblique** (no setting, or anything but "top"); the
  Options capsule still offers Top (its tip now says Oblique is the default, the ghosts, and the web's one download);
  `--battle-view=top` still works. **The web flow for a first-time player** (`game/oblique_pack.gd`): the start screen
  starts the fetch of `oblique.pck` (12 MB) with the progress bar and Cancel; a battle started meanwhile waits for it.
  A battle whose sheets are not mounted is drawn **from the top** (`BoardView.web_top`, set by the battle after the
  wait), never as flat oblique figures. After **Cancel**: that battle from the top; the menu does not ask again by
  itself; the next battle's start asks once more (one bar per battle, no loop). After a **failure**: one notice for the
  session ("Could not download the oblique figures: battles use the top view. Pick Oblique in Options to try again."),
  no automatic retry; picking Oblique in Options retries (`ObliquePack.should_start(state, user, battle)`, tested).
  The headless determinism, lockstep and campaign tests do not read the view (`git grep` finds no `battle_view` /
  `BoardView` in them); `battle_screen_test` pins top then oblique (`BoardView.force`); `menu_test` restores the
  settings file; `input_test` and `soldier_facing_test` follow the default unless `--battle-view=` is given (both views
  run below).
- **Testing aids.** `--move-unit=U:x,y[,w]` (battle.gd: unit U marched there, its side's AI held for the march, the sim
  run until it arrives, at most 900 ticks; it cannot get a unit through a closed gate), `--no-wall-fade`,
  `--kit-palisade`; `--seed=N` makes shots repeatable.
- **Cost** (desktop RTX 3070, 1280 x 720, vsync off, `--quality=high --seed=7`, 8 s of `--frame-stats` after tick 600,
  mean frame ms, 3 runs each interleaved with HEAD before this pass (a `git archive` copy); the machine was shared and
  rounds 2 and 3 overlapped the windowed tests, so the spread between runs is 0.1 to 1.5 ms and the deltas are noise):

  | scenario, zoom, view | before | after | delta |
  |---|---|---|---|
  | bench_4000_hills, default fit, top | 7.89 | 7.97 | +0.08 |
  | bench_4000_hills, default fit, oblique | 8.22 | 8.13 | -0.09 |
  | bench_4000_hills, zoom 2, top | 7.36 | 7.47 | +0.11 |
  | bench_4000_hills, zoom 2, oblique | 8.38 | 8.30 | -0.08 |
  | west_town, default fit, top | 4.56 | 4.67 | +0.11 |
  | west_town, default fit, oblique | 4.76 | 4.78 | +0.02 |
  | west_town, zoom 2, top | 4.27 | 4.28 | +0.01 |
  | west_town, zoom 2, oblique | 4.61 | 4.51 | -0.10 |

  Within the +0.3 ms allowed on west_town zoom 2 (the harbour fort's walls are 418 rows, drawn twice with the
  occluder; the fade's look every 6 frames is a few unit boxes against the on-screen stretches; the
  ghost's outline fetches run only on ghosted pixels). The top view does not draw any of it.
- **Checked:** scripts clean (warnings as errors); `battle_screen_test` RESULT PASS (148, both views); `lockstep_test`
  RESULT PASS; `input_test` RESULT PASS by default (oblique, 393) and with `-- --battle-view=top` (393);
  `soldier_facing_test` RESULT PASS by default (oblique: a standing line and every set 0 px differ; the four moving cases
  36 to 870 px of 18,000 to 37,000 differ, now allowed up to 4 % in the oblique view, the CPU path's known per-unit
  order) and with `-- --battle-view=top` (all exact); `menu_test` RESULT PASS; `oblique_pack_test` RESULT PASS (39);
  `git diff --stat sim/ campaign/` empty. Shots (1280 x 720, `--seed=7`): the harbour fort at zoom 1.8 and 1.0, every
  wall culture at the default fit (siege_city, siege_castrum, siege_polis, siege_oppidum, west_town, west_fort_storm),
  a Rome gate and towers at zoom 2, a breach (`--demo-breach`), a palisade (`--kit-palisade`), Graphics Low, both soldier
  paths, the ghosts (men in the fort's bastions after the storm, cavalry behind the Rome south wall, men behind houses)
  with and without the fade, the town's turned houses.
- **Open.** The owner's eye on the walk's darkness and the ghost's strength (a white faction's ghosts read brighter
  than a dark one's); a ghost crowd behind a long wall is a grey mass at the default fit (the fade only acts past zoom
  1.5); men climbing a ladder or stepping onto the walk ghost for a moment where the sim puts their feet inside the
  wall; the stairs (`over_node`) still lie flat as lifted drawings (they read as light ramps on the inner face); the
  gatehouse sprite's dark passage under it; the baked top-down kit shadow under the walls; the landmark pieces' yaw
  (still y0 / y4); the Tab S7 and the phone GPU cost of the occluder pass with more rows; the web flow above wants a
  real first-visit check on the phone (webcheck `-oblique` covers the fetch, not the Cancel path).

#### Pass 3 leftovers (2026-10-30)

The seven leftovers the as-built list above named, in that order. View only: `sim/` and `campaign/` untouched (`git diff --stat sim/
campaign/` empty), no hash, no lockstep input. Code: `game/battlekit_shadow.gd` + `kit_shadow_ob.gdshader` (new), `game/gun_smoke.gd`,
`game/overlay.gd`, `game/tuft_layer.gd` + `tuft.gdshader` (new), `game/terrain_layer.gd`, `game/tray_layer.gd` + `tray.gdshader`,
`game/battle.gd`, `game/unit_icons.gd`, `game/soldier_bases.gdshaderinc`, `tests/input_test.gd`.

- **1. The kit's ground shadow stands up.** In the oblique view `battlekit_shadow.gd` no longer rasterises the upright pieces (houses,
  towers, gates, bastions, rocks, props: every piece but the walls, palisades, low walls, stakes, cliffs, piers and the tree and bush
  sprites, `OB_FLAT`) into its top-down height field; the walls keep the field (the strips' cast shadow and rim are right for a wall).
  Each upright piece gets instead, in one MultiMesh under the pieces (`kit_shadow_ob.gdshader`, multiplied over the ground, lifted with
  it), the footprint's **soft contact shadow** (60 % at the foot, gone 1.5 m out; the footprint's oriented box, from the piece's
  anchor and scale) and a **cast shadow to the lower right** (the lamp is the upper left key), the footprint swept along (0.707, 0.707) by
  `CAST_K` 0.35 x the piece's height (the atlas normal pass's highest B x 20 m x the instance's height scale x `H_SHADOW` 1.4, capped
  15 m), 45 % dark, soft-edged over 1.3 m, a little lighter with distance. A gate that breaks or a building that falls refreshes the
  rows (`_ob_refresh`, from `rebake_*`). **Differs from the brief:** the brown squares in `fort_12.png` are **not** this shadow. They stay
  with `--no-kit-shadow`, and they are the terrain shader's *trodden ground* (`terrain_layer.gd _west_built`: the West town's urban
  channel at 4 m cells, 8 m round every house and road, hence the stair-stepped edge) which the top view has too. The squares are unchanged
  here (a design item for the owner: soften the mask's edge or lighten it in the oblique view). The top view is unchanged (a paused
  `--seed=7` shot of both trees differs only in the animated sea and under the new bases).
- **2. Upright effects.** The gun smoke (`GunSmoke.draw`, `upright` by `BoardView.oblique`): each puff is the same cotton-wool tile
  drawn as a billboard at its ground point (`up_xf`), lifted by `0.7 x` its radius plus its rise, a dust kick by 0.3 of its radius, the
  muzzle flash at the muzzle's height and its tongue along the shot's screen direction; the long-fire haze keeps lying on the board. In the
  overlay (`_up(p)` per effect, so the existing offsets, which already meant "up", now stand): fire sparks and smoke, blast flash and
  smoke (its shock ring stays flat), ruin dust, dust puffs, chips, engine hit puffs (the hit line and ring stay flat), burning men,
  burning gates, engines and equipment, burning buildings and their smoke columns. They draw in the overlay, after the men
  (the brief allowed that for smoke): a puff in front of a man covers him, a man in front of a puff does not cover it.
- **3. Upright tufts.** `tuft_layer.gd`: the shader's tufts are off in the oblique view (`tufts_on` false there) and a MultiMesh of small
  upright quads stands in their place (High and diorama only, from camera zoom 1.2, at most 6,000): `tuft.gdshader` draws three blades in
  each (0.2 to 0.32 m, dark at the foot, lighter to the tip and on the left, a little lean). **Same hash as the shader's:** the 0.9 m cell
  id, the 0.24 threshold, the tuft's offset in the cell and the blades' lengths come from the same `hash12` inputs (ported to
  GDScript), so a tuft stands where the top view's stroke is. Open ground only, tested on the sim's own data: no felt (the wood density at
  the shader's 0.075 contour), road, plaza or urban cell, field, water, ditch or river bank, building or other obstacle cell, nor ground
  steeper than 0.45. (The West town's untrodden yards, which the shader keeps flocked, get no tufts here: the urban flag alone cannot say.)
  **Differs from the brief:** not rebuilt whenever the camera moves by a cell. The ground is cut into 27 m chunks (30 cells), each
  worked out once (at most two a frame, kept: 80 at most) and the MultiMesh buffer is put together from the chunks in view when that set
  changes, so a pan costs one buffer copy a chunk crossed and no per-frame work; a 6,000 cap takes the chunks nearest the view's centre first.
  Tufts sit under the men and under the kit (the ground layer), and are not sorted with them (0.3 m tall).
- **4. Standards, tokens, markers and trays on a wall walk.** `TrayLayer.wall_lift(sim, u)`: the unit's wall walk height
  (`sim.wall_h` for a unit with `u_wall > 0`, the value the soldier layer's `_unit_ext` carries to the men) as board px. The marker,
  the standard, the tokens and the marker's test circle in the overlay, `Battle.marker_board` (the tap target) and **the tray itself**
  (custom data z of its instance, read by `tray.gdshader`: not in the brief, but a tray left at the wall's foot under men standing on
  the wall looked wrong) go up by it. `tests/input_test.gd` (the gate doorway's marker set-up) adds the lift to its unit's marker.
- **5. Long overlay lines follow the hill.** `Overlay._dl`, `_dp`, `_dd`, `_da`: in the oblique view a ground line, polyline, dashed line
  or arc is drawn in pieces of at most 8 m (`SEG_M`; dashes in whole dash periods so the pattern carries on across the joins; arcs get
  the point count their length needs), so it follows the lift grid. Used for the order preview and chains, move and attack lines,
  the fire and blocked lines, range arcs and sector edges, the occupy marks, wall stretches and the formation box; the markers' own small
  drawing is unchanged. `order_preview.gd` draws nothing (it predicts orders), so it is not touched. The top view calls the engine's
  functions directly.
- **6. "Invalid polygon data".** The unit marker's glyph for icon 3 (three pikes) drew each pike's tip as a triangle of about 0.04 s^2:
  under about 4 px2 (a marker of radius 22 px / zoom, so from zoom 2) the engine's triangulator refuses it and prints the error each frame
  (10 to 23 lines a frame at HEAD: both views). Below s = 10 px the tip is now a short heavy stroke. Zoom 1.8 and 3 on the town and zoom 3 on
  the fort in both views print none.
- **7. Flock on the bases.** `soldier_bases.gdshaderinc` (both views, both data paths): inside the ring the base is a dark earth with round specks
  of two greens and straw (a 0.2 base-radius lattice, hashed by cell and by the man's position, so no two bases match), a tenth of the
  old faction-tinted fill kept; fades to its mean colour where a speck would be under about 2 px. The faction-coloured ring, the lit top and the
  contact shadow are as before; Graphics Low keeps its plain ellipse.
- **Cost** (desktop RTX 3070, 1280 x 720, vsync off, `--quality=high --seed=7`, 8 s after tick 600, mean frame ms, interleaved,
  before = 5227d38 in another folder; the machine was shared with other builds, so the runs scatter by 1 to 2 ms and the means are
  good to about 0.3):

  | scenario, zoom, view | before | after | delta |
  |---|---|---|---|---|
  | bench_4000_hills, default fit, oblique | 6.75 | 6.74 | -0.01 |
  | bench_4000_hills, default fit, top | 6.47 | 6.58 | +0.11 |
  | bench_4000_hills, zoom 2.0, oblique | 6.56 | 6.42 | -0.15 |
  | bench_4000_hills, zoom 2.0, top | 6.46 | 6.10 | -0.36 |
  | west_town, default fit, oblique | 3.91 | 3.99 | +0.08 |
  | west_town, default fit, top | 3.82 | 3.84 | +0.02 |
  | west_town, zoom 2.0, oblique | 3.77 | 3.79 | +0.02 |
  | west_town, zoom 2.0, top | 3.79 | 3.89 | +0.10 |

  (Means of the first two of three runs: the third ran while the machine was loaded by other builds, 7 to 15 ms, before and after alike. The tufts are in the west_town zoom 2.0 oblique line: +0.02 ms.)

- **Checked:** scripts clean (warnings as errors); `battle_screen_test`, `lockstep_test` RESULT PASS; windowed `input_test` RESULT PASS in
  both views (the oblique run after the test's wall-lift set-up); `soldier_facing_test` RESULT PASS; `git diff --stat sim/ campaign/`
  empty. Shots (1280 x 720) before / after for each item: the town's houses, a musket line's smoke, the field's tufts, the bases and a siege
  wall's markers.
- **Open.** The brown trodden-ground squares round the West town's houses (item 1; see there); smoke is drawn after the men, not sorted with
  them; the tufts' hash agrees with the shader's to float precision (a cell at the 0.24 threshold may differ), and the West
  yards get none; the flock is dim at the default fit (it is a 1 m disc there) and its look on the phone is the owner's eye; the tuft layer
  and the kit shadow rows on the Tab S7 (no measurement); the tray lift is a whole-card shift, so a unit on a stair shows its tray at
  the walk's height while the men are still climbing.

#### (2026-11-01) Siege equipment in oblique

The owner, playing the Itza in the oblique view: "some of the siege units do not have oblique sprites so they are flat". The unit rows were not
the cause: every West row has a set (`musketeers2`, `w_pikemen2` and `cuirassiers` inherit their base row's `sprite_set`, the four gun rows use set 25
`w_crew` and engine set 26 `cannon`, all in `assets/sprites_ob/manifest.json`, which is keyed by spec unit, not by row). The flat pieces were the
**siege equipment** (`q_*` pieces: ladder sets, scaling poles, the ram, the siege tower, mantlets, the ammunition wagon), which `overlay.gd`
`_draw_siege_gear` draws as lines and polygons on the ground plane, so the oblique view squashed them onto the board; the wagon came from the
top-down prop sprites. Route (b), upright solids, was taken over new Blender spec units (route a): the procedural drawer is a handful of
polygons, the pieces are boxes and bars, and no atlas grows (the oblique pack is 12 MB for the web download; this adds none). New
`game/siege_gear_ob.gd` (view only, `sim/` and `campaign/` untouched, no hash, no lockstep input; the top view draws exactly as before)
projects each piece's metres to the board with the view's own constants (ground y x `OBLIQUE_COS`, height x `OBLIQUE_SIN` x px/m) and draws it
as an upright group at its ground point (`BoardView.up_xf`, as the markers): a planted ladder leans from its foot (`set_ladder_foot`) toward
the stretch (`ws_dir`) and its top clears the walkway (`sim.wall_h` + 0.9 m, poles + 1.6 m); a bundle lies at 0.2 m or rides at 1.7 m on the
carriers' shoulders; the ram is a shaded box with its hanging beam and iron head; the tower is a box `sim.wall_h` + 2.6 m high with storey
lines, its drawbridge down on the walkway when planted and a raised flap while it moves; a mantlet is a plank screen its panel line long with
seams and two props; a wrecked piece is low and dark with a cross; the wagon is a box with canvas hoops, wheels and its horses as blocks (its
stock bar stays flat). Faces are shaded by the key light and sorted far to near; pieces are drawn far to near too. Known: pieces are boxes, not
painted figures (the wagon sprite and the draft horses of the top view are not used in oblique); a burning piece keeps `_draw_fires`' flame over
its ground point; a tower's drawbridge face is behind its box seen from the south. `tests/oblique_siege_shot.gd` places the pieces by hand
before a wall (planted, on the ground, carried and wrecked) and saves three 1280x720 shots.

#### Siege equipment as models (as built, 2026-11-15)

The owner, from his phone, about the 3D battle view: "the siege pieces need a model, they look like a brown rectangle right now. Same with all siege
attack equipment". The models (`tools/battlekit/export_camp.py` "siege equipment", packed into `assets/battlekit_ob/camp3d.res` beside the camp's
pieces: the same swatch atlas and `game/camp3d.gdshader`) are drawn by `game/siege3d.gd` (view only; nothing under `sim/`, `campaign/`, `game/net/`;
no hash moves). `game/view3d.gd` owns it as `siege` (built after the kits; `refresh_kit` calls `siege.update`), and when it draws, `gear_mi` (the boxes of
`siege_gear_ob.gd` `build_mesh`) stays empty. Positions follow the box code line by line.
- **Pieces.** Mantlet: lengths of 2 m end to end along the sim's panel line (`q_len`, else `EQ_SCREEN_W`), stretched in z to fit, about one in three the
  dressed `siege_mantlet_b` (a stable hash of the piece and the index), each on its own ground height; wreck lengths when wrecked; carried 0.8 m ahead of
  its bearers, 0.25 m up. Ladder and pole sets: lying, on the shoulders (1.5 m back, the set's underside 1.45 m up), planted (each foot from
  `set_ladder_foot`, leaning `LADDER_LEAN_M` toward the wall, the top at the walk + 0.9 m, poles + 1.6 m; the nearer of the 6 / 9 m ladder or 7.2 / 10 m
  pole stretched along its length, the -y face to the wall). Ram: carried 2 m back. Tower: base, storeys stacked and stretched from 1.3 m to the walk's
  height, the top at the walk (its pennon in the side's colour: one MultiMesh a side), carried 1 m forward, planted at `eq_centre` facing the wall; the
  bridge up at 80 degrees while it rolls. Wagon: the wagon and one `siege_horse` for each living horse at the box code's places. Every wrecked piece is its wreck.
- **The planted bridge.** Down 4 degrees on the walk's height it cut through the merlons (the wall is 10 m thick, its walk 4 m with merlons 1.2 m high on the
  outer edge; the sim plants the tower's front a metre outside the face). It is stretched and pitched up so its far end rests on the merlons' top, 0.5 m in
  from the face (a ramp onto the parapet), by `BRIDGE_GAP_M`, `BRIDGE_REST_M`, `MERLON_H_M`.
- **Drawing.** One MultiMesh a model (TRANSFORM_3D), the camp's material (atlas, `faction`, `fire` and `glow` from the weather), shadows as the view's `shadows`.
  Transforms are one buffer written when the pieces' signature changes (a hash of the gear arrays, once a tick): no mesh is rebuilt. A full siege (6 ladder
  sets, 4 mantlets of 20 m, a ram, a tower, a wagon: 55 instances) costs 0.18 ms a rewrite. A burning piece keeps the overlay's flame over its ground point.
- **Fallback.** Models missing from the resource, `--no-siege3d` or `?siege3d=0`: the boxes as before. The top view and the oblique 2D view keep
  `overlay.gd` / `siege_gear_ob.gd`; not done: the pieces' own animation (the ram's swing, the bridge falling, men on the ladders' rungs).
- Tests and shots: `tests/siege3d_test.gd` (counts per model in every state, the fallback, the cost), `tests/siege3d_shot.gd` (the real 3D view before a wall,
  `--stage=planted|ground|carried|real`, `--burn`), `tests/siege_models_shot.gd` (the reference assembly).

#### Town models: the Spanish pilot (models only, 2026-11-15)

The owner, after the siege models: "you need to take a crack at the walls, buildings, and accessories in the cities, towns, and forts, while keeping
the time period and themes in mind" ("Gates and towers as well"). A survey of the 3D view (`~/.cache/sc_town/inventory.md`, 53 shots) found the kit's
69 meshes baked at 7 px a metre (blurred), one house set for every European West town, and the West's forts drawn as medieval crenellated walls. The
pilot is the Spanish town and fort; the other Caribbean themes and the Rome pack follow in the same way once the look is agreed.

- `tools/battlekit/export_town.py` (in Blender, loading `export_camp.py` as a module for its mesh class and helpers) builds the pieces and paints
  `town3d_albedo.png`: 8 x 8 swatches of 128 px (40 used), painted as a miniature is, in the kit's mask classes (UV2.x: 1.0 none, 0.7 roof, 0.4 plaster,
  0.1 accent; the palette's parts in grey), so a culture's palette colours a piece as it does the old kit's. UV2.y is a baked vertex occlusion.
  `fill` lays a swatch by the metre on any flat face (the face is cut along the swatch's grid, so barrel tile, courses and planks run unbroken at a
  true scale; a patternless swatch takes a random window a cell). `town3d_res.gd` packs `assets/battlekit_ob/town3d.res` (a surface a piece, the
  metadata "models": piece -> [surface, triangles, box]); the atlas is imported as lossy WebP with mipmaps (116 KB; the resource 455 KB).
- The frame is the kit's (`game/kit3d.gd`): x the piece's right, y up, the street front at -z, the footprint's middle at the origin, the foot 1.2 m
  into the board. The piece names are the kit's, so a piece replaces its old mesh by name.
- The Spanish set (28 pieces, 26,978 triangles): `house_hip_s` / `_m`, `house_gable_s` / `_m` / `_l`, `house_flat_s` / `_m` (limewashed walls on a
  painted dado, barrel tile or a flat azotea behind a parapet at the deck heights the sim's men stand at (3.2, 3.5 m), window cages (rejas), shutters,
  balconies, a climber, jars), `governor` (an arcade on the plaza, a gallery, an azotea at 7.0 m, a look-out, the arms, a flag in the accent),
  `church` (a nave under tile, buttresses, a bell tower with a small dome, a curved gable at the west door, an apse), `tavern`, `shop` (deck 3.8 m,
  an awning, goods), `store`, `warehouse`, `chandler`, `shack` (a palm-thatch bohio), `leanto`, `magazine` (a vault), `lowwall`, `stakes`, `stall`,
  `well`, `cart`, `barrels`, `crates`, `pier`; for a fort `fort_garita` (a sentry box corbelled from the parapet), `fort_gate` (a frontispiece round
  the sim's 8 m opening: pilasters, a round arch, an attic with the arms), `fort_flag`.
- `game/town3d.gdshader` is the kit's mesh shader with the baked occlusion (one sampler). `tests/town_models_shot.gd` is the models' viewer
  (`--keys=`, `--cul=4,6,7` for the palettes). Renders: `~/.cache/sc_town3d/`.
- Not done: nothing draws them yet (the wiring into `game/view3d.gd` and the fort's rows is the next step); no variants of a piece; the other themes.

#### The West's forts: the Spanish look (as built, 2026-11-15)

The owner asked for "the walls, buildings, and accessories in the cities, towns, and forts" with "the time period and themes in mind", and "Gates and
towers as well". A West trace fort was drawn with the Roman city wall's rows (grey ashlar, narrow merlons, 20-sided drums with a merlon ring, a box
gate). In the 3D view it now takes a Spanish colonial look (San Juan's El Morro, Havana's La Fuerza, San Juan de Ulua). View only: nothing under
`sim/`, `campaign/`, `game/net/`; the sim's thickness, walk, parapet, gates, towers and trace are the truth and no solid moves.

- **Which rows.** `BattleKit._fort_look()`: the 3D view (`BoardView.v3d`), a stone ring, `lay.west != 0` (the trace fort's walls are the only West ring), and
  `Fort3D.look_on()` (`--no-fort-look` / `?fortlook=0` bring the medieval rows back, models too). The Rome pack's walls, palisades, timber towers and a
  West town's stake palisade take the old code path (the shader's old branch is untouched: a Rome city wall before / after is pixel-equal outside the
  run-to-run noise). The oblique 2D view and the top view are unchanged.
- **Geometry** (`game/battlekit.gd` `_ob_fort_rows`, `_ob_drum_fort`): two more offset lines are mitred like the others (the batter's foot 1.2 m out, the
  cordon's front 0.2 m out). The batter is a sloped row (`_ob_slope`, custom.w 8..32: a top whose height falls by (w - 8) / 2 - 6 metres from its first
  line to its second) from the ground to 55 % of the walk, with a triangle cap (`_ob_tri`, custom.w 40) where the wall ends at a gate or a breach; the
  cordon is two chamfers and a front, 0.4 m high centred on the walk; the parapet is blocks of the view's 1.2 m with a top splayed 0.3 m, cut by embrasures
  (1.0 m inside to 1.6 m at the face, sill 0.55 m over the walk, cheeks slanted, one every 4.5 to 5.5 m over each clear bay, 1.5 m clear of a corner, a gate,
  a tower, a breach and a stair, the half width kept clear as well). The drums flare the same way, with a ring parapet cut by 4 to 6 slots on the outer arc.
  A fort's gate piece is a wall thick (no 0.5 m jamb overhang: the frontispiece stands on the face). Rows with a flag in custom.w never fade (the fade write
  would overwrite it: `ob_fade_update` returns for a fort).
- **Surface** (`game/battlekit3d.gdshaderinc` `ob_fort_col`, switched by the uniform `ob_fort` (x on, y the walk's height); the old stone code is not
  touched): a procedural lime render over coral stone, no new sampler (the include keeps 5; the town atlas's `render` / `coral` swatches would be a sixth
  on a procedure that is cheap and needs no UVs on a row): cream 0.87 / 0.82 / 0.69 under half the Spanish palette's stone tint, soft stains, dark streaks
  down from the cordon (noise, not tied to an embrasure's sill), coursed coral patches low down with darker joints, a damp foot; the cordon, cheeks, ends,
  sills and coping in pale dressed stone; the walk in warm flags.
- **Models** (`game/fort3d.gd`, owned by `view3d.gd` through `fort`, `_build_fort` and one `fort.update` in `refresh_kit`; `town3d.gdshader`, the kit's palette
  copied, palette 4): `fort_garita` at the sharpest salients (bastion tips, drums' outermost points), at most 8, none within 6 m of a gate, hidden over rubble;
  `fort_gate` on the main gate (`main` in the layout) scaled by walk / 6 in y; `fort_flag` on the platform's inner edge of the salient nearest the main gate.
  `BattleKit.fort_marks()` says where, from the rows' own mitre. `Town3D.force_off` removes the three models and keeps the rows.
- Tests: `tests/fort3d_test.gd`, shots `tests/fort_shot.gd` (the survey's script with `--gate=`, `--breach=`, `--bench=`, `--nomen`) and `fort_siege_shot.gd`;
  renders `~/.cache/sc_fort/`.
- Not done: the harbour sea wall (`lm_bast_wall` tiled with `lm_baluarte`) keeps its boxes with stretched brick; it would need its own run of wall rows
  (batter, cordon, a parapet with embrasures along the shore line) and the garita model in place of the landmark's sentry boxes. Streaks are not tied to the
  embrasures' sills. The West's sieges carry poles and a ram, no tower, so the tower's bridge was not met against the new parapet (it rests 1.2 m up; the splayed
  top is up to 0.3 m lower). A ladder planted where a garita stands passes in front of it.
#### Town models in the 3D view (as built, 2026-11-15)

The pilot's models (above) are drawn in the 3D battle view (view only: `game/view3d.gd` `_build_meshes` / `_fill_meshes` / `_town_row`, `tests/town3d_test.gd` and `tests/town3d_shot.gd` new; `tests/v3d_test.gd` accepts the `town:` MultiMesh keys; nothing under `sim/`, `campaign/` or `game/net/`, no hash moved).
- Which towns: a kit whose layout is a West town (`lay.west`, what `_build_west` places: Spanish, English, French, Dutch and the pirates, who share the Spanish models). The Rome pack's towns and the native towns (the `wring` lesson village included) keep the old kit's meshes for every piece, shared names too. A piece with no model (`longhouse`, `lm_*`, `cv_*`, towers, rocks) keeps its old mesh; so does every piece when `Town3D.ok()` is false (`--no-town3d`, `?town3d=0`, `Town3D.force_off`, a missing resource). A town's civic piece drawn as a landmark (`cv_church`) is unchanged, so the `church` model shows only where the plan places B_TEMPLE.
- One MultiMesh per model (named `town3d_<model>`, keyed `town:<model>`), one `ShaderMaterial` on `town3d.gdshader` whose parameters are copied from the kit mesh's material (`kit_tex` = `Town3D.tex`); it is in `mesh_mats` (the lamp follows) and casts shadows as the kit's meshes do. The cards are hidden as before (the instance stays in `km["inst"]`); a fallen house is skipped before the model is chosen, so its model goes with it and the rubble is drawn as today.
- Variants: a building takes one of `Town3D.variants(piece)` by a stable hash of its lot's place (an independent hash from the palette's). In `west_town`: house_flat_m 6 / 8 / 1 (base / .b / .c), house_flat_s 4 / 8 / 5, house_gable_s 2 / 0 / 5, house_gable_m 1 / 2 / 3, house_hip_s 3 / 1.
- Fit, not stretch: the new model's x and z extents (the skirt ignored) are fitted into the footprint the old mesh covered (its bounds times the old scale) uniformly by the smaller ratio, clamped to 0.85 .. 1.2, y scale 1.0 (the decks are the sim's); the model's footprint centre is put on the old instance's place with its yaw, so the street side and the ground height are the old ones. Lowwall, pier and stakes (laid end to end) take their length from the old run (0.5 .. 2.0) and the width by the clamp. In the Cartagena town (162 instances) the mean scale of a house kind is 0.85 to 0.93, 67 sit on the 0.85 clamp (the old meshes were bigger than their lots) and none on 1.2.
- The men on a roof: the old mesh's deck scaled with its lot (`held_dm = DECK_DM * sy`); a new model's deck is the sim's height at y 1.0, so `_town_row` sets `held_dm` of a held building to `DECK_DM` unscaled (`soldier_layer.gd` reads it).
- Colour by house: a building takes the town's palette (the instance's culture, 4, 6 or 7 as `_build_west` hashed it) 60 %, each of the other two 20 %, by a hash of its lot's place; `church`, `governor`, `magazine`, `warehouse` and every prop keep the town's own.
- Cost (Cartagena wide, High, this desktop): the kit's meshes in one pass 243 k triangles before, 340 k after; frame time about 5 ms either way (vsync off); the whole frame's primitives 0.92 M before, 1.21 M after (the lamp's shadow passes included). The town's total is over 250 k: a far-distance rule is proposed, not built (draw the old kit's meshes, or a variant-free model, past about 150 m camera distance, or drop the smallest props past it).
- Not done: the other themes' own models; the fort pieces (another pass); a device look; the `church` and landmarks.


#### Plants as models (as built, 2026-11-16)

The 3D view's plants are the town resource's `pl_*` models in place of the camera-facing cards (view only: `game/plants3d.gd` new, `game/plant3d.gdshader` extended, `game/view3d.gd` `_build_plants` / `_build_plant_yards` / `apply_quality`, `game/tree_layer.gd` keeps `cover3d`, `tests/plants3d_test.gd` and `tests/plants3d_shot.gd` new; nothing under `sim/`, `campaign/` or `game/net/`, no hash, golden or pin moved; the owner on the Spanish pilot: "I like the look of the buildings very much, I think we will need to add a pass to the terrain and vegetation after this, especially in towns"). Run it with `-- --quality=high` in a test: the plants are off on Graphics Low.
- Trees: every tree of the tree layer's `data3d` (same places, same count, the woods' extent the sim's) is one instance of a model, a MultiMesh per key (`plants3d_<key>`, TRANSFORM_3D, custom data r culture 0, g fades over men, b shade, a sway). Species from the card's kind and shade (`Plants3D.species`): West (West pack, a West town, `--tropic`) palm a / b -> `pl_palm_a` / `_b` (a palm of radius under 1.7 m: `pl_palm_c`), broadleaf a / b / c -> `pl_broad_a` / `_b` / `_c`, bush a / b -> `pl_bush_a` / `_b`; Rome pack broadleaf a and c -> `pl_oak`, broadleaf b -> `pl_olive` on Arid and Dry (else `pl_oak`), pine a -> `pl_pine`, pine b and the cypress kind -> `pl_cypress`, the olive / scrub kind -> `pl_olive` (its bush slots stay bushes in the woods, are olives in the orchard rows). Scale: the crown radius (half the larger of the box's x and z) to the tree's radius in metres, one scale for x and z, clamped 0.55 .. 1.6, held under a 15 m height; y is that times 0.9 .. 1.1; a cypress counts a crown of 1.5 m (its box is 2 m across and 11 m tall: the plain rule made 17 m giants). The yaw and the jitters are hashes of the place (`Plants3D.hf`), so a tree stands the same at every build. They stand at `BoardView.ground_m`.
- Light forms: more than 900 trees on the map, every tree, bush and cover bush is its `.lo` key. The wooded 560 m field map (2,504 trees) is 679 k triangles a pass with them (the cards were 5 k); Cartagena (69 trees) full forms, 50 k a pass with its maize, 13 k without. Over 500 k a pass: not built; proposed rule: past about 1,500 trees draw the trees beyond a camera-size distance as the old cards (a mixed list, the cards turn with the camera) or add a third form `.lo2` of about 60 triangles for the far trees.
- Far forms (added at the merge, 2026-11-16, by the main session): `.lo2` of every tree and bush (32 to 72 triangles: a three-sided bole run up into the crown, three coarse lumps closed by one triangle a side top and bottom, six flat fronds on a palm). `LIGHT_OVER` is 700 trees (`.lo`), `FAR_OVER` 1,100 (`.lo2`), so the trees stay near 250 k triangles a pass at the most; the 2,504-tree field map draws its far forms. Open: a wood that big wears its far forms close up as well; forms by distance (the trees in chunks with visibility ranges) would fix that.
- Tiers by the zoom (2026-11-16): a map with more than `LIGHT_OVER` (700) trees draws its trees, bushes and cover bushes in three tiers by `cam_size` (the camera is orthogonal, so the zoom, not distance, is the measure): FAR (`.lo2`, one MultiMesh a key over the map), MID (`.lo`) and NEAR (full forms), the last two in square ground chunks of `CHUNK_M` 32 m (one MultiMesh per chunk and key with a tight box, so off-screen chunks are culled). `Plants3D.set_zoom(cam_size)` (called by `view3d.sync_camera`) shows one tier by a parent's `visible`, with an 8 % hysteresis; same place, yaw, scale, shade and sway in every tier. `FAR_OVER` is gone; fewer trees: unchanged.
- Thresholds: `T1` 44 m (NEAR at or below), `T2` 62 m (FAR above), measured on the 2,504-tree wooded field map by `visible_tris(rect)` (chunks meeting the camera's ground rectangle, the untiered tufts and ferns included) at the worst place of a 20 m grid, at the lowest tilt (25 degrees) on a 20:9 screen: NEAR at 44 m 248 k triangles a pass, MID at 62 m 242 k, FAR 171 k over the whole map. The wood is dense, so the bands are narrow; at the default 40 degrees on 16:9 the same 250 k allows NEAR to about 55 m and MID to about 95 m (retune `T1`, `T2` with `tests/plants3d_test.gd -- --sweep`).
- Shader (`plant3d.gdshader`, the town shader plus): wind sway, `sway_k` 0.012 + 0.11 x the weather's wind (m at 12 m high, the height squared over the foot, none at the foot, a steady lean downwind of the wind's size, each plant on a phase of its place); a shade of +-12 % per plant; the season's grade (`wx_veg`); snow on every face that looks up (the town shader's); the canopy cut away in a Bayer dither over men standing under it (the tree layer's occupancy texture, the cards' rule: 38 % of the pixels kept where the cells are occupied, only above 1.8 m so the trunk stays, none in the lamp's shadow pass; the card was alpha 0.35 + 0.65 x 0.28); alpha-cut shadows keep the fronds' shape; plants receive shadows. A second sampler (`occ`; 2 of 14).
- Cards stay on Graphics Low (`apply_quality` drops the models, shows the cards again mid-battle), with `--no-plants3d` / `?plants3d=0`, `Plants3D.force_off`, `Town3D.force_off` and when the resource lacks the models; when the models draw the cards are hidden (`tree_mmi.visible` false) and the ground's `crown_discs` is set to 0.0 (1.0 with cards; the parameter is the ground pass's).
- Cover (High): the tree layer's cover buffer (`cover3d`): tufts -> `pl_tuft_a` / `_b`, scrub and bushes -> `pl_bush_a` / `_b` (one in three `pl_agave` on Arid and Dry), reeds -> `pl_reed`. Undergrowth (High): `pl_fern` and `pl_tuft_b` one per 50 m2 of the 4 m cells with density where the drawn wood mask is above 0.5, off road, plaza, field, water, ditch, urban and obstacle cells, thinned evenly to 700. Yards (a West town): about one house in four wants a `pl_banana` or `pl_palm_c`, one in ten a `pl_palm_b`, 2.2 to 3 m past the rear wall (the rear is the side opposite the door: `i_e` turned, found in the shots), off streets (their width), plaza, road, water, and 2 m clear of every obstacle cell; only about 8 of ~16 wanting houses on Cartagena have such a spot. Maize (High, West): `pl_maize` rows along each crop field's own direction (1.3 m between rows, 1.0 m along, 0.2 m jitter, 12 % empty, 1.5 m in from the edge), capped at 5,000 evenly (Cartagena 1,860).
- Counts: Cartagena trees 69, cover 493, yards 8, maize 1,860, build 14 to 43 ms; the wooded map trees 2,504, cover 1,274, undergrowth 688, build 55 ms.
- Not done / open: no device look; the olive's leaf is a pale grey-green; reeds in a river's shallows stand in the water as the cards did; a Rome town has no yard plants or maize; the crown discs are still drawn until the ground pass reads `crown_discs`.

#### Dressing the West's towns and forts (as built, 2026-11-16)

View only (`game/dress3d.gd`; `sim/`, `campaign/` and `game/net/` untouched). The twelve small dressing models of `town3d.res`, a MultiMesh a model (`dress3d_<model>`, the town models' material, in `mesh_mats`), built once after the kit and the plants (`view3d.dress = Dress3D.make(self)`), rewritten when the kit's rows change (rubble). Every place is a hash of the map's places (`Plants3D.hf`; no random numbers, no clock), so a town is the same on every client and every build. Each item stands on `BoardView.ground_m` under its origin (a gun adds the walk's height `hm`, as `Fort3D` does a garita).
- Where: West towns and forts only (`lay.west`); a Rome-pack town and the native towns draw none. Off with Graphics Low (`apply_quality` frees the node and resets the kit rows so the well returns), `--no-dress3d` / `?dress3d=0`, `Dress3D.force_off`, whenever `Town3D.ok()` is false. Cap 120 items a town.
- Legality (the same rule as the yard plants, on the whole footprint = the model's box + 0.5 m, sampled a metre apart): every sample on open ground in the sim's obstacle grid (no building, wall or prop), no 4 m cell flagged road, plaza, field, water or ditch, outside the plaza's square + 1.5 m, farther than a street's half width + 2 m, 1.2 m off every yard plant (`Plants3D.yard_pts`), not overlapping an item already placed.
- Yards: one house in three (`house_*` pieces only, by a hash of the lot) takes one of yd_oven, yd_beds, yd_coop, yd_line, yd_trough (by a hash), 0.8 m behind the rear wall (found as the plants find it) and further back and aside until a spot is legal (49 tries, else none). Oven and coop turn their -z to the house; the others take a hashed quarter turn. A yard with beds or a coop gets one or two yd_fence along its back, each on the same rule. The pick is a third of the houses; the placed share is lower where the back ground is flagged field or road (Cartagena 13 items and 5 fences from 81 houses, Havana 6 and 2 from 74).
- Plaza: the kit's `well` is not a sim prop (nothing is blocked there: `mapgen` stands props only as street goods), so the plaza's centre piece is `_plaza_piece(lay, centre, sim)`, the nation hook (Spanish rule until the national sets are wired): well 40 %, pz_rollo 30 %, pz_cross 30 % by a hash of the town; pz_fountain only in a level 3 town and only where the sim blocks its whole 5 m box, which it never does, so the fountain is never drawn. `view3d._fill_meshes` leaves the kit's well out when `Dress3D.well_replaced` says so. Up to four pz_bench, one a side, on the paving inside the kerb (`KERB` 1.1 m), facing in, no street within 4 m, 5 m off a stall. Nothing else stands on the plaza's open ground. The cross (3.4 m) and the rollo (2.6 m) are bigger than the well's footprint and stand on ground the sim does not block, like the well.
- Forts (those `Fort3D` dresses: `fort_marks()` not empty): 2 to 4 ft_shot on the parade, one to a side first, 1.5 to 3 m inside the inner wall foot (wall thickness / 2 + 1.5 .. 3 from the centre line), inside the ring, 8 m from a gate, 3 m (+1.5) from a stair, 10 m apart. A pile is left out where the sim's rubble lies under it (checked each time the kit's rows change). Guns removed 2026-11-16 (the owner: "Remove the decorative ones, we should only have usable weapons"): no ft_gun is placed any more (the model stays in the pack); the piles' places did not move.
- Cost: Cartagena 32 items (13 yard, 5 fence, 1 plaza piece, 3 benches, 2 shot piles, 8 guns; 8,810 triangles a pass, 25 ms to build), Havana 20 items (5,026 triangles). Tests: `tests/dress3d_test.gd` (also `-- --quality=auto --soldiers=gpu --midlow`, `-- --quality=low`).
#### Town models by the nation that built the town (as built, 2026-11-16)

A West town draws the model set of the nation that BUILT it, not of its holder today (view only: `game/town3d.gd` `nation_prefix`, `key_for`, `nation_off`; `game/view3d.gd` `_town_row`, `_town_lm_row`, `town_variant`; `tests/town3d_test.gd`; nothing under `sim/`, `campaign/` or `game/net/`, no hash moved).
- Prefixes: the region's STARTING owner in the campaign pack's data (`CData.FACTIONS[f]["regions"]`): `england` -> `en_`, `france` -> `fr_`, `dutch` -> `nl_`, `brethren` -> `pi_`; `new_spain`, `tierra_firme` and every other faction, no prefix (the Spanish set). West pack: English `port_royal`, `sevilla_jamaica`, `belize`; French `leogane`, `new_orleans`; Dutch `port_of_spain`, `cumana`; pirate `port_de_paix`, `trujillo`.
- How the view knows the region: the battle carries none, but the city record (`sim.map_info.city`, `k.lay`) carries the settlement's battle-map seed, which a campaign fixes for good (`CState.default_city_seed(r)`); `Town3D.nation_prefix(city)` finds the one region of the loaded pack with that seed. No match (a custom scenario, a lesson, the Rome pack, an ambiguous seed) is no prefix. The shot and the test therefore keep the campaign's own city seed (`town3d_shot.gd --seed` gives the old hashed one).
- `Town3D.key_for(prefix, name)` is the prefixed key when the pack has it, else the plain one: a nation with no models yet (French, Dutch, pirate today) looks as the Spanish set, and props (`well`, `cart`, `barrels`, `stall`, `pier`, `lowwall`, `stakes`, `shack`, `leanto`, `magazine`) stay shared. The variant of a house is chosen among the variants of the key drawn (`en_house_hip_s`, `.b`, `.c`) by the same lot hash. The fit rule, palette, deck fit (`DECK_DM`) and card hiding are those of the Spanish pieces; the kit's piece names do not change, so `plants3d.gd` is untouched.
- Switch: `--no-nation3d` / `?nation3d=0` / `Town3D.force_nation_off` (then `Town3D.reset()`) give every town the Spanish set.

#### Town models by the builder culture (Rome pack) and the native towns (as built, 2026-11-16)

The Rome pack's cities and the West's native towns (the oppidum kit) draw the pack's `ro_` / `gr_` / `pu_` / `ce_` / `it_` / `mi_` sets (view only: `game/town3d.gd` `cult_prefix`, `key_for_culture`, `culture_off`; `game/view3d.gd` `_build_meshes` (`km["cult"]`), `_fill_meshes`, `_town_row`, `_town_lm_row`; `tests/town3d_test.gd`; nothing under `sim/`, `campaign/` or `game/net/`).

- The prefix: the Rome pack by the culture of the building, the kit's own `i_cul` (LATIN 0 `ro_`, GREEK 1 `gr_`, PUNIC 2 `pu_`, CELTIC 3 `ce_`; the per-building style already resolved by `bstyle` / `hstyle`, so a Greek quarter keeps Greek houses), a landmark by the kit's founding culture; a West native town by the region's starting owner as for the nations (`Town3D.nation_prefix(lay, true)`: `itza` -> `it_`, `miskito` -> `mi_`). A lesson or custom scenario that names no region has no prefix and keeps the old meshes.
- No Spanish fallback: `Town3D.key_for_culture(prefix, name)` is `prefix + name` when the pack has it, the plain key only for the seven landmarks (`lm_acropolis`, `lm_byrsa`, `lm_cothon`, `lm_euryalus`, `lm_greek_temple`, `cv_itza_temple`, `cv_maya_pyramid`), else "" and the piece keeps its old kit mesh (a Roman `shop`, `well`, `tavern` is never the Spanish model). A landmark with no old mesh takes its footprint from `battlekit_atlas2.FOOT`.
- The fit, the variant by lot, the palette value, the deck fit, the card hiding and the door flip of a Rome house (`_street_flip`) are as for the West towns.
- Switch: `--no-culture3d` / `?culture3d=0` / `Town3D.force_culture_off` (then `Town3D.reset()`) give these towns the old meshes; `--no-town3d` still turns every model off.

#### The palisade gate's slab and the outcrop boulders (as built, 2026-11-16)

View only (`game/battlekit.gd`, `game/town3d.gd`, `game/view3d.gd`; `sim/`, `campaign/` and `game/net/` untouched, no hash or pin moved).

- The palisade gate: the passage floor row of `_ob_gate_rows` (`_ob_prism(... WK_CAP, WK_RAMP, dw, 0)`) was a flat top row of kind 7 (`WK_RAMP`); in the timber shader (`game/battlekit3d.gdshaderinc`, `kind < 4.5 || (tim && kind > 6.5)`) a kind-7 row is a vertical face whose height is the quad's second-line y, a pixel value, so an 8 m wide slab rose off the top of the screen on every Rome-pack palisade gate. Fix: a timber gate (`_timber`) writes no passage floor row (the passage is the ground; a stone gate keeps its floor); the timber stairs and ramps, which carry a real height in that row, and the West's `_ob_stairs` are untouched (stone gate, timber ramp and level-2 shots identical to the pixel). `tests/town3d_test.gd` fails when a palisade gate (Arverni and Latium, level 0) has a `WK_RAMP` row in its gate rows.
- Outcrop boulders: every `rock_a` / `rock_b` / `rock_c` instance of a kit (field battles of both packs, towns, sieges: any kit that holds one) draws as the pack's `rk_a` / `rk_b` / `rk_c` (`View3D._rock_row`, `ROCK_KEYS`), in the `town3d_rk_*` MultiMeshes with a material built like the town's (`_build_meshes`: `km["tmat"]` when the kit has no town material). Fit: one scale in x and z that takes the model's larger horizontal box side to the larger side the old piece covered (its mesh bounds times the row's scale), clamped 0.4 .. 2.5 (`ROCK_FIT_LO/HI`); the model's footprint middle on the instance's place, the kit's hashed yaw; y scale = the kit's height scale (`i_hs`, the sim's outcrop height / 2.2, 0.5 .. 1.6) times that fit scale, so a 4 m outcrop stands about 4 m (the first reading, the old top over the model top times the height scale, made a 4 m outcrop 6.2 m: the old rock meshes are taller than their 2.2 m nominal). The old card and mesh are not drawn (the instance stays in `km["inst"]`, so `_hide_cards` hides its card). Gate: `Town3D.rocks_on()` = the town models loaded, not Graphics Low, the three models in the pack, not switched off; Low and the top / oblique 2D views draw the old pieces unchanged. Switch: `--no-rocks3d` / `?rocks3d=0` / `Town3D.force_rocks_off` (then `refresh_kit(true)`). Tests: `tests/rocks3d_test.gd`.

### Pass 4, painted figures (as built, 2026-10-30)

Art half (`tools/`, the two sheet sets, one loader in `game/kit_ob.gd`); `sim/` and `campaign/` untouched, the generated tables did not change.

- **Passes.** `build.py` renders two more passes a frame beside shade / mask / pat: `nrm` (camera-space normal * 0.5 + 0.5, a material
  override with a Vector Transform world to camera) and `id` (R part id = the mesh object's index in name order, G 255 on metal parts
  (`m_metal`, `m_bronze`), B view depth over 26..34 m). Both are hard: filter 0, one EEVEE sample, no dither (with the default dither the id
  had +-1 noise), so a pixel is one part. `--no-aux` skips them. The three old passes are pixel-identical (checked on heavy_swords; the
  old pipeline itself shifts a few noise pixels between runs in a handful of frames, as before). Cost: top-down about +40 %
  (all 48 units 3 min), oblique 48 units in 4 parallel processes about 16 min wall.
- **The paint** (`pack.py`, `paint_frame`, numbers in `PAINT`; `--no-painted` packs today's sheets; on by default when the passes exist),
  inside the silhouette only: (a) **black-lining**: where the part id steps between 4-neighbours, the farther part's pixel (greater
  depth, ties by id) is multiplied by 0.55; (b) **edge highlights**: x1.35 with a warm tint (1.05, 1.0, 0.90) on the top row of the
  silhouette, on the left / top rim of the nearer part of an id step when its normal faces the key (n.L > 0.2), and on a lit facet (n.L > 0.55)
  beside a facet 0.30 less lit (a bevel's rim); (c) **varnish**: the lobe of n.H (H = half vector of the key (-0.55, 0.60, 0.75) and the view),
  starting at 0.90, squared; gain +25 % on the lit side, +65 % and a +40 white lift on metal parts; (d) contrast x1.10 about mid grey and
  saturation x1.10 first. **Recolour.** The game does `rgb = shade * (rest + team)`, team parts being white in the shade sheet, so a
  highlight on a team part cannot exceed the white: team pixels lose 8 % x their team weight before the paint (the highlights climb back to
  white, +8.7 %); the mask sheet is unchanged (the highlight is in the shade, so it takes the faction colour with it, a lighter faction
  colour, not a white glint). Lines and highlights are in the shade, so they survive every palette.
- **What differs from the plan.** No flock (the other agent's). No depth pass of its own beyond the id's B channel. The lines are 1 px at
  the sheets' resolution (24 px/m), so on the 1x top view they read as texture; the oblique view's larger figures show them.
  The varnish is on the shade, not a second map: a glint cannot be recoloured, so it is as team-coloured as its part.
- **Sizes** (PNG bytes, shade; mask and manifests unchanged): top-down atlas 980,924 -> 1,026,929 (+4.7 %; against an unpainted re-render of the
  same frames 948,909, +8.2 %); oblique atlas 6,209,098 -> 6,719,382 (+8.2 %, 4096 x 5248; the sheet set 9.7 -> 10.2 MB, +5.1 %). No
  posterising needed. `git diff --stat game/` shows only `kit_ob.gd`: the frame rects and anchors are as committed.
- **The turned houses.** `tools/battlekit/build.py --oblique` also renders `__y2` and `__y6` (yaw 90 / 270, the same camera) for every
  piece whose footprint's long side / short side > 1.2 and whose long side is at least 1.5 m: 52 pieces, 104 renders. `pack.py
  --oblique` packs the 86 whose piece the atlas list holds: 274 sprites, 2048 x 2496 (was 188, 2048 x 1920), albedo 5.6 MB, nrm 1.2 MB, low 1.7 MB, 8.3 MB in all. Key numbers are
  the yaw in 45 degree steps: y2 = counter-clockwise seen from above, the piece's local +x pointing north and its outer face west; y6 the
  opposite. `KitOb.yaws(name)` lists the yaws a piece has, `KitOb.index_yaw(name, yaw_deg)` picks the nearest. **Open:** the shader's tables
  hold 192 sprites (`ob_krect[192]`, `ob_kanch[192]`; `KitOb.MAX`): the loader loads y0 / y4 first, so today only 4 of the 86 turned sprites fit and the rest
  wait until the shader's arrays and `MAX` grow to 288 or more and `battlekit.gd` calls `index_yaw` (see the STATUS row).
- **Preview.** `pack.py --contact` (top) and `preview/ob_contact.py --sheets DIR` (oblique, a folder of the same layout) for before / after.
- **Open.** The owner's eye on the line weight and the warm edge; the mirrored E / NE / SE figures have their highlights on the right
  (flipped with the sprite); the elephant's many small parts get busy lines; a 6-bit posterise stays available if the on-demand pack grows.

### Pass 5, furniture and motion (as built, 2026-10-30)

The plan's item 5 and the leftover "trodden-ground squares"; view only (`sim/` and `campaign/` untouched, `git diff --stat sim/ campaign/` empty).
Built in this order, each shot in both views.

- **0. The squares round the West houses.** **Differs from the brief:** the dark squares are **not** the terrain shader's trodden-ground mask.
  With `--no-kit` they vanish and with `trod = 0` in the shader they stay: they are `city_streets.gd`'s *lane zone* (the free ground within
  `LANE_GROW` 3 m of every footprint, painted at 0.5 m cells in "a warmer, darker earth" with a darker rim on the zone's edge cells), the sprite that
  lies under the kit in both views. Fixed there: in a West town the yard is lighter bare earth (0.62, 0.50, 0.35, was 0.56, 0.44, 0.31), the rim darkening is
  gone, and its **alpha follows the depth** in from the yard's edge (`_depth`, a rounded rectangle per footprint, the largest where yards overlap,
  `LANE_FEATHER` 6 cells = 3 m: smoothstep, x 0.85-1.15 by the cell's noise, at most 0.8), so the yard fades out at its rim and has no cell edge at
  zoom 2. The terrain's own mask was softened as asked too (`_soften_trodden`: the G channel blurred over a 3-cell box twice before the bilinear
  sampler, `trod_soft` in the shader: bare earth warmer and mixed 0.6 with the ground, a value-noise wobble 0.5-1.4 on its strength, so half as dark), a subtler
  change, since the splat ground under a town is mostly the street texture. Both views (the top view's old black footing round the houses fades the same way).
  The owner still reads "a yard round the house": about 3 m of earth round each building, strongest at the wall.
- **1. The brass ruler** (`game/brass_rule.gd`, drawn by `overlay.gd`). The deployment line (the player's zone's four edges, ticks from each corner; the
  enemy zone keeps its thin red line) and the **full range ring** of a selected missile unit or battery (a battery's firing sector keeps its coloured
  edges and arcs: they carry information) are a band 0.8 m wide (never under 5 screen px): a soft contact shadow to the lower right (two
  translucent passes), a dark brass edge, the brass body (0.94, 0.65, 0.17), a thin bevel highlight shifted to the upper left (the lamp), cut into
  pieces of at most 8 m so it follows the hills through the lift (the overlay's own `SEG_M`). Engraved ticks every 10 m from the outer edge inward
  (0.5 of the band; 0.78 with a small number every 50 m on the deployment line, in metres from the corner, left out when closer than 5 screen px / 26 px
  for the numbers); a ring's numbers would be lengths along the circle, so it carries one label "140 m" at its top instead. A ring with no ammunition is the
  same rule in pewter. The deployment fill stays. Checked on grass (custom battle) and sand (siege_city) at the fit and at zoom 2, both views: the dark edge
  and the saturated orange keep it legible on sand. **Open:** ticks on a ring are along the arc from east, not from the unit.
- **2. Cotton smoke** (`gun_smoke.gd`, `overlay.gd`). The four cloud tiles are re-baked: each is 2 to 4 round lobes (3, 2, 4, 3) as a smooth sum of soft
  discs with lumps from noise, a silhouette soft all round (alpha = smoothstep of the field, no hard edge), shaded from the field's slope with the lamp
  upper left, an underside shade per lobe (weighted by its share of the field), a darker core, a grey-blue shade against a warm white light. The tile
  atlas is one texture as before, so the gun smoke still batches. The **fire smoke, a blast's cloud, the ruin dust, the dust kick, a chip's dust and
  the burning columns** draw the same tiles (`GunSmoke.tuft`, tinted, instead of `draw_circle`) and stand up in the oblique view as before; the long-fire
  haze, blast rings, sparks and the flash are as they were. Both soldier data paths and Low use the same atlas (the shading is baked in, so Low has no extra
  work); the atlas is baked in the overlay's first frame, not in the frame that draws the first puff.
- **3. The dive onto the table** (`game/table_motion.gd`, `Battle.dive`). Set by every screen that opens a battle for a player (the scenario / siege /
  custom starts in `main.gd`, the campaign's Fight and the live co-op start in `campaign_screen.gd`): the camera starts at 0.35 of the fit centred on the
  field (the wood and the board's edge show), drops to the fit over 1.2 s (ease-out cubic on the zoom taken geometrically, the position linearly) and the HUD
  (a `CanvasModulate` on its layer) fades in over the last 0.4 s. A tap or a key skips it to the end and is not an order; the sim does not step during it. The top view dives the same
  way (the tilt is not animated: the oblique camera is baked into the sheets). `[video] battle_dive` (default on; Options "Motion / Still", see ui.md) and
  `--no-dive` turn it off. **No dive** under any command-line aid (`--shot`, `--frame-stats`, `--skip-ticks`, `--zoom`, `--cam`, `--cam-unit`, `--select`,
  `--pause`), in benchmark mode, for a non-interactive battle, and **in any test script**: `TableMotion.allowed()` also needs a current scene, which `--script` runs
  lack (`TableMotion.force` overrides it for `tests/table_motion_test.gd`). `--dive-hold=S` holds the dive at S seconds for the strip of shots.
- **4. The die on the auto-resolve** (`game/campaign/die_roll.gd`, `campaign_screen.gd _roll_die`). When the resolver finishes, the progress bar gives
  way to a wooden die (a rounded face with a grain, a bevel and the icon engraved) that tumbles across the dialog for 0.9 s with a decaying bounce and a soft
  shadow, flips five times (the front face squashes as the next comes over its top edge) and settles for 0.45 s on the face the **rules** gave this player:
  a laurel (`victory`) for a win, a broken shield (`broken_shield`, new in `ui_icons.gd`) for a loss, crossed swords (`battles`) for a draw (or no
  seat); then `_apply_battle` runs and the result shows as before. The faces on the way are a fixed order counted back from the result, nothing random, and the
  result was applied by the rules before the die rolled; the die only shows it. A tap or a key skips to the settled face. Off with the setting and in tests. No die for the AI's battles
  (they resolve inside `cturn`, there is no screen) nor for a **sea** battle's instant auto-resolve (no dialog to roll in: open).
- **The setting.** One row, one capsule, shared with Battle view (`options_rows.gd _beside` joins a third control; on the narrow layouts the capsules are a wrapping flow):
  the Options page still does not scroll at 1024 x 576.
- **Cost** (3 runs each, before = HEAD 64c97c2 in a scratch copy, after = this tree, seed 7, tick 600, `--disable-vsync`, high; the smoke case is siege_city
  at tick 3000 with `--ai-both`, zoom 2, `--cam-unit=11`). The machine's load average was 15 to 20 on 16 cores (another agent's harness), so the frame
  means swing +-2 ms between two runs of the same build (an after of 25 ms and a before of 20 ms in the same pair); the render times were taken
  with a temporary `viewport_set_measure_render_time` read in `_frame_stats` (not kept) because the GPU time is not shared with that harness, and they scatter
  +-0.5 ms. **Result: no systematic cost.** The deltas of the nine of ten rows within -1.1..+0.7 ms have both signs; the one over the +0.15 ms line, bench_4000_hills
  at the default fit, oblique (+0.68), is one pair where the after run met a 25 ms load spike (the other two pairs: after lower than before in the top view and
  equal at zoom 2). The expected cost is nil: the terrain's new branch runs only where the trodden channel is set (`trod_soft && v.g > 0.02`), the brass ruler draws
  only in a deployment and for a selected shooter, the cotton tiles replace circles one for one, the smoke atlas is the same size. **To redo on a quiet machine.**

  | case | zoom | view | GPU render ms (before / after) | CPU render ms (before / after) | frame mean ms (before / after) | render GPU + CPU delta |
  |---|---|---|---|---|---|---|
  | bench_4000_hills | default | oblique | 4.52 / 4.75 | 6.27 / 6.71 | 15.19 / 16.79 | +0.68 |
  | bench_4000_hills | default | top | 4.23 / 4.34 | 6.40 / 6.45 | 15.37 / 16.19 | +0.16 |
  | bench_4000_hills | 2 | oblique | 4.15 / 4.04 | 5.90 / 5.88 | 13.99 / 13.68 | -0.13 |
  | bench_4000_hills | 2 | top | 4.05 / 3.85 | 5.91 / 5.71 | 13.64 / 12.74 | -0.39 |
  | west_town | default | oblique | 2.07 / 2.23 | 3.59 / 3.75 | 8.25 / 9.07 | +0.32 |
  | west_town | default | top | 2.06 / 1.83 | 3.72 / 3.34 | 8.59 / 7.31 | -0.61 |
  | west_town | 2 | oblique | 2.15 / 2.19 | 3.55 / 3.38 | 8.16 / 8.18 | -0.12 |
  | west_town | 2 | top | 1.78 / 1.80 | 3.14 / 3.15 | 6.85 / 6.70 | +0.04 |
  | siege_city, 3000 ticks, guns | 2 | oblique | 1.71 / 1.47 | 5.05 / 4.15 | 8.92 / 7.51 | -1.14 |
  | siege_city, 3000 ticks, guns | 2 | top | 1.31 / 1.29 | 3.34 / 2.88 | 6.35 / 5.65 | -0.48 |

- **Open.** The die's faces are drawn flat (a 2D flip), not a rolled 3D cube; a sea auto-resolve has no die; the dive's tilt is not eased (the camera is baked);
  the dive and the die are not yet on the phone (Tab S7, the web build); ring ticks start at east; the lane zone's "yard" of a **non**-West town is unchanged
  (Rome's cobbled lanes keep their rim); the first top-view shots of the smoke at Low were not compared.

### Pass 6, the hills (as built, 2026-10-30)

The owner: "Now that the cities are oblique the hills feel a bit flat on the battlefield", and on the rocks: "They feel placed down instead
of part of the landscape." View only: `git diff --stat sim/ campaign/` is empty, no hash, no lockstep input. The hills stay foam steps on a
table (the felt, the flock and the resin water are untouched), not a terrain renderer. Code: `game/board_view.gd` and
`board_view.gdshaderinc` (the field, the exaggeration, the inverse), `game/terrain_nodes.gd` (new: the 2 m height nodes, one copy for the
terrain texture and the lift field), `game/terrain.gdshader` (steps, shadows), `game/ground_depth.gdshader` (new, the crest ghost's pass),
`game/kit_occluder.gd`, `game/battlekit.gdshader` / `battlekit.gd` (rocks sunk), `game/land_layer.gd` (earth skirt and halo),
`game/tuft_layer.gd` (tufts at a rock's foot), `game/soldier_layer.gd` (one line), `game/menu/options_rows.gd` (the crest capsule).

- **1. The exaggeration.** `BoardView.HEIGHT_EXAG = 1.4`, folded into every lift value (`lift = (h - base) x px_per_m x OBLIQUE_SIN x exag`,
  the coarse grid and the fine field alike), so every layer that meets the ground through `ob_board` / `to_board` / `near_px` meets it
  exactly: figures, trays and bases, the kit, the walls' mesh, the overlay's marks, trees and tufts, the missiles' arcs (they ride the
  ground under both ends, their own arc height is not terrain) and a wall walk (its height is above the ground, not the terrain's).
  Nearness (`near_px`, `ob_near`) uses the drawn height (lift / OBLIQUE_SIN), so what hides what matches the picture. The top view never
  reads it (no lift there); `--height-exag=` overrides it for a run. **Differs from the brief:** nothing; the arcs' own height and the
  walk's are not scaled (a figure's height is a figure's, not the hill's).
- **2. The fine field.** `BoardView._build_fine`: the terrain's 2 m height nodes (`TerrainNodes.build`, the same cubic interpolation of the
  sim's 4 m heights the ground texture uses; **2 m, not 4 m**: the field of bench_4000_hills is 281 x 301 nodes, the largest map 2 m
  keeps under 1,100 nodes a side, past that the builder takes every second node) as a **half-float texture (R16F, converted from R32F
  natively; half floats are filterable in WebGL2 without an extension)** read with `textureLod(ob_ftex, uv, 0)`: one bilinear fetch in
  the vertex stage (and in the fragment stage for the ground). `ob_lift_px` is the one entry point; everything that included
  `board_view.gdshaderinc` (soldiers, bases, trays, kit, trees, tufts, projectiles, the lift shader, ground-texture sprites) gets it with
  no change. GDScript replicates it (`lift_px`: the same bilinear of the same float array, then the same quantiser) for the overlay, taps and
  `near_px`. **The fallback:** the coarse grid (29 x 29, uniform array) is kept and used for the **CPU-fed soldier shaders** (`CPU_FED`:
  no sampler is declared there, `ob_lift_px` compiles to the grid), for **Graphics Low** and for `--lift-grid`. The decision is made once per
  battle in `begin` (soldier path forced or remembered as cpu, Low, the flag) and a run-time switch to the CPU path (the probe) calls
  `BoardView.use_grid()`, which re-applies every registered material (`_mats`, weak refs) so the **whole** battle (ground included) is on
  the grid together and never half-and-half. The union of both ranges is what the rects and culls use, so that switch needs no resize.
  **The inverse** (`ob_world`, `to_world`): the grid keeps its Newton steps; the fine field cannot (a step's riser is steeper than the
  view), so it marches the view ray: from the near end of the field's lift range in 14 steps (GDScript 48) until `y x COS - lift - b.y`
  changes sign, then 5 bisections (24): the nearest surface, so a hill hides what is behind it. A flat map skips it.
- **3. Foam steps.** With the diorama look the fine lift is quantised into the same bands pass 2 shades (`minor_m` 2 m, origin the
  terrain's commonest height), in the shaders (`ob_quant`) and in GDScript (`_quant`; one formula, a smoothstep ramp over the first 0.18 of a band's
  height, so the field stays continuous and the march finds every face). A band edge is therefore a **vertical face 0.36 m x 1.4 high
  on the board** (about 21 board px at the default scale), with the **flat top** of the step above it. The ground shader's riser logic for
  this mode is by height, not by pixel width: the face (the ramp's middle) is darker, earthier and lit or shaded by the way it looks (the
  same node gradient as pass 2: a face that looks south, the only kind the camera sees, is in shade); a **lit lip** on the step's top edge
  (cream, 32 %, +12 %); a **soft foot shadow** on the step below (a band's tenth of the face's height and a metre and a half of slope), stronger
  where the face looks away from the lamp; the hill shade on the tops is cut to 40 % as pass 2 had, the slope darkening and the earthy slope tone
  nearly off (the tops are flat now) and the contour lines off (the face is the line). The flock stays on the tops. The **painterly look** and
  the grid fallback keep the smooth field and pass 2's drawn risers. The top view's terrace shading is untouched.
- **4. Shadows and crests.** `terrain.gdshader`, High, oblique, diorama: three taps of the smooth height (3 m and 8 m toward the lamp, 3 m away):
  a soft cast shadow on the lee of a rise (the ground toward the upper left higher, `smoothstep` of the difference, a cool 30 % at most) and a
  lit rim along a crest facing the lamp (convexity of the three taps times the drop toward the lamp; +0.1 warm). Both subtle. **The crest
  ghost** (`[video] crest_ghost`, default off, `--crest-ghost=on|off`, a capsule on the Battle look row): `kit_occluder.gd` draws the ground's
  nearness (`ground_depth.gdshader`: `ob_world` per pixel, `ob_near`, the kit's 16 bit encoding) first into the occluder viewport; a man
  whose nearness is below the ground's at his pixel is drawn as the faction ghost by the existing code (his base not at all). The kit
  pieces are drawn over it, so a house farther than a crest in front of it keeps its own nearness (a corner case). Its cost is measured on its own below.
- **5. Rocks.** Every kit rock (`rock_a / b / c`, `battlekit.gdshader`'s `ob_rockq`) is drawn `ob_sink = 0.14` of its height lower and its foot fades out
  over the bottom third (alpha, so the ground's flock shows through) and darkens a little above that; `land_layer.gd` (`_Skirts`, a child node with its own lift material so the skirts stand on the steps): under every boulder, both views,
  High, a soft skirt of bare earth (five translucent discs to 1.7 radii) and a dark halo hugging the foot; `tuft_layer.gd`: three tufts on the boulder's south
  half. Positions are the sim's: nothing moves, only how the rock sits. **Not done, and why:** (a) a rock **on a terrace face flush with the riser**
  with the riser's lip: the rock records carry no knowledge of the bands, and a flush outcrop needs its sprite clipped by the face (a per-pixel test
  against the field in the kit shader); a rock on a face currently stands on the ramp like any figure. (b) **Cliffs as risers with a rock
  material**: `land_layer.gd _cliff` still draws the straight face polylines (lifted per vertex); the sim's cliff lines and the terrain's bands do not
  coincide (the cliff face height is a separate datum, 4.4 m, the terrain's slope there is gentle), so a riser cannot replace a cliff without moving
  heights, which is the sim's. Where the terrain is steep the steps' faces take the rock tile by the grade (pass 2's `rock` mask), which is the nearest thing.
- **Draped layers.** A draw-based layer whose pieces are long (the cliffs' faces and brow, the settlement surroundings' tracks and fields) gets the
  **smooth** field (`BoardView.lift_node(ci, true)`: `ob_fq.x = 0` on its material): their vertices are metres apart, so a step between two of them tore the
  cliff's lit brow into a floating band (seen in the first shot). The short marks (overlay, rubble, skirts, bases) stay on the steps.
- **What differs from the brief, and why.**
  (1) The coarse grid is not replaced by the texture on the **CPU-fed path**: there the *whole battle* (ground included) uses the grid with the exaggeration,
  and the ground keeps pass 2's drawn risers; the steps are a texture-path feature (Tab S7 Chrome therefore does not get them: it chooses the CPU path and Low).
  (2) The riser's foot shadow and lip are by height (bands per metre of slope), not pixel width, because a face is now geometry.
  (3) Rocks on a riser flush with the face and cliffs as risers are **not built** (see 5).
  (4) The crest ghost is built and switchable but was **not seen working on a clean example**: the two maps tried (test_ridge_defend, bench hills) had no man
  standing right behind a crest in view; the pixels differ where men stand near risers (410 and 2,863 px of 921,600 in two shots). It needs a look on a ridge map.
  (5) The top view is **not pixel-identical** only by the rocks' skirt and halo (intended: the brief's top-view rule); ground, trees and kit are identical in
  a paused same-tick shot (test_woods: 0 px differ outside the figures; the figures differ by 548 px that a before / before pair does not, which the
  run's tick phase explains but was not proved: **to recheck** with `--pause` and the same tick on both).
- **Cost** (desktop RTX 3070, 1280 x 720, vsync off (`--disable-vsync` before the `--`), `--quality=high`, `--soldiers=gpu`, seed 7, 9 s after tick 600, 3 interleaved runs, mean
  frame ms of the three means; before = the main repo at 4e3f13f, after = this tree). **The machine was shared** (another agent's determinism test and a script check ran
  the whole time, load average 4 to 5), so single runs scatter by +-1 ms (a 17 ms first run is in the crest rows): read the signs and sizes, not the second decimal.

  | scenario, zoom, view | before | after | delta |
  |---|---|---|---|
  | bench_4000_hills, default fit, oblique | 8.46 | 8.34 | -0.12 |
  | bench_4000_hills, zoom 2, oblique | 7.85 | 8.12 | +0.27 |
  | west_town, default fit, oblique | 4.46 | 4.74 | +0.28 |
  | west_town, zoom 2, oblique | 4.57 | 4.70 | +0.13 |
  | bench_4000_hills, default fit, top | 8.27 | 8.91 | +0.64 (noise: the top view runs the same code; runs 7.44 / 9.99 / 9.29 vs 7.48 / 8.92 / 8.42) |
  | bench_4000_hills, zoom 2, top | 7.53 | 6.91 | -0.62 (noise) |
  | west_town, default fit, top | 4.45 | 4.56 | +0.11 |
  | west_town, zoom 2, top | 4.32 | 4.41 | +0.09 |
  | crest ghost on vs off, bench_4000_hills, default fit, oblique | 9.12 | 9.38 | +0.26 |
  | crest ghost on vs off, bench_4000_hills, zoom 2, oblique | 8.59 (median of 3; one 17 ms outlier) | 8.77 (median) | +0.18 |
  | the grid fallback (`--lift-grid`), default fit / zoom 2 | 8.87 / 8.26 | | about the fine path's cost |

  The oblique rows are +0.13 .. +0.28 ms, inside the +0.3 ms line the brief set, but not clear of the noise; the ground shader's march (14 + 5 texture fetches a
  pixel where the lift range is large, none on a flat map) is the new work, the figures' one fetch a vertex is not measurable here. The frames are CPU-bound on this
  machine, so the **GPU-bound phones are the open question**.
- **Checked.** `tools/check_scripts.sh` clean; `tests/battle_screen_test.gd` PASS (both views); `tests/input_test.gd` PASS (taps on the hills go through the
  new inverse; both views); `tests/soldier_facing_test.gd` PASS in both views (the two soldier paths draw the same pixels for a standing line, 0 differ, on the test's
  flat board: the lift is zero there, **the two paths on a hill are not compared**); `tests/oblique_sets_shot.gd` runs (the sets sheet; flat board too);
  `tests/lockstep_test.gd --quick` PASS; `tests/menu_test.gd` PASS with the fourth capsule (the row still fits at 1024 x 576 and the narrow layouts);
  `git diff --stat sim/ campaign/` empty.
- **Open.** (a) The phone: vertex texture fetch (half-float, linear) on the Adreno 650 Chrome path is untested (that tablet falls to the CPU path today, so it
  would not use it), the ground's 19-fetch march on a mobile GPU is unmeasured, R16F filtering on old Mali / Adreno WebGL2 is assumed. (b) Flush rocks and cliff
  risers (above). (c) A **river** crossing: the bed lies below the plain, so with the fine field the water sits in a one-band trench (the coarse grid averaged
  it away); no river map was shot. Water should be clamped to the bank's height in the field. (d) Overlay marks, trays and the walls' mesh are per vertex: a long piece
  across a riser slants over the face (the overlay cuts at 8 m; trays and long wall stretches were not checked on a hill town; `west_hill_village` and `siege_hill`
  were not shot). (e) A tap on a riser's face resolves to the face's world point (the ramp's 0.36 m), which is the nearest surface, as the eye reads it.
  (f) The cast shadow and the crest rim are subtle by design and have not been judged by the owner. (g) The crest ghost's corner case: a kit piece farther than a crest
  keeps its own nearness over the ground's. (h) The exaggeration 1.4 and the ramp 0.18 are guesses at the owner's eye: `--height-exag=`, `RAMP`, `ob_sink`.
- **(2026-10-30) Shots fly straight over the lift** (the owner: "the bullets take an interesting trajectory over the obstacles before getting to their target"). The
  missile shader placed a shot at `ob_board(mix(s, e, f))`, which includes the lift of the ground under each point of the track, so a shot crossing a terrace or hill
  rose and fell with the foam steps beneath it. Now (`projectiles.gdshaderinc`, `OBLIQUE`) the height is the lift under the shooter blended to the lift under the target
  by f, plus the shot's own arc: board position `(w.x, w.y * OB_COS - (mix(ob_lift_px(s), ob_lift_px(e), f) + h0 * OB_SIN))`, the heading from the same formula at f
  and f + 0.02 (`ob_board` is no longer called for the track). Two lift fetches a vertex (the coarse grid on the CPU-fed path: `ob_lift_px` exists on both).
  **Gunpowder small arms get a ball look** (missile kind 5, `soldier_layer.gd _pr_flag_of`): any non-artillery unit whose `m_speed >= 10240` (100 m/s) that is not a sling
  row, which today is exactly musketeers, musketeers2, marines, buccaneers, colonial militia, coureurs, maroons, dragoons, cuirassiers, pistoleers and mounted arquebusiers
  (all 200 m/s; bows 45, slings 40, bolts 50-55, guns are `CLS_ART` and keep their stone look). Before, they fell through to the javelin look and its arc. The ball is a dark
  dot with a short pale streak (3 m quad, head at uv.x 0.9) and an almost flat arc (hk 0.01). Arrows, javelins, bolts, stones and sling bullets are unchanged. Aid:
  `tests/shots_over_hill.gd` (a line shoots across a ridge or hill, paused with shots at mid-flight).


**Projectiles at the target's height (as built, 2026-11-02, view only)** (the owner, phone, oblique, a siege: "The arrows look like they are impacting the floor below the walls when hitting things like siege towers or units on the wall top ... The arrow impacts should match the unit's height that it is firing at"). A drawn missile ran from the ground under the shooter to the ground under the target; a man on a wall is drawn `wall_h` up (`soldier_layer._unit_ext`), so the arrows at him ended at the wall's foot and those from him started there. Now `soldier_layer._pr_heights` works out, once per slot when its `t0` changes (`_pr_h_t0`, slots up to `_pr_hi + pr_count`), two heights in dm: at the firing point `wall_h` if the shooter has `u_wall > 0`, else the point's cell (`obs_kind`: walk and tower `wall_h`, stair half, else 0), and at the landing point `wall_h` if the unit aimed at (`pr_tu >= 0`) has `u_wall > 0`, else the landing cell the same way (a stone lobbed at a point on a walk or a tower; a gate or a point on the ground 0). It mirrors what the men are drawn at, not `u_h` / `elev_at`, so a shot lands where the figure stands (a man in a building or on a siege tower is drawn at the ground and so is shot at there). They reach the shader as texture block 9 (`hs + 1024 x he`, `PR_BLOCKS` 10) and, on the CPU-fed path, as the `INSTANCE_CUSTOM.y / .z` columns `C_FLAGS` / `C_LOOK` (free for missiles). `projectiles.gdshaderinc place()`: in the oblique view the board height is `mix(lift under shooter, lift under target, f) + (mix(hs, he, f) + arc) x OB_SIN` (the heading from the same formula), so a shot from below at a wall climbs and one from the wall falls, the arc's apex standing over the straight line between the two heights; in the top view the same heights make the missile a little larger (`lift += 0.06 x height in m`, scaled with the existing mid-flight swell). `overlay._draw_impacts` (oblique): a stone that lands on a walk or tower draws its dust puff and a ring upright at `wall_h x OB_SIN` above the ground point (the flat furrow is skipped there); no stuck-arrow marks exist to move. `SoldierLayer.missile_heights = false` (a static testing aid) restores the old ground-to-ground flight for before / after shots; `tests/arrow_height_shot.gd` steps a siege (`siege_test`, AI both sides) to a missile of the wanted kind (`--want=up|down|engine|stone`, `--view=`, `--cpu`, `--before`, `--start`, `--back=`, `--dy=`). Hashes, pins and the sim untouched. Known: the shot ends at the target's feet height, not the chest; the heights are fixed at the shot's launch (a man who climbs meanwhile is not followed); the tower engines' crews are drawn at `wall_h`, not the tower's `wall_h + 4 m` of the line-of-fire rules, so their bolts start at the drawn height; shots at a closed gate end at the ground; the top view only grows the missile (no lift is drawn there); Graphics Low draws missiles with the same layer and was not shot separately.

**Men in a held building, on a ladder and at a siege tower (as built, 2026-11-02, view only)** (the open of the paragraph above: "men in buildings and on siege towers are drawn at ground level and shot at there"). What the sim has: a siege tower carries no men (they cross its eight lanes by `_ladder_step`, one at a time onto the walk, and wait at its foot on the ground), so the only things "on" it are the shots that land on its body; a held building's men stand at `ob_z` (`_unit_elev`); a unit climbing ladders has `u_wall` set from the start of the climb, while most of its men still queue below. **(1) Held building: lifted** (the cheap way: the unit lift exists, `_unit_ext`; no second mechanism). `soldier_layer._stand_dm(u)`: `wall_h` on a wall, the building's deck in a held building, else 0; the men are drawn at that height in both paths (texture block 8 `64 x dm`, CPU path the sprite column `16 x dm`), so a garrison stands on its roof's parapet or at the upper windows (the diorama look). The sim's `ob_z` is a per-building number that does not follow the drawn piece (flat roofs 4.2-5.2 m against decks drawn at 3.2 / 3.5 m, up to 1.7 m of men floating over the roof), so `BattleKit.DECK_DM` / `held_dm` (filled by `_add` by the layout's building index, cleared at `setup`) gives the drawn deck of `house_flat_s` 32, `house_flat_m` 35, `shop` 38, `governor` 70 dm; any other piece (the pitched ones: the sim's windows 2.0-3.0 m sit inside the drawn walls) keeps `ob_z`. **(2) Ladders and tower lanes:** a unit with `u_stair == ST_LADDER` is lifted by no unit height; `_stair_lift` gives each man the walk's height only where his own cell is a walk or tower cell (block 10 / the sprite column, the stair flights' mechanism), so the queue at the foot stands on the ground (before, the whole unit, `u_wall` set, was drawn 7 m up in the air with the men up on the wall). **(3) Shots:** `_pr_heights` takes each end's height from `_end_dm` (the unit's `_stand_dm` if above 0, else `SoldierLayer.point_dm`: walk or tower `wall_h`, half on a stair, a held building's deck, a live siege tower's `wall_h`, within 1.25 x `EQ_DEPTH2` of `eq_centre`); a shooter or target on a ladder is read by the cell its end stands on. A shot at a man on a roof climbs to the deck, one from a window drops; one landing on a siege tower ends at the body (it stops 70 % of the arrows in the rules). `overlay._draw_impacts` uses `point_dm` too (a stone landing on a held roof or a tower piece draws its dust upright at that height). Top view: the same heights grow the missile; the men's lift is oblique only. `tests/held_height_shot.gd`: `--want=house|house_from|tower|ladder` (a West town with the defenders' musketeers sent into houses, as `tests/open_town_probe.gd`; the siege tower put at the wall by hand with arrows injected into the missile slots; a ladder climb), `--view=`, `--cpu` / `--gpu`, `--before` (`missile_heights` off), `--back=`, `--zoom=`, `--dy=`. CPU and GPU soldier paths draw the same lifts (the ladder queue, the roof ring, the tower shots). Hashes, pins and the sim untouched. Known: the pitched houses keep the sim's `ob_z` (the drawn windows are not modelled); the deck table is by piece name (a new flat-roofed piece needs a row); the men of the building's back faces stand on the roof's far edge and the roof sprite is the stand-in's low-resolution one in a run without the kit sheets; the heights are still fixed at the shot's launch; men on a walk at the top of a ladder still draw as ghosts on the GPU path when the occluder says so (unchanged); the tower is drawn at the tower's `walk + 2.6 m`, shots end at its deck height `wall_h`, not its middle.

### Rome and Greek figure sets (as built, 2026-11-01)

The owner: "Update the Roman oblique images". Every Rome row drew from the 13 generic antiquity sets, so the Roman elites looked like the generic swordsmen
and the Greek hoplites like the generic spearmen, in both views. Three sets are appended after `torch_raiders` (set ids 46-48; every earlier id and every
row's index unchanged; `atlas.sets` now 48 of the 63 the 6-bit field holds), each a copy of the nearest set's spec entry with the same rig, actions, frame
counts, fps and render_box (the pose and table shape unchanged), built within the existing part vocabulary (no new mesh code):

- **46 `legionaries`** (from heavy_swords; rows principes, extraordinarii): Montefortino helmet (a dome, neck guard, cheek box, a crest knob and disc on top),
  mail shirt, cape and skirt (boxes in the `metal` material over the red tunic), the big oval scutum, pilum and gladius, caligae. The oval scutum is a flattened
  sphere (the `sphere` part's `scale`; the `scutum` part is a bent rectangle and has no oval form), team-coloured face, secondary rim, boss and a vertical rib
  in the accent. The pilum (wood shaft, thin iron shank, cone head, 1.75 m) is on `forearm.R` where the sword was, so it follows the attack pose; the gladius is a
  static scabbard and hilt at the right hip (`hips`).
- **47 `triarii`** (from spearmen; row triarii): the same Montefortino and mail, with a tall black plume (a box and a rounded top, `dark`), a smaller oval
  scutum, greaves (accent limbs on the shins), the long hasta of the spearmen's overarm pose.
- **48 `hoplites`** (from spearmen; rows hoplites, picked_hoplites, sacred_band): bronze muscle cuirass (a box with a pectoral ellipsoid, the `bronze` material),
  pteruges, the Corinthian helmet of the source set with a longer horsehair crest and a tail down the neck, a bigger round aspis (bronze rim, team face, accent
  device disc), bronze greaves, the dory.
- Fixed meshes: the helmets are domes with boxes (no true Montefortino or Corinthian profile), the shields a flattened sphere (scutum) and a 16-sided disc
  (aspis), so the difference from the generic sets is colour, size, crest and plume, the mail and bronze, and the shield outline; the faction palette still
  decides the red and the secondary colour.
- Wiring: `"sprite_set": 46 / 47 / 48` on the six rows in `sim/unit_types.gd`; `_derived` now copies a tier row's own `sprite_set` over the base's (before, a
  tier row's own field was ignored). View only: the sim never reads `sprite_set` (grep), `determinism_test` unchanged.
- Build: the packer repacks the whole atlas from the frames, so all 48 units were re-rendered (top about 3.5 min, oblique about 12 min with three Blender
  processes) and both packs rewritten; the existing sets' rects in the tables moved (262 of 288 entries) and 18 entries changed size by a pixel or two (the
  re-render noise the README mentions); all tests pass. The imported copies under `.godot` are older than the files until the project's next import.
- Sizes before / after: top-down atlas 1024x2564 -> 1024x2732, shade 1,026,929 -> 1,082,605 B, mask 461,332 -> 495,711 B (+6.1 %), manifest 161,502 ->
  166,956 B. Oblique atlas 4096x5248 -> 4096x5648, shade 6,719,382 -> 7,043,598 B, mask 2,709,769 -> 2,901,566 B (+5.5 %), manifest 1,019,523 -> 1,081,760 B
  (`oblique.pck` not rebuilt here; about 0.6 MB more of the 12 MB).
- **Audit (before the build).** Contact sheet of principes, triarii, hoplites, cav, cav2, cav3, bodyguard, scorpions, tower_bolt and tower_stone in the oblique
  view: all stand upright and face the 8 directions. The earlier claim that scorpions and the tower engines lack oblique sets was wrong: engine sets 13 bolt,
  14 stone and 15 scorpion are in `assets/sprites_ob` and draw through the same engine path as any battery (a tower engine is an ordinary engine of a `fixed`
  CLS_ART row; the soldier layer has no special case). Not staged on a walls-3 town (the engines drawn on flat ground; the path is the same). No mapping gap,
  nothing fixed. What drew wrong was only the look: ~~the Rome cav rows are the generic shock_cavalry (not changed here)~~ (superseded 2026-11-05: the 2026-11-02 "The Roman equites" below gave Rome's tier-2 and tier-3 cavalry their own set 49; only the tier-1 `cav` row and the legate's bodyguard still draw the generic shock_cavalry).
- Aids: `tests/rome_audit_shot.gd` (the contact sheet of those rows, `--top` for the top view), `tests/rome_battle_shot.gd` (principes against hoplites, 40 a
  side; `--view=top`); both load the atlases from the files (the imported copies are stale until the next import).

### The Roman equites (as built, 2026-11-02)

The owner: "Let's give Romans their own horseman. Model and line name." Rome's shock cavalry drew the generic `shock_cavalry` set (4) under the shared
names Shock Cavalry / Veteran Cavalry / Guard Cavalry. Set 49 `equites` is appended after `hoplites` (`atlas.sets` 49 of 63; every earlier id unchanged),
a copy of the `shock_cavalry` entry (same rig, horse body, rider seat, render box, actions, frame counts), with new `rider_parts` only (no new mesh code):

- **49 `equites`** (a Republican citizen horseman of the Punic Wars): the legionaries' Montefortino (dome, neck guard, cheek box, crest knob in the secondary,
  crest disc), a mail shirt (box, `metal`) over the red tunic with the shoulder doubling and a short mail skirt at the hips, a small round parma (a flattened
  sphere, team-coloured face, `bronze` rim and boss) on `forearm.L`, the hasta (wood shaft, iron head, butt spike, 2.7 m) on `forearm.R` so it follows the attack
  pose as the legionaries' pilum does, a sword scabbard and hilt at the right hip. The horse and its team-coloured saddle cloth with trim are the base set's body
  (the cloth was already `primary`, so nothing was added there).
- **Rows.** `equites` (tier 2, `"Equites"`, short `Equites`, +5 charge) and `equites_extra` (tier 3, `"Equites Extraordinarii"`, short `Eq. Extraord.`, +10
  charge) are appended at the end of `TIERS` in `sim/unit_types.gd` with `"sprite_set": 49`; their numbers are cav2's and cav3's. Rome's tier-1 cavalry is still
  the shared base row `cav` ("Shock Cavalry"), and the legate's bodyguard row is unchanged.
- **Rome's roster.** `ROSTERS["rome"]["cav"]` in `campaign/data/rome.gd` is `["cav", "equites", "equites_extra"]` (was `["cav", "cav2", ""]`): Rome now has a
  tier-3 cavalry row, and the Rome AI recruits the new keys. The campaign state hash holds unit keys, so the Rome `campaign_sim` pins moved on 2026-11-02 (format 6
  seed 4 `59dc0582` -> `7eb76327`; format 10 seeds 5 and 6 `6e903a40 61462ab2` -> `871032c7 a28f5226`; format 8 seed 4 `e8075f25` -> `c1e4bbe0`; the same
  seeds moved with tier 3 left empty, so it is the renamed keys); the West pins, the Easy and Average goldens and pack_test's ROME_20 / V7 / V8 are equal.
  Appending to `TIERS` shifts the siege, wagon, beast and West row indices by two (`ROME_N` moves with them). The Rome cavalry rows are no longer the generic
  horsemen except the tier-1 `cav` and the bodyguard.
- Fixed meshes: as the legionaries (domes and boxes, a flattened sphere for the shield), so the difference from the generic horseman is the grey helmet and mail
  against the red tunic, the small round bronze-rimmed parma, the shorter hasta without a pennant and the missing crest; from behind the rider's back reads red
  (the tunic over the mail box) and the horse's rump the same as every other cavalry set.
- Build: all 49 units re-rendered (the raw frames are not kept) and both packs rewritten (oblique with `pack.py --oblique --mirror`, as the committed sheets).
  Top-down atlas 1024x2732 -> 1024x2808, shade 1,082,605 -> 1,114,654 B, mask 495,711 -> 509,492 B, manifest 166,956 -> 170,082 B. Oblique atlas 4096x5648 ->
  4096x5784, shade 7,043,598 -> 7,252,952 B, mask 2,901,566 -> 2,975,295 B, manifest 1,081,760 -> 1,102,922 B.
- Aids: `tests/rome_audit_shot.gd` lists equites and equites_extra beside cav, cav2 and cav3; `tests/rome_battle_shot.gd --cav` shoots two squadrons charging
  hoplites, one along the board (from the side), one away from the camera (from behind).

### The Roman cavalry on a town (audited 2026-11-05, view only, nothing to fix)

The equites of 2026-11-02 were shot in the field only. `tests/rome_town_cav_shot.gd` (windowed; `--plan=` 0-3, `--walls=`, `--view=top|oblique`,
`--goals=` the ticks of the shots) plays a settlement battle (both sides AI) with `equites`, `equites_extra` and the shock `cav` on both sides, sends every
squadron at the nearest enemy foot (the siege AI otherwise keeps the horse back: the defenders' horse stood in the streets all battle) and shoots the
squadron nearest the town, per row and side. Read: Castrum walls 0 (a grid street, the defenders' three squadrons in column along it, the attackers
riding up the field to the gate), Punic walls 2 (the defenders' horse inside the wall at the gate and the arcade, both views), oblique and top. Seen: every
squadron stands on the street or ground with its contact shadow under the horse, no horse or lance cuts into a house (a 4-wide column fits the street, the
roofs sort over the rear rank only where the street turns), no lift on a street, the attack pose and the hasta read from the back and the side, the
equites' grey mail and parma read against the red cloth in both views (top view: round parma and hasta from above). The only oddity is the crowding of a
40-man squadron in a street (the packing of the sim's column, not the view). No view change. Shots: scratchpad `left/s1/` (not committed).

### The timber stockade (as built, 2026-11-01)

The owner on the palisade walls: "They should be raised platforms behind the wooden palisade, not a solid block wall just wooden
coloured." A walls-1 timber ring (lay "palisade" 1, a level-0 settlement with walls; `--kit-palisade` on any ring) was the stone
wall's solid geometry in timber colour (oblique) and an earth bank 2.5 m high across the band (top view). View only: `sim/` and
`campaign/` untouched, the sim's band (thickness t, parapet pp, the 4 m walk at `WALL_H[walls]`, the inner band) where it was; no
hash, no pin moves.

- **The oblique rows** (`game/battlekit.gd` `_ob_tseg_rows`, `_ob_stairs`; `battlekit.gdshader` `ob_timber_col`). With the timber
  flag the ring's second offset line is the logs' inner face (`STAKE_W` 0.5 m in from the outer edge) instead of the parapet's,
  and each stretch is: the logs' outer face (ground to hm + `STAKE_TIP`), their inner face, a post row under the platform's middle
  and one under its inner edge (posts every `POST_STEP` 2.5 m, 0.3 m, knee braces, the joist along the top; the rest discarded,
  so the ground shows under the platform), the plank platform from the logs to the walk's inner edge at hm (planks 0.3 m across
  it, an edge beam, a lit lip), its rail (posts over the posts below, a top and a middle rail, `RAIL_H` 1 m), caps where the ring
  is cut; nothing over the inner band. The same eight row kinds carry the stockade's meanings (WK_STEP posts, WK_IN the rail,
  WK_MTOP a stair, a top sloping from the ground at A to hm at B, WK_RAMP a garden fence, a face). Logs: 0.46 m, each its own
  height (0 to 0.32 m short) and shade, a pointed and fresh-cut top, rope lashings on the outer face and rails behind on the inner
  face at 1.1 m and hm - 0.7, an earth footing; both faces agree (|u| along the wall). **Sort:** explicit ranks per stretch, since
  the facing rule put the logs' inner face over the platform: a wall whose inner side faces the camera draws outer face, inner
  face, middle posts, platform, inner posts, rail, caps; one whose outer side faces it the reverse (rail and inner posts first, the
  outer face last). **Stairs:** one plank stair (`STAIR_W` 1.6 m, run 2 x `STAIR_RUN` 1.8 m) at each of the sim's stair points
  (lay "segs", the point in the inner band), along the wall, its top toward the stretch's end unless that climbs toward the camera
  (then the other way: a stair climbing toward the camera foreshortened to a sliver); keyed just after (inner side toward the
  camera) or before its wall; never fading. The flat stair marks of `CityDraw.draw_over` are not drawn over a stockade in the
  oblique view, and are plank-coloured in the top view. The ring's height for a stockade is `WALL_H[walls]` (it was 5 m for any
  level), so the platform is where the men are drawn. **Graphics Low** (`_LowDraw._timber_row`): the logs one polygon with a
  saw-tooth top, posts, rails and fences thin quads, platform and stairs quads.
- **The top-down strips** (`tools/battlekit/build.py` `stockade`, used by `b_pal_strip` and `b_pal_sim`): 27 logs a 12 m tile
  (0.46 m, 5 m plus a 0.8 m point) on a 1.2 m earth footing, two lashing rails, the plank deck at 5 m from the logs to the walk's
  inner edge, two rows of posts (5 a tile) and the rail; the inner band is empty, so the strip's texture ends at the rail
  (`battlekit_strips.gd` ps_8 v -4.75 .. 4.75 -> -4.5 .. 2.25, ps_10 -> -5.5 .. 1.25, ps_12 -> -6.5 .. 0.25) and the ground and the
  deck's baked shadow show behind it. Rebuilt with Blender (ps_8 / 10 / 12, pal_8 / 10 / 12) and repacked with `pack_strips.py`
  and `pack.py`; the other 59 atlas crops are pixel-identical (only their places moved); the stone strips were not rewritten.
  Sizes: ps_8 albedo / nrm / low 10,368 / 3,951 / 3,403 -> 7,605 / 1,759 / 2,531 B, ps_10 12,212 / 4,017 / 3,983 -> 7,603 /
  1,850 / 2,501, ps_12 14,224 / 3,980 / 4,571 -> 7,671 / 1,820 / 2,469; atlas albedo / nrm / low 800,636 / 169,642 / 251,896 ->
  787,884 / 156,346 / 246,313 B (1024 x 1024 unchanged).
- **Kept.** The round log towers (`tower_timber`) and the timber gate pieces (`pgate_*`); no square blockhouse.
- **Also, the native lesson's village** (siege_and_towns.md "The native lesson's village", second pass): garden fences as wall
  rows (oblique) and `_FenceDraw` (top), palm thatch (an instance culture + 8 shades the kit's light thatch grey-brown;
  the Low path darkens it), the chapel's tower on the plaza and a cross before it, the earth floor.
- **Checked:** shots `tests/native_village_shot.gd` (now `--print` for the ring, the fields and the units) before and after in both
  views, High and Low; `siege_oppidum` (the Celtic oppidum plan the native towns use) with `--kit-palisade` in both views (Tayasal is a West open town: no ring to draw).
- **Open.** A wall running exactly north-south shows its faces edge-on (the platform reads, the logs' faces do not; the same for a
  north-south fence, whose posts vanish); the posts are drawn on the platform's two lines only, not under the logs; men on the
  platform are drawn by the occluder as before (the rail ghosts their legs on a wall whose inner side faces the camera); the
  owner's eye on the log size and the platform's colour.

### Broken stake palisades and fort gates (as built, 2026-11-22, view only)

The owner: "I was able to shoot the wooden fences but when they broke, the model seemed to stay". The piece is the West town's stake palisade
(walls 2): the sim holds it as a run of `MapGen.B_STAKES` buildings, 2 m deep, each with hit points (`ob_hp`, `ob_state`; a record at 0
falls through `_collapse`, its cells become rubble, men walk through). The kit drew the run as smooth `stakes` pieces between the records'
middles with no link to the records (`i_bld` -1), so `fallen()` never hid them and only the flat rubble decal under the stakes changed.
Now `BattleKit.i_stk` is the record an instance draws (an inner segment is split at its middle into two halves, one per record) and
`fallen(i)` reads `sim.ob_state` of it: both 3D paths (`view3d._fill_meshes`) and the 2D rows drop the piece with the same rule that
hides a fallen house. `game/stake_heap3d.gd` (one mesh, built again when `sim.rub_n` moves, every quality, half the stakes on Low) draws for
each fallen record short splintered stumps at the old line and a low heap of broken stakes across it, in the palisade's timber colours,
no higher than about `BattleSim.RUBBLE_H` (1.3 m). The same defect in a West fort: `fort_gate`'s model was written whatever the gate's
state; `fort_marks()` now carries the main gate's sim index (`gate_g`) and `Fort3D.update` leaves the model out once the gate is broken
(the kit's rows show the stumps). Stone-wall breaches and the Rome pack's gate fronts (`walls3d.gd`, `wall_marks()`) already left out broken
gates; camp gates and burnt sections are `camp3d.gd`'s own. Test: `tests/broken_works_test.gd`; pictures: `tests/broken_works_shot.gd`.

### Stone stairs (as built, 2026-11-02)

The owner: "I also want to add proper stairs to the stone walls. These palisade stairs look great now and it gives the units
something to move along while traveling up to the top of the wall and down." A stone wall's stairs were four flat lines on the
ground at each stair point (`CityDraw._draw_stairs`, from `draw_over`), and a climbing unit was drawn wholly at the walk's height
from the moment it started up (`u_wall` is set at `_climb`) and wholly on the ground going down. View only: `sim/`, `campaign/`
and mapgen untouched; no hash, no pin moves.

- **The run is the sim's.** A man climbs from the foot D (on the ring road, half its width in from the inner face) to the stair
  point S (the middle of the inner band) and on to the walkway point E, straight across the wall (`_stair_set`; the stair's cells,
  `C_STAIR`, are the inner band `STAIR_HW` either side of S). A probe (`stair_probe`, a walls-2 ring) put the climbing men within
  1.5 m of S's line on the stair cells, on them from about 3.3 m in front of S to 1.2 m behind it, then on walk cells. So the
  flight runs across the wall, not along it as the stockade's planks do: `CityDraw.stair_flights(lay)` gives, per segment end in
  the sim's order, S, the inward normal and the distances from S of the foot (c_foot = the inner face + `RING_W` / 2, D), the
  landing (c_land) and the walk's inner edge (c_top); the flight rises from the ground at c_foot to the walk's height at c_land
  (`FLIGHT_LAND` 0.8 m before the walk's edge, where the walk's cells begin) and a landing runs on to the edge; `FLIGHT_HW` 2 m
  either side (4 m wide). Walls 1: 4.2 m of run for 5 m, walls 2: 6.2 for 7, walls 3: 6.2 for 9 (steep, 50-55 degrees: the sim's
  band is that narrow). Every stone ring: walls 1-3 of each plan and the West harbour fort with its bastions (the citadel's
  edges are too short for a walkway stretch, so it has no stair points).
- **The oblique rows** (`battlekit.gd` `_ob_stairs`, `_ob_stone_flight`; `battlekit.gdshader` `ob_stair_col`). `_ob_stairs` now
  serves both rings over `stair_flights`: the stockade's plank stairs as before, a stone wall's flight as rows of its own
  stretch with no facing (never fading), keyed just after its wall when the inner side faces the camera and just before it when
  the outer side does (the stockade's rule), the usual ranks inside it (faces turned away, tops, faces toward the camera): the
  sloped top (a `WK_WALK` top), the landing (a plain walk top), the two sides (`WK_CAP` faces) and the landing's sides. Stair rows
  carry `STAIR_ROW` (2.0) in custom.w, where a stretch's fade goes (they never fade); a side's custom.y says which end is high.
  The shader: treads of about `TREAD_RISE` 0.3 m (rounded to fit the walk's height: 23 steps on walls 2), each a riser then a
  tread, the riser's share as the camera sees it (about half a step when the flight climbs away from the camera, in the light by
  its own direction; a shadow line when it climbs toward it; a faint line seen from the side, where strong lines read as a fence),
  a lit nosing, each tread its own wear, a coping on both edges, the foot darker; the sides coursed like the walls with their top
  cut to the steps' profile (the quad reaches a step above the slope and the rest is discarded) and a lit lip on each step; the
  wall's culture tint (`STONE_TINT`). **The notch:** the flight stands in the inner rampart (`RAMP_DROP` below the walk, drawn solid
  across the inner band), so `_ob_walls` cuts the band's inner rows (the step down, the rampart's top and inner face) over each
  flight's width and caps the rampart's cut ends (`_ob_wseg_rows` `inner`, `ics`, `ice`); on an edge with a notch every line is
  cut square across at the same distance along it (the mitred lines are not the centre line's length: the old proportional
  split put the notch 2-3 m off the flight on a castrum's square corners); the edge's own ends keep their mitred points.
  A flight on a breached stretch (rubble at S) is not drawn. **Graphics Low** (`_LowDraw._stair_row`): the treads one quad with a
  line at each step, a side one polygon with the steps' profile on top.
- **The men on the treads** (`soldier_layer.gd` `_stair_lift`). A man of a unit going up (`u_stair` 3) or down (1) a drawn
  flight is lifted by his own place on it: on a walk or tower cell the walk's height, else by his distance along the run from
  the foot (0) to the landing (the walk's height), 0 more than `FLIGHT_HW` + 0.75 m off to its side; his unit's own lift is 0
  meanwhile. Texture path: a per-man block 10 (dm) after the order block (oblique: `BLOCKS` + 2), added to the unit's lift in
  `soldiers.gdshaderinc` and `soldier_bases.gdshaderinc`; CPU path: his own sprite column (sprite + 16 x dm) after the run fill.
  The nearness takes the height, so a man on a tread is not ghosted by the flight behind him. A stockade keeps the unit's lift
  (its plank stairs are not on the run). Not lifted: ladders, and the tray, standard and marker (still the unit's).
- **Two runs crossing.** At a re-entrant corner (the West fort's bastion flanks, 4 pairs a fort) two stairs' runs cross and the
  sim's foot can fall in the other wall's body; of such a pair only the one whose foot is clear is drawn (`stair_flights`' sixth
  element), and the other's men keep the unit's lift as before.
- **The top view** (`CityDraw._draw_stairs`, static, drawn once; also the campaign's battle-map preview): the same flight from
  above, its shadow pushed to the lower right by its height, the base, a band per step (a dark riser line and a lit nosing,
  lighter as they rise), the landing, a shaded coping on the side away from the light and a lit one on the other. The oblique
  view no longer draws the flat stair lines (stone or plank). A stockade's top-view stairs stay its plank lines.
- **Checked:** shots (st_shots, `stair_shot.gd`: a defender ordered up, the sim stepped to mid-climb) before and after: a Rome
  walls-2 ring's north wall (inner side toward the camera) climbing, both views, both soldier paths, Low; its east, south and
  west walls; the West harbour assault's walls-3 port with a unit coming down; `west_fort_storm` (the harbour fort and its
  bastions) in both views; `siege_castrum` (walls 3, square corners) close. Battle hash untouched (`git diff sim/ campaign/`
  empty).
- **Open.** On a wall whose inner side faces east or west the flight is seen from the side and the rampart beside its notch
  (nearer the camera) hides the lower part of the flight and the men on it, who are drawn as ghosts (the occluder's rule, true
  geometry); the flight at a stretch's south end there can stand behind the corner tower. On a wall whose inner side faces away
  from the camera the flight climbs toward it: behind the wall, and where it shows (a bastion's gorge) a thin sloped band (the
  stockade's "turn it to climb away" rule cannot apply: the run is the sim's). The flights are steep on walls 3 (the band is
  4 m). S comes rounded to the metre, so a flight can sit up to about 0.7 m off its stair's cells (a man's height then steps a
  little where he reaches the walk's cells). A man dying on the flight drops to the ground as a corpse. The owner's eye on the stone's tone (the treads are lighter
  than the faces).

### Gates at their wall's angle (as built, 2026-11-02, view only)

The owner: "If a gate is at an angle it should match that angle. Right now they are all straight on, even if the wall is at an angle."
**Cause.** The sim's gate carries its stretch's outward normal (`dir`, 1/1024 turns), and the top view and the battle kit already turn the
gate piece by it (`i_e`; `CityDraw.draw_gate`); the oblique view could not: it stands the gate up from the oblique kit sheet
(`KitOb.index_yaw`: a piece has its 0 / 180 render, a non-square one also 90 / 270), a sprite pre-rendered at 40 degrees that reads from
one direction only, so on every angled stretch (the polygonal Polis, Punic, Oppidum and Ring plans, the West forts and bastion faces) the
gate stood square to the camera, askew in its wall. The plans' square towers (`tower_sq`, the gate's two included) had the same defect;
round and log towers are symmetric. **Probe** (`scratchpad/gate/gate_probe.gd`: Rome plans x walls 1-3 x terrain / coast / level / seed,
and every West plan town at walls 1-3): of 673 Rome gates 497 are more than 1.4 degrees off the axes (Castrum 0 of 150, Polis 172 of 180, Punic 127 of 143,
Oppidum 62 of 64, Ring 136 of 136; by walls 1 / 2 / 3: 177 / 173 / 147), of 298 West gates 271 (84 / 84 / 130 at walls 1 / 2 / 3: 76 / 77 / 118).
**Built (the walls' own route: mesh in the kit shader, like the stretches, the stairs and the fort's corner drums).** `BattleKit._ob_gate_rows`
builds each off-axis gate as wall rows in the gate's own frame (`e` along the wall, `n` out, depth the wall's thickness + 1 m, height
`max(wall + 1, 7 x hw / 4)`): jamb piers either side of the opening (the stockade: two log posts a side), the outer lintel over the door's
height with the merlon band, the inner deck, the passage floor and the door leaves by state: shut, two leaves a little in from the outer face
(planks, iron straps); open, swung back along the passage sides; broken, the jambs' stumps at three heights, a few stones and a fallen beam,
no lintel or deck. Parts are appended back to front along the camera's view of the gate (`n.y x v`) and share the gate's sort base (the
sprite's: the ring's nearest point), so the faces turned away, the tops and the faces toward the camera sort as the stretches' do. The rows
carry `GATE_ROW` (3, the wall's stone or the ring's timber) or `DOOR_ROW` (5, planks and floor) + the flash in custom.w
(`battlekit.gdshader` `v_gate`, `ob_door_col`; a stair is 2, a stretch's fade 0 .. 1), so a struck gate flashes (`_ob_gate_flash`, the rows'
custom data only) and never fades; a state change (`refresh`) builds the oblique rows again as a breach does. `_ob_sqtower` builds a stone
square tower off the axes the same way (the sprite's size: body 0.87 r, platform 9.9 / 6.1 r, merlon band, a stretch of its own). Graphics
Low draws the same rows flat-shaded (`_LowDraw._wall_row`: a door brown, the floor dark). The shadow keeps the sprite's instance: the
shadow bake already rotates a footprint by `i_e`, and the instance stays in the kit's list (the top view, the shadow, `_gate_state`).
**Kept as before.** A gate or tower within `AXIS_TOL` (4 / 1024, 1.4 degrees) of the axes keeps the sprite (every gate and tower of the
Castrum plan, 27 of 298 West gates): its oblique shots are pixel-identical to before; `ALL_MESH` (one constant) makes every gate and square
tower rows for one look in every town. The top view is unchanged (it always followed the angle). **Stockade:** the ring's gate is the
`pgate_*` piece and is built the same way (log posts, a beam, planks); the native lesson's garden fences have a 3 m gap that is not a gate
piece (axis-aligned plots), and the ring's own palisade gap is the gate: neither was given a piece. **Checked** with `scratchpad/gate/`
shots (shut / open / broken, High and Low, the Punic plan's gate 0, Cartagena's fort gate, a Ring village's stockade gate, the Polis' north-facing
gate) in the oblique view before and after, the top view before and after identical, an axis-aligned Castrum gate before and after
pixel-identical (`--bare`: no soldiers, no HUD). **Open:** the mesh gate reads lighter and plainer than the sprite (the sprite was
a dark baked render); a town with one aligned and one angled gate mixes the two looks; the round and log towers beside an angled gate are
symmetric and unchanged; the owner's eye on the jambs, the lintel height and the door; no phone look.

### (2026-11-05) The ship on the board (as built, view only)

A fleet supporting the shore lies on the water of a port town's battle (battle_sim.md "A fleet at the shore (as built,
2026-11-05)"); `game/ship_layer.gd` draws each hull under the men (added after the field works, before the trays and
the soldiers, lifted by the board like them: `BoardView.lift_node`), so her gun crews stand on her deck and her guns
(the engines' own sprites, the landed naval guns' set) on top of it. **Which route:** the sea screen's hull drawing,
placed on the battle board, not a mesh piece: the top view draws `game/sea_battle.gd` `_draw_ship`'s hull outline
(seven points; a canoe's pointed both ends) flat at the sim's anchor and keel (`sh_x` / `sh_y` / `sh_head`, `sh_len` /
`sh_beam` from the sea sim's row): the waterline's foam, the hull, the deck, the rail in the owner's colour, the
gunports, the masts with their sails furled on the yards across the hull, the ensign at the stern; the oblique view
stands the same outline up as a small solid in the siege gear's way (`ShipLayer.Solid` extends `game/siege_gear_ob.gd`:
drawn in the lifted node's upright groups, `BoardView.up_xf`, with the board's oblique constants): the hull's sides
(shaded by the key light, the faces turned away left out) and the deck 0.5-2.6 m above the water, gunports along the
near side, the masts (a miniature's: 0.42 x her length, at most 18 m), two yards a mast braced round 23 degrees so the
furled sails (a pale roll under each yard) show from the table's side, a pennant at the masthead. A canoe has paddles
shipped along both sides and no mast; a piragua one mast. A ship whose guns are all silenced is drawn dark and lower,
her masts but the first shot away to stumps; one out of the fight fades. The colours are her fleet's faction's
(the scenario's `f`; else her side's); the men aboard and her party wear the same (battle.gd extends `unit_faction`
over the units the sim adds). Redrawn only when a ship's state changes. The landing party is drawn as the amphibious
men are (figures standing on the water while they paddle). Shots: the session scratchpad `shore2/` (top and oblique, a
party coming ashore at the quay). Open: the deck is a flat plank colour (no hatches or boats); the hull does not rock;
the crew figures stand at water level under a deck drawn 0.5-2.6 m up (a few pixels low in the oblique view); the
owner's eye on the masts' height and the yards' brace.

### The 3D battle view, step one (2026-11-06; plan and as built, view only)

**The decision.** The owner, after the 3D spike on his phone (the session scratchpad `spike3d/report.md`): "go with the 3D view
with painted sprites." The spike drew 3,400 men as the oblique sheets' painted cards in a real 3D scene (orthographic camera, one
lamp, shadows on) at 112 fps on his Galaxy phone (Firefox, 2094 x 798, Fit; average 8.9 ms, p95 16.5 ms, 131k triangles),
against 23-27 fps (p95 64-77 ms) for the game's 2D soldier layer at the same count; mesh figures held 74 fps (800 triangles,
shadows on) but are not needed for this step. So the board, the camera and the lamp go 3D now, the figures stay the painted
sprites (cards), and meshes come set by set later where the close-up pays.

**What it is.** A third Battle view, **3D**, beside Top and Oblique (Options > Battle view; `[video] battle_view = 3d`,
`--battle-view=3d`, `?battle-view=3d` on the web, `BoardView.force = "3d"` in tests). The defaults are unchanged (Oblique); nothing
the player sees changes until he picks it. View only: nothing under `sim/` or `campaign/` changed, no hash, no lockstep input; the
view reads the sim and the 2D layers' built data and sends orders as the other views do.

**Architecture.**
- `game/view3d.gd` (a Node3D under the battle, `Battle.view3d`) holds the scene; the battle's own viewport renders it first and
  the 2D canvas (the overlay, the HUD) on top. The 2D world layers (board, terrain, city, works, ships, trays, soldiers, trees)
  are still built, since the overlay, the orders and the 3D layers read their data, but are not drawn (`visible = false`; the
  soldier layer keeps running its per-tick work, on the CPU-fed path).
- **One transform for both.** `game/board_view.gd` generalises the oblique board transform with the camera's yaw and elevation
  (`BoardView.v3d`, `set_view(yaw, elev)`): a ground point w goes to (dot(w, r), dot(w, f) x sin(e) - lift(w) x cos(e) / cos(40)),
  r and f the camera's right and toward-the-viewer directions on the ground. With yaw 0 at 40 degrees it is the oblique view's
  exactly. The orthographic Camera3D is placed every frame from the battle's Camera2D (its canvas transform: the board point at the
  screen's centre and the zoom; `View3D.sync_camera`), so this transform is the 3D camera's projection of the ground, pixel for
  pixel: the overlay keeps drawing in the board's space through `game/board_lift3d.gdshader` (the lift shader with the yaw), and
  the taps come back through `BoardView.to_world` (the inverse marched along the view ray, `_to_world_3d`). The camera's zoom
  levels, the fit, the clamp (the rotated field's bounding box) and the dive are the oblique view's.
- **The board**: a mesh of the fine lift field's nodes (2 m; a coarser stride past 200,000 vertices; the coarse grid sampled every
  4 m on the compatible path or Graphics Low), the foam steps quantised as `BoardView.quant` does, the 3D y the lift over
  `px_per_m x cos(40)` (the 1.4 x exaggeration included). Shaded by the terrain shader's own body: `game/terrain.gdshader`'s
  uniforms and fragment moved verbatim into `game/terrain_body.gdshaderinc` (`terrain_col(world, ob_in)`), the canvas shader now a
  thin wrapper, `game/terrain3d.gdshader` the spatial one with the 2D layer's material parameters copied (`View3D.copy_params`):
  the painted board of pass 2 and the hills of pass 6, the resin water where the map has it, the streets (the city's street
  texture) and the Paths hatch as ground decals. The baked hill shade is off (`shade_k` 0): the lamp lights the steps. The 2D
  shading's display values go to ALBEDO unconverted (the Compatibility renderer's output matches the 2D layers that way; linearised
  first, the board came out far too dark).
- **The table**: the board a cut slab on all four edges (`game/board_slab3d.gdshader`: foam layers a band high in two creams with
  a glue line, an MDF base strip, the flock's lip) standing on a wooden plane (`game/table3d.gdshader`: 26 m planks, seams, grain,
  falling off into a dark room).
- **The camera**: orthographic at the oblique view's 40 degrees, the same zoom levels and fit; turns freely in yaw (no snapping)
  and tilts from 25 to 60 degrees (`Battle._v3d_turn`, about a screen point: the ground under it stays under it); a turn keeps a
  little inertia (0.35 s). The battle opens facing the player's side (an army deployed in the north half turns the table half
  round). Gestures: ui.md "The 3D battle view's camera".
- **The lamp**: one DirectionalLight3D fixed to the camera's yaw frame, from the screen's upper left and the far side (the painted
  sprites' key light; shadows fall to the lower right as the 2D views' baked ones), light 1.0, ambient 0.42, linear tone mapping
  (the spike's). Shadows on at Graphics High, off at Low (orthogonal, the range following the camera's span).
- **Cards**: every card (a man, a tree, a house) is a quad placed in the vertex stage in the camera's plane from the camera's
  axes passed as uniforms (`cam_r`, `cam_u`, `cam_b`), so the shadow pass builds the same card and the card casts its silhouette.
  A card is moved toward the camera along the view (its screen place unchanged) by its sheet's part below the anchor x cot(e) so
  that part clears the ground in front: the depth buffer then orders men, houses, walls and trees (no per-tick sort, no occluder,
  no ghosts behind walls: a man behind a wall is hidden by it, a man in front is drawn over it). Alpha-cut (0.5), so cards write
  depth and cast shadows; unshaded (the light is painted in).

**Checkpoint A (the board and the camera).** The board mesh, the terrain shader port, the slab and the table, the camera with
yaw and tilt, the lamp and shadows, the trees as cards (`game/trees3d.gdshader`: the tree layer's woods and orchards at their
ground height, the oblique kit sheet's tree sprites, the canopy thinned over men by the tree layer's occupancy texture; the
ground cover, reeds and tufts not drawn yet).

**Checkpoint B (the kit and the men).**
- **The men** (`game/soldiers3d.gdshaderinc`; `soldiers3d.gdshader`, `soldiers3d_cpu.gdshader`): the soldier layer's CPU-fed
  buffer goes as it is into a 3D MultiMesh (`SoldierLayer.v3d_mm`, TRANSFORM_3D with no custom data: the 2D layout's 8 transform
  floats land where the 3D transform's do and its custom data in the transform's third row, `MODEL_MATRIX[0..3].z`, read back in
  the shader; the man's height on a wall, a stair, a ladder or in a held building in the sprite column as the oblique CPU path
  has it, without the reorder: `_ext_cpu`). The action, frame, tints and palette are soldiers.gdshaderinc's oblique branch (copied:
  the same numbers), the sheet direction against the camera's yaw (`cam_yaw` added on the one line, as the plan of 2026-11-05
  found); an action with no upright frames lies on the board as the top-down sprite. The ground's height in the vertex stage: the
  fine lift field (one texture read; the default) or the coarse grid's uniforms (`CPU_FED`: the compatible path, with the board
  then the grid too); the data itself is never a texture. The round flocked bases with the faction's rim lie flat under them
  (`soldier_bases3d.gdshader`, lit, shadows fall on them). The soldier layer's 2D probe is off in the 3D view (its layers are
  hidden); the 3D view has its own (`View3D._probe`, "V3D_PROBE drawn=N men=M path=v3d-gpu|v3d-cpu", the soldier layer's `probed`
  signal for telemetry): no men drawn on the fine path switches the men, bases, missiles and kit to the compatible shaders and
  remembers "cpu" for later battles.
- **The missiles** (`game/projectiles3d.gdshaderinc`): the CPU-fed missile buffer as it is (`v3d_pr_mm`); the shot flies a
  straight line from the ground under the shooter (plus his height) to the ground under the target plus its arc, now in real
  height, 1.1 m up (a man's chest); the streak a card turned along its path on the screen. The muzzle flashes and the gun smoke
  stay the overlay's (2D billboards over the 3D, placed by the board transform).
- **The kit** (`game/battlekit3d.gdshaderinc`; `battlekit3d.gdshader`, `battlekit3d_cpu.gdshader`): the oblique view's sorted
  MultiMesh rows as they are (`BattleKit.ob_buffer_3d`, 12 floats a row). A wall row (walls, merlons, the walk, the inner
  rampart, end caps, gates and square towers off the axes in their own frame, the trace forts' drums, stone stairs, the timber
  stockade's stakes, platform, posts, rail, plank stairs, the garden fences) becomes real geometry on the board's ground, coloured
  by battlekit.gdshader's own functions (copied); the sheet pieces (houses, towers, gates on the axes, bastions, rocks, the town
  plan's landmarks) are cards at their footprint's centre, re-picked from the sheet's renders for the camera's yaw (a piece at
  world yaw Y shows its render nearest Y - the camera's yaw: 0 / 180 for square pieces, 0 / 90 / 180 / 270 for the long ones; the
  rows are copied again when the camera crosses into another quarter, and when `BattleKit.ob_rev` counts a change: a gate's state,
  a fallen house, a breach). Lit softly by the lamp (no N.L: the faces carry the 2D key; lit 1.0, in shadow 0.71), casting
  shadows. The wall fade and the occluder are not needed. The kit builds its rows on every graphics setting in the 3D view
  (`BattleKit._want_low`: Graphics Low's pre-lit 2D drawing has no rows, so a Low or compatible-path device would have shown
  no town; found on the third cover pass's base, 2026-11-06), and skips the 2D shadow bake there (the lamp casts them).
- **The siege gear and the ships** (`game/solid3d.gdshader`): `game/siege_gear_ob.gd` gained a 3D emitter (`build_mesh`: every box,
  bar, quad and knob into a SurfaceTool in world metres on the ground under the piece's anchor; the 2D drawing unchanged, the
  overlay skips its oblique gear in 3D) and `game/ship_layer.gd` `build_mesh3d` (the hull's prism, rail, oars, masts, yards and
  furled sails through the same emitter); rebuilt each tick (the gear) or when a ship's state changes.

**Checkpoint C (the overlay, the orders, the HUD).** The overlay keeps its code: every mark it draws (selection, the move and
attack previews, the placement tool's ghost and handles, range rings, cover chips, hittable marks, deployment zones, group badges,
standards, tokens, smoke, flashes) goes through the board transform with the yaw (`board_lift3d.gdshader`; the few spots that
squashed a direction by OBLIQUE_COS now call `BoardView.dir_board` / `dir_world`), so it lies on the 3D ground but draws over
the 3D (no depth: a house does not hide a marker). The Paths hatch is drawn by the board's shader. Taps, drags and the long press
come back through `BoardView.to_world`; gestures in ui.md "The 3D battle view's camera". The HUD is unchanged; Options and the
Keys page gained their entries.

**Measured (2026-11-06).** tests/v3d_test.gd: the 3D camera's projection of the ground against the board transform 0.00 px
(4 yaws x 3 tilts x 3 zooms over the ridge), the board round trip 0.001 px, a turn's pivot 0.00 px, taps on a marker select and
taps on the ground order the unit 0.00 m from the tapped point at yaws 0 / 120 / 240 (tilt 30 at the last). input_test in the
3D view: 502 / 502 at yaw 0; at 120 and 240 two and three checks fail that assume screen-right is world east (a mouse line
"straight along the drag" in world y, the placement ghost's world dx after a screen drag, a right-click group's spacing near the
edge); input_test's artillery tap now aims at `marker_screen` (the old world offset north missed the marker in a turned view).
Frame cost (this desktop, RTX 3070, the battle running, HUD and overlay on, 1280 x 720, 8 s at the fit; the machine lightly
loaded): battle_2000 (2,028 men) 3D avg 4.98 ms, p95 8.46, GPU 1.40 ms, 372k primitives, against Oblique 5.40 / 9.24 / 1.49;
bench_4000 (4,055 men) 3D 9.54 / 20.5 / 2.76 against Oblique 9.27 / 20.5 / 2.69 (the frame is the sim's at that size);
3D on Graphics Low (no shadows, the coarse grid) 9.47 / 20.3 / 2.93. The phone is the real measure: the owner's readings of the
web export are the next step. Web: the export builds (index.pck 18.9 MB, oblique.pck 14.7 MB) and `webcheck -v3d` (new) passes
in headless Chromium (the scene built, the probe 811 px on the v3d-gpu path).

**Left for step two.** Meshes set by set (the spike's bone-texture route: musketeers and the West line sets first; 800
triangles the budget, 2,400 at the close zoom); the houses and towers as meshes or at least more renders (they swap between their
renders as the table turns); the board as a true cut slab following every hill (the foam faces with lit risers instead of the
2 m grid's sloped steps, which show zig-zag edges up close); things on the table (plan pass 9); the ground cover, reeds and tufts;
the tray fill (the standards and tokens stand, the card tray under a unit is not drawn); the terrain layer's drawn decals
(tracks, flock-square fields) as ground decals; the rubble's heap (the third cover pass's 1.3 m: the 3D view lays it flat as a decal); the gun smoke, flashes, standards and markers as 3D billboards
with depth (now 2D over everything); the top-down view as a steep 3D camera and the oblique view retired when the phone holds.

### The 3D battle view, step two: houses as geometry (as built, 2026-11-06)

**The ask.** The owner, after turning the table on his phone: "The 3D view looks great! The houses need more panels or to be
switched to 3D models, they rotate with the camera and then snap into the next view." Every kit piece the 3D view still drew
as a card is now a mesh: the Rome houses (house_gable_s / m / l, house_hip_s / m, longhouse, house_L, hut_round, hut_thatch,
house_flat_s / m), the church and temple, the West town's buildings (tavern, shop, store, warehouse, chandler, shack,
leanto, governor, magazine), the towers (tower_round, tower_sq, tower_timber), the bastion, the props (stall, well, cart,
barrels, crates, lowwall, stakes, pier), the rocks (rock_a / b / c) and the 32 block 2 landmarks and civic pieces (lm_*,
cv_*): 69 meshes. The gates and the square towers on the axes, which kept the sheet's sprite in step one, are built as the
wall rows they already were off the axes (`BattleKit._off_axis` is true in the 3D view). What stays a card: the trees and
bushes (a tree reads alike from every side; the owner did not ask) and the men (the painted sprites, as decided). View and
art only: nothing under `sim/` or `campaign/` changed.

**The pipeline.** `tools/battlekit/export3d.py` (Blender, `build.py` loaded as a module; tools/battlekit/README.md) builds
each piece with the kit's own builders, so nothing is modelled twice. `P.detail3d` adds what the top-down renders never
needed and the 3D camera does: per building a door (with lintel and step) on the street side (+y, the West pieces' street
front), windows on the front, back and ends, one row per storey, each a dark pane, two shutters in the culture's accent
colour and a sill, a few centimetres proud of the wall (`build.py openings`; the sprites are not rendered again, so the
atlases and the top and oblique views are unchanged). Per piece the parts are joined, the bottoms dropped, the foot pushed
1.2 m into the board (a house on a slope never floats), triangulated and collapsed to its budget only when over it; the UVs
smart-projected; the painted albedo baked with Cycles from the kit's emission materials (the noise, courses, tiles and
planks of the sprites; the masked roof, plaster and accent parts grey) times a soft ambient occlusion against a ground plane
(0.62 + 0.38 x AO: the darker foot and the eaves' shade the sprites' AO gave). `tools/battlekit/kit3d_res.gd` packs the
textures into one atlas and the meshes into one resource: `assets/battlekit_ob/kit3d.res` (one ArrayMesh, a surface per
piece; vertex, normal, the atlas UV, the mask class in UV2.x: a vertex colour is read as sRGB and the classes came out
wrong) and `kit3d_albedo.png` (lossy WebP, mipmaps). Both sit beside the oblique sheet, so the web's on-demand oblique pack
carries them (`export_presets.cfg` "Web oblique pack", `tools/export_web.sh`'s version hash); `game/kit3d.gd` loads them,
`--no-kit3d` (or no file) falls back to step one's cards.

**The budgets.** Triangles: 350 for a Rome house with its windows (350 gable, 348 hip, 462-474 flat roofed, 542 the longhouse,
1,022 house_gable_l with two storeys of windows), 92-338 the huts, 540-1,260 the West buildings (2,678 the governor's
palace), 282-440 a stone tower, 1,308 the log tower, 260 a rock (collapsed from 900-1,500), 22-622 a landmark; 28,339 for
all 69. A town's houses in all: West town 166 pieces, Rome city 115 (about 60k and 40k triangles drawn, against the board's
62k / 21k vertices and the men's 2,000 cards). Texture: 7 px per metre of surface (3.5 for the landmarks, 40-90 m across),
packed into one 2048 x 1984 atlas (the textures scaled 0.85 together to fit 2048), 16 MB in memory with mipmaps.

**In the view.** `View3D._build_meshes`: per kit a MultiMeshInstance3D per piece kind (TRANSFORM_3D, the culture in the
custom data; no node per house), filled from the kit's own instances (`i_pos`, `i_e`, `i_sx` / `i_sy`; the footprint's centre
on the instance's place as the oblique sheet anchors the card, x scaled by i_sx, the depth and the height by i_sy so a roof
keeps its pitch) and the landmark rows (`_ob_lm` now carries the piece's origin, yaw and scale), each on the board's ground
under it (`BoardView.ground_m`, so the compatible path's coarse grid needs no vertex texture read either: the shader reads
none in its vertex stage). The pieces turn with the table: a mesh's transform is world-fixed and never swaps. The cards of
the meshed pieces are left out of the kit's rows (code 0); a fallen house's mesh is left out when the kit's rows change
(`ob_rev`), its rubble drawn as before; the held building's outline and door mark are the overlay's, as in the other views.
Rome's houses have no street side in the plan: the mesh's door turns to the open side when its own side faces a building
or a wall 6 m out (`_street_flip`, the sim's obstacle cells read only). Shading (`game/kit_mesh3d.gdshader`): the baked albedo
recoloured by the culture's palette through the mask class (battlekit.gdshader's stone tint and pal_r / g / b, the palm
thatch), lit as the painted sprites are (an ambient with a sky term and one key, normalised so a face looking up reads at its
painted value, the battle look's saturation and contrast) with the key along the 3D lamp (from the camera's upper left and
the far side, as the sprites' key); half-Lambert with a floor (0.25 + 0.75 x the light), because the sprites light a wall
turned from the key at about 0.6 of its paint and a plain N.L made those walls olive-dark; the lamp adds only its shadow
(lit 1.0, in shadow 0.71, as the kit's cards) and only on faces it reaches, so a wall in its own shade is not darkened twice.
Casting shadows on High.

**Measured (2026-11-06; this desktop, RTX 3070, the battle running, HUD and overlay on, 8 s at the fit; meshes against step
one's cards, `--no-kit3d`).** Frame avg / p95 / GPU ms, primitives (the lamp's shadow pass draws the meshes again):
West town High 1280 x 720 5.48 / 9.40 / 1.32, 452k against 5.13 / 8.49 / 1.27, 291k; 844 x 390 5.17 / 8.71 / 1.27 against
5.10 / 8.41 / 1.20; Low (no shadows, the compatible path) 1280 x 720 4.78 / 6.64 / 0.91, 146k against 4.79 / 6.64 / 0.86, 66k;
844 x 390 4.89 / 8.20 / 1.08 against 4.80 / 6.77 / 1.01. Rome city High 1280 x 720 3.79 / 5.30 / 1.01, 218k against 3.75 / 5.29
/ 0.99, 127k; 844 x 390 3.70 / 5.15 / 0.81 against 3.63 / 5.04 / 0.82; Low 3.64 / 5.14 / 0.85 against 3.60 / 4.89 / 0.84 and
3.63 / 5.15 / 0.81 against 3.61 / 5.16 / 0.79. Draw calls +10 to +46 (a MultiMesh per piece kind, twice with shadows). So
the GPU pays 0.02-0.07 ms and Low does not need the cards: it draws the meshes too (the cards stay only as the fallback when
kit3d.res is missing). The phone is the real measure. Download: the web's main pack unchanged (index.pck 18.94 MB), the
oblique pack 14.7 -> 16.08 MB (+1.38 MB: kit3d_albedo 0.79 MB as lossy WebP with mipmaps, kit3d.res 0.61 MB). The build:
Blender 18 s for the 69 pieces, the packer 10 s. tests/v3d_test.gd's part 7: in west_town 166 and in siege_city 115 kit
pieces are meshes, every building the kit places (118 / 94) among them, their cards out of the rows, no gate card, and a
house's transform and mesh unchanged at yaws 37 / 90 / 180 / 271; `webcheck -v3d` now opens a West town and wants its kit
meshes.

**Known.** The baked textures are about 6 px per metre (the atlas scaled 0.85 to fit 2048), soft at the closest zoom
(the sprites are 8); the roofs are smooth planes (the tiles are paint, no ridge tiles or eaves boards); the meshes' foot
goes 1.2 m into the board, so a house on a steep step shows its skirt; Rome houses' doors face the street only where the
plan's cells say which side is open; the landmarks are at 3.5 px/m; the trees, bushes and the men stay cards; the rubble of
a fallen house is still the flat decal; no device check yet.

### The 3D battle view: the world lamp (as built, 2026-11-06)

**The ask.** The owner, after turning the table on his phone: "Shadows are rotating with the buildings, we should work on our
single light source now." Step one fixed the lamp to the camera's yaw (the painted sprites' key is the camera's top left), so as
the table turned the houses' shadows swung round with it and a house's lit faces changed with the yaw. View only: nothing under
`sim/` or `campaign/` changed; the Top and Oblique views are untouched.

**The lamp stands in the room.** `View3D.set_lamp(y)`: one DirectionalLight3D at the yaw-0 direction of step one (light travelling
(0.40, -0.77, 0.50): 50.3 degrees up, 38.7 degrees left of the camera's forward, from the far side) turned by the battle's opening
yaw (`lamp_yaw`, latched at the first frame, after `Battle` has set its view facing the player's side) and never moved again. So at
the opening view the lamp is where it was (the screen's upper left and the far side; the board, the houses and the walls read as
before) and from then on the shadows stay put on the board and the same faces of a house are lit from every yaw. On battle_2000
and west_town (opening yaw 0) the lamp stands at a bearing of 321 degrees (north-west); an army opening in the north half (yaw
180) has it in the south-east. What follows the lamp: the kit meshes' half-Lambert key (`key_dir`, the lamp's world direction);
the kit's wall rows, whose faces were lit by a world north-west key (`light_dir.xy`), turned by `lamp_yaw`; Graphics Low's painted
hill shade on the board (`terrain_body.gdshaderinc` `fake_ld`, default the old constant, turned by `lamp_yaw` in 3D); the trees'
sheet-normal key (`light_dir`, screen space) turned by the camera's yaw against the lamp's each frame.

**The figures (the paint's light).** The oblique sheets are painted with the key fixed in camera space from the top left, and only
S, SW, W, NW, N are rendered (`"mirror": true`: SE, E, NE are the W side's frames flipped, so already lit from the top right and
holding the weapon in the other hand). The three ways measured: (a) flipping the card when the lamp is on the camera's right
helps only S and N (a flipped SW is the SE render, which does not exist: SE is itself a flipped SW), so it would fix 2 of 8
facings and swap their weapon hand; (c) leaving the paint as it is shows, with the table half turned, men lit on their left with
their shadows falling to the left (shot `lamp/side/cmp.png`); (b) chosen, the cheapest that reads: a gentle side term over the
paint, `soldiers3d.gdshaderinc` `side_k` x the man's screen x (clamped to +-0.32 m about his feet), so the side toward the lamp is
lighter and the side away darker; `side_k` = `SIDE_K` (0.3) x the change of the lamp's screen x against the paint's (the painted
key turned by the camera's yaw against the lamp's), 0 at the opening yaw (the default view unchanged), +-0.22 at the figure's edges
half way round (yaw 180 from the opening), +-0.21 a quarter turn with the lamp on the camera's right (shadows to the lower left),
+-0.01 the other quarter turn (the lamp still on the camera's left, behind it). Cost: one varying and a multiply (no measurable change).
The kit's cards (only the fallback without kit3d.res) keep their paint. `--v3d-side=K` sets the strength (0 the paint alone).

**The cards' shadows.** A card faces the camera and leans back with it, so with a world lamp its shadow grew and shrank as the table
turned (the card seen edge-on from the lamp at one yaw, broadside at another). In the shadow pass (the view is not the camera's:
`INV_VIEW_MATRIX`'s z against `cam_b`) the men's, the trees' and the kit's cards now stand upright at the feet facing the lamp,
so a man's or a tree's shadow is the same length and width from every yaw; the drawn card is unchanged. At the opening yaw this
lengthens the men's shadows a little (the leaning card cast a short smudge; an upright 1.8 m figure under a 50 degree lamp casts
about 1.5 m).

**The shadow map.** Godot ignores `directional_shadow_max_distance` for an orthographic camera: the directional shadow covers the
camera's whole near-far range, and step one had near 1 m and far twice the camera's distance plus 200 m, so most of the map was
spent on empty air and at the phone's fit the houses had no shadows to speak of. `sync_camera` now fits near and far to the ground
in view (the screen's half height along the ground's slope in the view, the relief, the slab, 30 m for the tallest pieces and 10 m
spare), and the lamp uses two parallel splits at half that range (`SHADOW_SPLIT` 0.5: the near half of the ground, the screen's lower
half, gets its own map); shots `lamp/split2/` (844 x 390 fit and 0.3 zoom: one map against two; the two show the houses' shadows a
little crisper) and `lamp/cmp_wt_fit.png` (step one against the fitted range). `--v3d-splits=1|2|4` and `--v3d-split1=F` are the
testing aids. Cost, this desktop (RTX 3070, shared with other runs; one process switching the lamp's mode every second with the
battle running, 40 s, the GPU time per frame; `lamp/tools/ab_bench.gd`): West town 844 x 390 at the fit, shadows off 0.95 ms, one
map 1.44, two splits 1.24, four splits 1.55; battle_2000 844 x 390 1.09 / 1.21 / 1.30 / 1.35; at 1280 x 720 the machine was too
loaded to read (3.6-4.4 ms in every mode, the order of the modes not stable). So the two splits cost about 0.2-0.3 ms of GPU at the
fit on the desktop, no more than the one map.

**Checked.** v3d_test 4c (the lamp stands still at yaws 0 / 90 / 200, at the opening yaw), the whole of v3d_test, battle_screen_test
(three views), hud_fit_test, input_test (default view and 3D at yaw 0), custom_battle_test, lockstep_test, determinism_test
--only=deploy, menu_test; scripts clean. The web export builds (index.pck 18.97 MB, oblique.pck 16.08 MB); `webcheck -v3d` sees the
scene build with its 166 kit meshes but timed out on the men's probe at 0.1 fps in headless Chromium on a machine at load 30-50, and
step one's own export failed the same way in the same minutes (a load problem, not this change; to run again on a quiet machine). Shots: `lamp/before/` (step one) and `lamp/after/`
(the world lamp), battle_2000 and west_town at yaws 0 / 90 / 180 / 270, at the fit and zoom 2.5, 1280 x 720 and 844 x 390.

**Known.** The side term is a gradient, not a relighting: a figure's painted highlight stays on its left, only toned; the lamp
from behind the camera (half way round) still shows the paint's top-lit look; the cards' shadows are the figure's silhouette as
seen from the camera, cast from the lamp's side; the board's foam steps are lit by the lamp but most of the hills' look is painted;
the opening yaw decides where the lamp stands for the whole battle (a battle opening at 180 has it in the south-east); no device
check of the shadows' cost on the phone.
### The stone rolls and breaks (as built, 2026-11-06)

The owner: "I think instead of just showing a line, the rock should roll once it hits the ground, then it can break
apart or disappear." A stone that came down drew a dust ring and a fixed 8 m furrow line for 1.5 s and vanished.

**Where the rest point comes from.** The sim already decides how far a stone runs on: `_land_stone`'s plough (`m_plough`
cut by the slope, the trees and `_obs_run`'s walls and houses) along which it knocks men down, ending sooner where its
energy is spent on bodies (`SHOT_STOP`); a gun's ball runs on `m_plough` past its landing point at body height
(`_land_bolt`, cut where the line meets the ground or a work). No impact rule changed: the run the sim worked out is
written to its view-only impact ring (`fx_*`, never read by the sim, not hashed) as `fx_r` (the plough reached, or the
distance where the last man spent it), with `fx_k` (what it was: `FXK_STONE`, `FXK_BALL` (a gun's ball, `t_m_gun`; the
ring now holds gun balls too), `FXK_STRIKE` (a stone that struck a wall, tower or gate on its way: battle_sim.md "Shots
strike the walls they cross (as built, 2026-11-06)"), `FXK_BALL_STRIKE` (a ball stopped by a work, a house or the ground
before it came down), `FXK_BURST`) and `fx_h` (a strike's height up the face, dm). So the roll is drawn by the view from
the sim's own numbers: both peers draw the same rest point, and nothing new is in the state.

**The view** (`overlay._draw_impacts`, the overlay all three views draw through, so the CPU-fed soldier path and Graphics
Low get the same): on the view clock (`sim.tick - 1 + soldiers.alpha`, so it moves smoothly between ticks, as the missiles
do), for each ring entry up to 5 s old:
- *A stone that landed*: the dust ring where it came down (as before); the stone, a shaded ball (rim, body, highlight;
  0.9 m as the missile in flight), runs on along its flight at about 9 m/s on average, slowing evenly to a stop
  (`stone_run_at`: 0.3-2 s), its furrow following it from the landing point and fading after it stops; then, two in three
  (by the point: deterministic), it breaks into three tumbling five-sided fragments thrown out a metre or two with a small
  hop over one second, a puff where it broke; the third sinks into the ground over two seconds (smaller, lower, darker,
  fading).
- *A gun's ball*: one bounce over the first 40 % of its run (up to 1.6 m high, 0.2-0.5 s), a puff at the second touch, then
  the roll and its furrow (fainter), rest, and it sinks over two seconds.
- *A stone that struck a work* (`FXK_STRIKE`; also a stone that landed on a walk, a tower or a held roof, whose old upright
  ring stays): no ring, no furrow, no run; at the strike, `fx_h` up the face (upright in the oblique and 3D views), a pale
  flash, a burst of dust in three soft puffs swelling and settling down the face (plain discs, `_puff`: the cotton tufts did
  not read on pale masonry), and four fragments thrown back off the face falling under gravity to its foot, lying a moment
  and fading (1-3 s). A ball stopped there knocks out the dust and three small chips and drops to the foot.
- The missile's own flight ends at the strike: the sim's landing point is the strike and the soldier layer's
  `_pr_heights` takes the landing height from `pr_wh` (the strike's height), so the stone comes down onto the face at the
  height it met it, in all three views and both soldier paths (no shader change).
- Upright items stand at their own ground point (`_up` per item) in the oblique and 3D views; the top view draws the
  same at the ground, a stone in the air a little larger.

`overlay.impact_stats` counts what was drawn (running, breaking, sinking, shattering) for the tests; battle_screen_test
`_roll_cases` checks the run (from 0 to the full run, slowing, at rest at the end; the ball's bounce) and that a running
stone, a breaking and a sinking one and a shatter are drawn, in the top, oblique and 3D views. Shots at 844 x 390 in the
session scratchpad `proj/shots/` (`{roll,break,sink,ball,strike}_{top,oblique,3d}.png`, `ball_oblique_cpu.png`,
`strike_oblique_cpu.png`; `proj/roll_shot.gd`).

**Known.** The overlay draws over everything, so a rolling stone behind a house or a figure shows through it (the dust
ring did before); a scattered gun ball that strikes a work before its landing point is still drawn flying on to its landing
point (the strike's dust comes at the face when it lands: the sim's trace is at landing, unchanged); no ricochet off walls;
the fragments are flat polygons, not meshes in the 3D view; no device check.

### Tracks on the board (as built, 2026-11-06, view only)

The owner: "We should also look at adding some details like footsteps in the mud/snow/dirt." A ground-marks layer over the
board: `game/track_layer.gd` (one per battle, `Battle.tracks`; `--no-tracks` turns it off). **The texture:** one SubViewport,
RGBA8, 2 texels per metre (at most 2048 on a side, so a 600 x 320 m field is 1200 x 640, 3 MB; a 1 km field gets 2,048 x 1,229
at 1.2 px/m), cleared when the battle opens, never redrawn whole: once per sim second (`_process` on the sim's tick; tests call
`stamp()`) it draws one small mesh of soft bands, additively (`blend_add`), under a full rectangle that subtracts the fade
(`blend_sub`; 0.9 / 255 a second with the fraction carried between passes, so a full-strength mark is gone in about 280 s and
reads for about two minutes). Two passes in one frame share one update (a fast-forward cannot lose a stamp). No node per
footprint, no per-man draw: a unit costs one 16-vertex band a second. **What stamps** (positions read from the sim, never
written back): each foot unit's centroid since its last stamp, if it moved at least 1 m (and not more than 25 m: arrivals
restart the trail), a band as wide as its front (`u_files * file_sp`) into R; cavalry into B (hoof churn); each artillery
engine and each wagon, ram and siege tower (equipment) as two ruts 0.64 m wide at the gauge (1.6 / 1.8 / 3 m) into G; a stone's (or ball's)
furrow, stamped 2 s after it came down (the sim's `fx_` ring, `fx_r` the run it ploughed, a ball's first 40 % its bounce) in G
and a scuff where it landed in R, none for a strike on a work (the rolling stone's own furrow line in the overlay is gone: the
roll, the dust ring and the fragments stay there; a ring entry overwritten inside those 2 s in very heavy fire loses its furrow). Hidden enemy units (fog, `hidden_from` for the viewer's side) leave none; gun crews
and ships' crews none. The bands ramp up over the first metres of each second's move and down over the next, so a trail is
even whatever the speed. **The ground kind table** (`GROUND_ROWS`, one `Vector3` per kind: foot, wheel, hoof strength; kind
from the sim's 4 m vegetation cell: grass 0.8 / 0.8 / 0.75, road, street, plaza and settlement ground 1 / 1 / 0.95, ploughland
0.95, woods 0.5, water 0) times `weather_mul`, the hook for the weather pass (snow: a bigger multiplier and a different dark
in the shader; mud: the same). **The shaders:** the sampling is in `terrain_body.gdshaderinc`'s `terrain_col`, so the top and
oblique terrain and the 3D board mesh share it (`marks_tex`, `marks_size_px` set on the terrain layer's material and copied to
the 3D board by `copy_params`): worn ground is the grass trodden down to wet brown earth with a ragged edge (a noise
threshold on the wear, so a thin trail is patchy and the edge breaks up; a quarter darker on ground that was bare earth
already); close up (under 0.25 m a pixel) boot prints, one blob per 0.55 m cell, denser with traffic; ruts two dark lines;
hoof churn dark clods in a worn patch. Water is left alone; a settlement's street sprite and decals still draw over the
board, so a town's streets show no tracks (known). **Cost** (this desktop, 1280 x 720, battle_2000 after 120 s of battle, marks on and off in 3 s blocks alternating in one
process because other agents loaded the machine: GPU median on / off 2.90 / 2.94 ms top, 2.71 / 2.79 oblique, 2.59 / 2.62 3D,
so no GPU cost; frame time medians 14.3 / 15.1, 11.9 / 11.2, 10.8 / 10.4 ms, inside the load's noise of about 1 ms; the stamp
pass 0.54 ms average and 1.6 ms worst, once a second). The phone's share is one more texture read per ground pixel and, on worn
ground, about forty ALU of noise: guess +0.1 to 0.3 ms on the Tab S7, to be checked on the device. tests/battle_screen_test.gd `_track_cases` (headless: the
layer's counters; windowed: the texture's pixels): blank at the start, stamped after a march, ruts behind a gun, hoof
churn behind horse, a furrow stamped from a stone's landing.

**Known.** Trails are bands as wide as the unit, so a column leaves a slab with ragged edges, not a line of boot prints
(prints show only close up); the head of a trail starts abruptly; a town's streets show none; the 2,048-texel cap makes a
big field's marks coarser (1.2 px/m at 1 km); the marks are in the camera's 3D board as well but the decals drawn over the
ground (the Paths hatch, the street sprite) hide them; snow, mud and rain are the weather pass; no device check yet.
### Footprints (as built, 2026-11-06, view only)

The owner, of the first tracks pass: "the footsteps need another pass. Right now they just generate like a plow. They should actually be a
footstep pattern on the ground for each soldier that fades over time. We should think of how to make it as cheap as possible." Per-man prints
on top of "Tracks on the board", nothing under `sim/` or `campaign/` (the sim is only read). Two parts, both in `game/print_layer.gd` (a child
of the `TrackLayer`, `TrackLayer.footprints`), the look in `game/prints_stamp.gdshader` (the stamp) and `game/prints.gdshaderinc` (the board's
sampling, included by `terrain_body.gdshaderinc`).

- **The print ring.** A capped ring (`CAP` 49,152 entries, the oldest overwritten) of four floats a print in one `PackedFloat32Array` (x m,
  y m, a code = heading + 8 x (type + 4 x ground kind), the sim second): 0.8 MB. Filled from the sim's soldier arrays (`pos_x`, `pos_y`,
  `unit_of`, `state`), a tenth of the men every sim tick (so each man once a sim second and the cost spread over the frames; `SLICES`): a
  man's accumulator is the distance from his last print; each `STRIDE_M` 0.7 m of it makes one print along the line he walked, the feet
  alternating 0.22 m left and right, the heading that of the segment; a man who did not walk a stride costs a compare. A rider's four hooves
  (two near, two far, staggered along and across, a little scatter) every 1.6 m. Left out: gun crews, ships' crews, units hidden from the
  viewer, water; guns, wagons, rams and towers keep the ruts of the coarse layer. A jump over 25 m restarts a man's trail.
- **The detail window.** A SubViewport (the window is 256 m square: 2048 texels at 8 a metre on High, 1024 at 4 on Low) round the camera's
  look-at point (the ground under the screen's centre from `Battle._screen_to_world`, which is right in the oblique and 3D views, where the
  Camera2D is not in ground px). RGBA8, because a SubViewport has no single-channel or RG format in the compatibility renderer: R the
  print's second mod 256, G 1 (the coverage: alpha blending makes it the shape), B its darkness; 16 MB on High, 4 MB on Low (the
  prints' own float texture 0.8 MB and the MultiMesh's identity buffer 1.5 MB more). `transparent_bg` so a clear is 0 (the project's
  clear colour is not black). A stamp batch (the prints made since the last, once a sim second) is one MultiMesh draw, additive over
  nothing cleared: one instance per print, the vertex shader reads the print from the ring as a float texture (`texelFetch` on
  `INSTANCE_ID`, `first` the ring index of the batch's first print) and places and turns a quad (0.58 x 0.26 m for a boot, 0.42 m for
  a hoof, a little bigger than real so a few texels can draw it; x 1.5 on Low), the fragment draws a boot (sole and heel, the right foot
  mirrored) or a round hoof. So a print costs four float stores on the CPU and one instanced quad on the GPU, no node, no per-print
  transform. The window **re-stamps in full** from the ring (cleared first, `CLEAR_MODE_ALWAYS` for that update) when the look-at point
  leaves the middle half of the window (more than a quarter of its width from the centre, at most four times a second) and every `RESTAMP_S` 100 sim
  seconds (the time channel wraps at 256 s). Two flushes in one frame share one render (the second carries the first's prints and
  its clear). The 2D canvas culls a MultiMesh by its AABB, so `custom_aabb` is huge (the quads are placed by the shader; without it a
  window that does not contain the origin drew nothing).
- **The look.** `prints_dark` in the board shader: the stored darkness, the blur sharpened to an edge (the window is bilinear), faded by
  age (`FADE_S` 90 s, smoothed) and by zoom (gone beyond 0.4 to 0.9 m a pixel, where the coarse layer's wear carries the look); darker on
  streets, earth and damp ground than on grass (the strength a print is stamped with is `GROUND_ROWS` x `weather_mul`, so the weather pass
  scales the table as before; the print colour is one constant in `terrain_body.gdshaderinc`, the snow hook: on white a dark print reads
  as it is). The coarse layer's foot band is stamped at 0.4 (`FOOT_WEAR`) and hoof churn at 0.4 (`HOOF_WEAR`), and drawn fainter near the
  camera, so near the camera the prints are the look and far away the wear is; the old per-cell boot blobs of the shader are gone.
- **Cost** (this desktop, RTX 3070, 1280 x 720, quality High, 1,429 men marching in eight units from the start, 8 s after 3 s of warm-up,
  frame average ms before -> after, a shared machine so +-0.5 ms of noise: top 2.82 -> 2.37 (quiet run; 3.63 -> 4.14 and 4.07 -> 3.94
  while the load was 14), oblique 2.47 -> 2.50 (4.92 -> 3.29 loaded), 3D 2.45 -> 2.58 (2.41 for the repeat before; its repeat after was
  lost): on a quiet machine 0 to +0.15 ms, GPU within 0.1 ms. The CPU's slice (a tenth of the men, once a sim tick): 0.25-0.39 ms average, 0.67-1.2 ms worst (2.5 once
  under load); the batch landing (`flush`, the ring's upload and one draw): 0.24-0.5 ms worst, once a second. At 60 fps that is about 0.03 ms
  a frame on average, with a 0.3-0.4 ms slice in one frame in six. **The phone** (3 to 4 times this CPU): about 1.2-1.5 ms in the frame that
  carries a slice, about 0.15 ms averaged, plus the one more texture read in the ground shader, inside the window only; the 4 MB / 16 MB
  window and 2.3 MB for the ring are the memory. A full army marching leaves about 25 s of prints in a 49 k ring (1,400 men make 3,000
  prints a second), so a re-stamp after a long pan keeps the last 25 s, while the texture itself keeps every print the window has
  seen. Tests: `battle_screen_test._track_cases` (the ring empty at the start, a march makes boots of both feet and hoof prints, the unit
  left standing none, the window stamped, a re-stamp when the camera leaves it).
- **Known.** Boots read as dark ovals with a heel at the close zoom (a boot is 4 to 5 texels, so the sole and heel only hint); hoof prints
  pile into churn lines behind a squadron; a town's streets and decals draw over the board and show none; the window is 256 m, so a very far
  zoom shows the coarse wear only; the ring holds about 25 s of prints for a whole army on a re-stamp; prints hide with fog only at the
  moment they are made; no device check; snow (white ground, dark prints) waits for the weather pass.

### The flash and the smoke (as built, 2026-11-06, view only)

The owner, after the 3D view: "The muzzle flashes should be more of a flash instead of a small sprite rendered, and the smoke should
look more like cotton or something physical that dissipates." View only (nothing under `sim/` or `campaign/`, no hash, no lockstep
input). The per-man, per-shot rule of "The muzzle flash fires per man, per shot" is untouched: `Overlay._flash_add` still starts one
flash per gun missile at the man's muzzle (0.12 s a musket, 0.06 s a pistol), `tests/muzzle_flash_probe.gd` and
`battle_screen_test._flash_cases` pass as they were.

- **The flash is light.** `GunSmoke.flash` is now three additive layers from a new flash tile of the smoke atlas (a white-hot core,
  yellow, orange, a dim red halo, the edge broken by noise): a halo about 6 x the man's flash size in radius (about 2 m for a
  musket, 1.3 m for a pistol, a few metres on the ground and the men round him), a glow at 42 % of it and the core at 15 %, all
  falling off as strength squared (a snap, gone in about 0.1 s), plus a short flame spike along the shot. The gun engines' and ships'
  flash is the same shape at 1.4 x the puff's size and lasts `GunSmoke.FLASH_S` 0.2 s (was 0.09). The top and oblique views draw it
  on an additive child of the overlay (`Overlay._addn`: a `CanvasItemMaterial` ADD in the top view; `fx_add_lift.gdshader` /
  `fx_add_lift3d.gdshader`, the board lifts with `blend_add`, in the oblique and 3D views), so it brightens the ground and the men
  under it instead of painting an orange sprite over them; the sea battle (no additive layer) draws the engines' flash on its own.
- **The 3D view's flash** (`game/fx3d.gd`, a node of `View3D`; `fx_flash3d.gdshader`): one MultiMesh of additive billboards (three
  per flash, depth-tested so a flash behind a house does not show, pushed toward the camera so the ground does not cut it) and the
  light: the live flashes are gathered into clusters of 6 m cells, one per volley position and not per man, the strongest 8 each an
  `OmniLight3D` from a pool (range 9 m, 22 m for an engine, no shadow, energy 2.4 x strength; none on Graphics Low) that lights the
  ground, the men's bases and the houses. The men and the smoke are unshaded shaders a real light does not reach, so the same
  clusters are the `flash_pts` uniform of `fx_light3d.gdshaderinc` (a warm lift within 8 m, in `soldiers3d.gdshaderinc` and
  `fx_smoke3d.gdshader`), so the men's faces and the puffs near a flash catch it.
- **The smoke is cotton.** The four cloud tiles are re-baked with body (`GunSmoke.texture`): every lobe is a small sphere (3, 4, 3 and 5
  lobes), the lobes' heights summed and lit with a wrapped Lambert from the upper left (the sprites' key and the 3D lamp), a cool
  shaded underside, a brighter thin rim (the light passing the fibres) and fibre noise on the edge. A bank puff is now a CLUSTER of three
  such lobes (`GunSmoke.collect`: three sprites, 84 / 72 / 60 % of the puff's radius, each its own tile, spreading apart as the puff ages,
  billowing, turning slowly) that rises, drifts with the wind, grows and thins over `LIFE` 7 s (was 10); the volley's puffs still merge
  into a bank and the long-fire haze lingers after it. A ring puff and a dust kick (the stone's landing, the gun engines' ring) are one
  sprite as before (puff kind 2 and 1). `collect` fills one buffer of sprites (ground point, height, offset, radius, alpha, tile) that the
  overlay draws in the 2D views and the 3D view turns into billboards: the same shapes in all three.
- **The 3D view's smoke** (`fx_smoke3d.gdshader`): one MultiMesh of lit billboards (up to 880), the same atlas, depth-tested and not
  written to depth, so a puff behind a house or a man is hidden and one in front of them covers them; the haze as large soft billboards
  at 2 m. The overlay keeps the puffs, ages them and spawns them (one source for the three views and the tests); `Overlay.fx3d`
  switches its own smoke and flash drawing off while the 3D layer is alive.
- **Cost** (this desktop, RTX 3070, 2,000 men in 20 musket companies both attacking, quality High, vsync off, 8 s each, the other
  agents' load on the machine; frame avg / p95 / GPU ms, before = HEAD 1dc0710 in a scratch copy; one run each on a quiet
  minute, so about +-0.7 ms of noise; `first` = the 8 s of the opening volleys, `minute` = after 60 s of fire with the puff cap of 280
  reached). 1280 x 720: top first 3.76 / 5.56 / 1.02 -> 4.95 / 7.69 / 1.16, minute 3.69 / 5.45 / 0.99 -> 5.20 / 7.69 / 1.13; oblique first
  4.12 / 6.00 / 1.04 -> 4.68 / 6.79 / 1.03, minute 4.50 / 7.07 / 1.09 -> 3.96 / 6.09 / 0.94; 3D first 4.25 / 6.28 / 0.97 -> 4.67 / 6.87 / 1.07,
  minute 4.52 / 6.87 / 1.07 -> 4.82 / 7.10 / 1.13. 844 x 390: top first 3.83 / 5.61 / 0.91 -> 3.90 / 5.51 / 0.91, minute 3.95 / 6.09 / 0.92 ->
  3.72 / 5.75 / 0.94; oblique first 4.04 / 5.98 / 0.95 -> 4.90 / 7.15 / 1.04, minute 4.14 / 6.28 / 0.98 -> 5.24 / 7.91 / 1.04; 3D first
  4.41 / 6.64 / 0.98 -> 4.89 / 7.20 / 1.01, minute 4.74 / 7.31 / 1.01 -> 5.18 / 7.87 / 1.04. So the frame costs 0 to +1.5 ms (the
  CPU side: the effects' view cost, `Overlay.fx_us` plus `Fx3D.us_total`, 0.26-0.44 ms before and 0.8-0.95 ms after in a smoke-filled
  minute, 0.25-0.8 in the first seconds), the GPU +-0.1 ms. What cost the most while building: the ground height read for every puff
  (now read every 6th frame per puff and baked into the sprite's height), three sprites a puff (a puff past 55 % of its life is two).
  **The phone** has about 3 to 4 times this desktop's CPU: +1.5 to +2.5 ms a frame at the cap in a smoke-filled minute on High; Low
  caps the puffs at 70 and has no haze and no lights (a quarter of the sprites, about +0.5 ms there). No device check yet.
- **Shots** (844 x 390, a 100-man musket line firing at 60 m, the flash frame held at full strength, then 3 s on; session scratchpad
  `fx/shots/{before,after}_{top,oblique,3d}_{flash,3s}.png`). Probe and tests: `tests/muzzle_flash_probe.gd` (both soldier paths, both
  views), `battle_screen_test` (the flash cases in three views), `v3d_test` part 8 (the billboard flashes equal the flashes alive,
  at most 8 lights, the smoke as billboards, nothing once spent).
- **Known.** The smoke is not sorted back to front (older to newer in the buffer); the 3D smoke does not fade at the ground (no depth
  texture in the compatibility renderer), so a puff touching a house or a man shows a hard edge there; the haze stays flat soft
  discs; a wind that changes does not exist (a fixed battle wind); the flash light on the men is a uniform, not a shadowed light; a
  flash's glow in the top and oblique views has no depth (it lights a man behind a wall); sea battles keep the plain-blend flash; no
  device check; the lights cost the terrain's fragment shader up to eight lights for 0.1 s at a time (not measured on a phone).

### Bodies lie where they fell (as built, 2026-11-06, view only)

The owner: "the dead bodies seem to need a pass as well. They disappear or are never shown on the map. They should spawn below
the soldier that actually dies, not just randomly under the unit." and, from the phone, "it is most noticeable on the 3D
battlefield". **This supersedes the casualty paragraph of tabletop pass 1 (the 60 s life, the fade, 40 a unit, 2,000 in all, a
routed unit's dead lifted off).**

- **Diagnosis** (the probe: `bench_2000` for 2,400 ticks, 693 men dead; the shots: a 100-man line that loses 50 men at once,
  marches 50 m on, then routs, 844 x 390). The sim keeps a dead man exactly where and as he fell: 0 of 693 moved or turned in
  any later tick, and a death removes him from his unit's slots, so the unit's march never reaches him. The body was never
  drawn "under the unit" by position. What made the bodies vanish: (1) **the 3D view's alpha cut** (the cards write depth, so
  `ALPHA_SCISSOR_THRESHOLD` 0.5) turned the 60 s fade into a drop at about 27 s: after the line marched 46 s no body was left at
  all in 3D (top and oblique, alpha-blended, showed them fading); the bases dropped at the same moment (`v_b.y < 0.5`); (2) a
  routing unit's casualties were sent off the field with it (the screen showed nothing at all where 50 had fallen); (3) 60 s and
  40 a unit (a 100-man unit losing 80 showed 40) and 2,000 in all; (4) 13 % of the dead (90 of 693: cavalry and runners hit
  mid-stride) carried a stale previous place from their last tick, and the shaders' interpolation between it and the position
  made the body wobble by up to one tick's travel each tick.
- **As built.** `SoldierLayer._casualties` (once a tick, inside `upload`) records a man the first tick he is seen dead (state 4):
  his position and facing from the sim's arrays at that tick, his side, the tick (`_cas_x`, `_cas_y`, `_cas_f`, `_cas_s`,
  `_cas_dt`; `body_record(i)`). The record is the view's own; nothing afterwards (the unit's slots, a rout, a march) writes it.
  The body keeps its last death frame (the shaders' state 4: the top-down sprite lying on the board, the base under it dim) for
  **the whole battle**: no fade, no per-unit cap, the routed unit's dead stay. The field holds `CAS_TOTAL` 4,000 bodies; past
  that the oldest sink into the ground over `CAS_SINK` 10 s (the sink rides in the state word's heading code, 4 + 16 x 32..1: the
  2D views fade the sprite, the 3D view lowers the card under the board's surface by 0.4 m, so the alpha cut never shows) and are
  sent off the field. A state-4 man's previous place is set to his current one in the shaders (soldiers.gdshaderinc `place`,
  `place_ob`; soldier_bases.gdshaderinc; soldiers3d.gdshaderinc), so no body wobbles. Order: top and oblique draw the corpses
  layer first (layer pass 0, already so), the 3D cards by depth (a body is a flat card 5 cm over the board, the bases 3 cm, the
  standing cards pushed toward the camera), so a body under a marching unit is under the men in all three views; both soldier
  paths (texture and CPU-fed) read the same state words.
- **Cost** (this desktop, load 15-35, 1280 x 720, 6,000 men of which 3,960 dead and 2,040 alive, bodies drawn against the same
  field with the bodies sent off, avg frame ms of four 3 s blocks, vsync off): top 4.74 / 4.84, oblique 4.98 / 4.97, 3D 5.10 /
  4.95 (the 3D bodies +0.15 ms; GPU render time within 0.1 ms in all three, 0.2-0.7 ms). The casualty pass averaged 5 us a tick,
  worst 34 us on `bench_2000` (it was 50 us: the per-unit queues are gone), and 0 us in a tick where nothing died. **The phone**
  (3 to 4 times this CPU, the texture path or the CPU path alike): the pass is under 0.1 ms; 4,000 bodies +0.5 ms of vertex and
  fill at most on a phone GPU (a body is the same instance the living cost, a quad; none of them has a new draw call).
- **Tests.** `battle_screen_test` `_casualty_cases` (three views): a line loses 50 of 100 men, each body within 0.3 m of the
  death point from the layer's CPU buffer, the same after the unit marched 47 m and after it routed (all 50 still state 4), the
  record equal to the sim's position and facing at the death tick, none lost under the cap in 2,400 ticks (693 of 693), and a cap
  of 150 sinks and removes the oldest (the newest 150 all lie). Shots (844 x 390) before and after in the session scratchpad
  `dead/shots/{before,after}_{top,oblique,3d}_{a_stand,b_marched,c_routed}.png`.
- **Known.** A death in the same tick as a unit gains a man (reinforcement) is not recorded by the alive-count watch (the body
  is still drawn, only the cap's order misses it); the oblique view's ghost pass (a man behind a wall piece) still draws no
  corpse; a body is the death frame's sprite, not a pose of the man's own weapon; the dead of a unit hidden by fog are drawn
  (the battlefield's memory); 4,000 bodies not measured on a phone; the 3D sink hides the card by depth, so a body sinks
  through its own base too.
### The weather pass, the look (as built, 2026-11-06, view only)

The first half of the owner's two-pass weather plan ("With the new 3D look we could do thunderstorms and weather events and snow couldn't we? Seasons I suppose." / "I agree on the 2 pass setup."): the look. Nothing under `sim/` or `campaign/` changed; the weather is a **view parameter**, a string on the battle's setup (`Battle.weather`, e.g. `"storm,winter"`), read by `game/weather.gd` and drawn by the layers below. The rules half (rain fouling powder, snow slowing the march, fog cutting sight, storms stopping landings and lobs, the weather a sim parameter from the campaign state, Company of Heroes 2's blizzards as the model) reads the same `Weather.spec()` later.

- **Kinds and seasons** (`Weather.KINDS`, `SEASONS`; tokens in any order, `--weather=storm,winter`, web `?weather=storm,winter`, the sandbox picker): clear, overcast, drizzle / rain / downpour (rain density .3 / .62 / 1), thunderstorm (downpour and lightning), light snow / snow / blizzard (snow density .4 / .7 / 1, cover .7 / 1 / 1), fog; and spring / summer / autumn / winter, which combine with any kind (`rain,autumn`, `snow,winter`; a winter without a snow kind is drab, not white). `Weather.spec(w)` is the one table: the screen multiply, the veil, the fog's visibility in metres, rain and snow density, wet, cover, mud, the 3D lamp's and ambient's factors against a clear day, the wind's slant, the season's grade.
- **Shader globals, no plumbing** (`game/weather.gdshaderinc`, registered in `project.godot` [shader_globals], set once a battle by `Weather.apply_globals`, neutral again when the Battle leaves the tree): `wx_surf` = (wet, snow cover, mud, gloss), `wx_tmul` / `wx_tadd` = the season's grade. The board (`terrain_body.gdshaderinc`, so all three views): the season grade first on the ground (not water, little on streets), then the snow cover (toward white, a little of the ground's own tone kept, less on rock and streets), then the tracks over it (trodden snow is a slush grey, mud darker), then the wet darkening; on the 3D board a wet gloss (`terrain3d.gdshader`: roughness and specular by wetness, none under snow and none on Low). The trees (`trees3d`, `trees_kit`, `trees`): the season grade on the canopy, snow whitening the crown's upper half. The kit's roofs (the palette's roof class 0.7) and the up-facing wall tops whiten under snow in `battlekit.gdshader`, `battlekit3d.gdshaderinc` and `kit_mesh3d.gdshader`. `TrackLayer.weather_mul` (the hook the tracks pass left) is set to 1 + .25 x mud: rain and snow stamp harder.
- **The screen layer** (`game/weather_layer.gd`, a CanvasLayer under the HUD like the diorama lens, built only for a non-clear weather): a multiplying rect (the kind's dimming and cast: a multiply blend, no screen read), a veil rect with a vertical gradient (the haze; fog in the top and oblique views is a distance fade worked out from the zoom's visible metres and the tilt: the far, top of the screen foggier), the lightning's additive rect, and in the top and oblique views the **rain and snow**: one full-screen procedural shader of three parallax layers (cell grids of streaks leaning with the wind, or flakes swaying; the camera's pan moves the near layers more; one layer and half the density on Low), nothing per drop.
- **The 3D view** (`game/weather3d.gd`, `weather_precip3d.gdshader`): the rain and snow are **one MultiMesh** (5,000 streaks at most for rain, 6,000 flakes, scaled by the kind's density, a quarter on Low) whose positions are the instance index hashed in the vertex shader: a box that follows the camera's target (the drops stand still in the world when the camera pans), the quad cut from the orthographic camera's axes (a streak along the fall's projection, a round flake), depth-tested (a drop behind a house is hidden), no depth write; one draw, no node per drop, no per-frame buffer upload. The lamp and the ambient: the kind's factors (overcast .3 / 2.2, rain .3 / 2.2, storm .2 / 2.3, snow .35 / 1.7: the shadows fade as the direct light drops and the ambient rises, the total about a clear day's) and the lamp's colour toward grey; the environment's depth fog (`fog_depth_begin / end` refitted every frame to the camera's distance and the kind's visibility, which reaches the unshaded cards as well) for fog, rain, snow and storm.
- **Lightning** (view side only: its own `RandomNumberGenerator` seeded from the battle's seed, advanced by frame time, never the sim's): one strike every 6-18 s (the first in 1.5-5 s), a flicker of 3-4 strokes from three patterns, `flash` 0..1 decaying at e^-16t; the 3D view lifts the lamp's energy by 2.2 x flash, the ambient by 1.2 x flash and cools the lamp's colour for those frames (back to the base value when it ends: v3d_test part 9), every view draws the additive rect (0.34 x flash in 2D, 0.18 in 3D). None on Low ("the dimming only").
- **Picker and mapping**: the sandbox's Weather and Season dropdowns (setup keys `weather` and `season`, view only; ui.md); `--weather=` / `?weather=` override the setup. The campaign battle passes `Weather.for_campaign(turn, pack, seed)`: the campaign has two turns a year (`CStorm.season`: even turns summer, odd winter); Rome summer = clear (a quarter overcast), winter = overcast or snow (40 %) or fog; the West (no snow) summer turns, the wet season / hurricane season, = rain, drizzle, an overcast or a storm (12 %), the winter turns the dry season = clear (a quarter overcast); the seed and turn pick between them. The tint only, no rules.
- **Budgets**: Low keeps the multiply and the haze (cheap), thins the rain and snow to a quarter (3D) or one layer at half density (2D), no gloss, no lightning, no lights. High: the 3D board gains no extra light; three blended full-screen rects at most plus the precipitation (3D: one MultiMesh draw).
- **Cost** (this desktop, RTX 3070, 1,000-2,000 men: battle_2000, quality High, vsync off, 8 s each after a 3 s warm-up, frame avg ms / GPU ms, one run each under load 5-10 so about +-0.4 ms of noise; clear / rain / snow / storm). 1280 x 720: top 5.29 / 5.27 / 4.90 / 5.30 (GPU 1.32 / 1.35 / 1.24 / 1.42), oblique 5.71 / 5.44 / 4.93 / 5.37 (1.53 / 1.50 / 1.37 / 1.43), 3D 5.22 / 5.11 / 4.95 / 5.08 (1.36 / 1.33 / 1.28 / 1.34); 844 x 390: top 4.85 / 4.93 / 4.73 / 4.97 (1.20 / 1.30 / 1.15 / 1.25), oblique 5.09 / 5.53 / 4.89 / 4.90 (1.41 / 1.52 / 1.38 / 1.38), 3D 4.83 / 4.66 / 4.66 / 4.69 (1.18 / 1.14 / 1.14 / 1.16). So the weather costs 0 to +0.4 ms on the frame (inside the noise; the worst, oblique rain at 844 x 390, +0.44) and +-0.1 ms GPU, against the +1.5 ms allowed; the 3D draw calls +12 to +13 (the volume, the layer's rects), 3D triangles +6,000 to +10,000. **The phone** has about 3 to 4 times this desktop's CPU but the layer's CPU is a handful of uniforms a frame (no buffer upload: the 3D drops are hashed in the vertex stage), so about +0.1-0.3 ms; the GPU is the cost there: three full-screen blended rects and the 2D layers' procedural shader (3 layers of hash and smoothsteps per pixel; the 3D volume's overdraw of 5,000 thin quads), estimated +1 to +2.5 ms on High at 844 x 390 and a high pixel ratio, about +0.5 to +1 on Low (the multiply and the veil, one precipitation layer, a quarter of the drops). Not measured on a device.
- **A fix before landing** (the owner, on his phone: "the rain is upside down, looks like it is raining up from the floor"): the top and oblique views' streaks moved up (the cell's phase ran backwards against screen y, which grows downward, and the tail trailed the wrong side of the head); now the head's place grows with time and the tail trails above it. The 3D volume was checked against the same two-frame test (a streak's head is its lower end, `y` falls along world -Y with the wind's lean, projected on the camera's axes): all three views fall down; frames 0.1 s apart in the session scratchpad `weather/seq.png`.
- **Shots** (844 x 390, session scratchpad `weather/shots/`): rain, thunderstorm at the flash frame, snow with tracks, fog, autumn and winter clear, in the three views over a field (battle_2000) and a West town. Tests: `battle_screen_test` (`_weather_cases`, three views: every kind builds its layer with the precipitation alive only when it rains or snows, a strike flashes and ends, the fog is on in 3D, a clear day builds nothing, the sim's hash is the same under every weather, `weather_mul` neutral after), `v3d_test` part 9 (the lamp's spike returns to its value, the fog's depth ramp, the rain volume, the flakes).
- **The hooks for the rules half**: `Weather.spec(w)` (rain, snow, wet, cover, fog_m, storm), `Weather.parse` / `join` (a weather is a string: it will become a sim scenario key and a campaign-state field), `Weather.for_campaign` (the season's mapping, the place the campaign state will replace), `TrackLayer.weather_mul`, the layer's `strike()` (a storm's strikes a sim event), the shader globals (the board's wetness and snow as a sim-driven ramp, a snowfall that builds up over a battle rather than the full cover from the first frame).
- **Known.** The town's streets and decals draw over the board and show no snow or wet; trampled snow is the track layer's slab (a worn strip), no footprints in snow close up beyond the layer's own; the men's cards take the screen multiply and not the lamp (in 3D they are unshaded), so a storm dims them by the same grade as the board but never gets their own shadows softer; fog hides the sea's colour only through the veil; the flash lights nothing in the 2D views but the additive rect; no splashes or ripples where the rain lands; no wind change over a battle; no rain sound or thunder (the audio half of the pass); the winter bare-tree sheet does not exist (a grey tint and snow on the crowns instead); the sea battles have no weather; no device check of the cost on a phone.

### Weather variety (as built, 2026-11-07, view only)

The owner: "For a little added variety, can we have snow without snowfall? and overcast but without rain? Light rain and heavy thunderstorm?" Overcast (no rain) and drizzle already existed, so the pass adds a ground token apart from the sky and a heavier storm. Nothing in `sim/` or `campaign/`.
- **Ground tokens** (`Weather.parse` returns `kind`, `season`, `ground`; tokens in any order): `snowcover` (aliases snow_cover, snowy) puts the snow cover (`cover` 1, mud 0.8: the board, hills, tree crowns, kit roofs and wall tops, the tracks' dark prints) under any sky with nothing falling ("clear,winter,snowcover", "overcast,snowcover"); `wet` (aliases wetground) puts the wet darkening and gloss and the heavier stamps (`wet` 0.85, mud 0.7) on the board with no rain ("overcast,wet", "clear,autumn,wet"). The snow kinds imply snowcover and the rain kinds wet, as before. `wet` used to be an alias of rain: it is now the ground. `Weather.is_clear` is false for a clear day with a ground token (the layers are built; no MultiMesh, the precipitation rect hidden).
- **Heavy storm** `tempest` (picker "Heavy thunderstorm"; alias heavystorm): rain 1.0 against the thunderstorm's now 0.8 (the downpour's count; 3D 5,000 streaks High, a quarter on Low), darker multiply, veil and lamp (`lamp_k` 0.15), fog 300 m, wind 0.6 (the streaks lean 25 % more in 3D), strikes every 3-8 s (the storm 6-18 s) of 4-6 strokes (`HEAVY_PATTERNS`), the lamp spike and the ambient spike 1.6 x (`storm_k`), the flash rect 1.3 x, a bluer lamp; none on Low (as the storm).
- **Picker**: the sandbox's setup row reads Sky / Season / Ground (As it comes, Snow cover, Wet; the key `wx_ground`), `--weather=` and `?weather=` take the tokens; hud_fit_test passes.
- **Campaign** (`Weather.for_campaign`, from the turn and the battle's seed, the state the view reads, the same on both peers): Rome winter snow 25 %, fog 8 %, overcast 17 %, snow lying without snowfall ("overcast,winter,snowcover" or "clear,winter,snowcover") 50 %; summer unchanged. West wet turns: heavy storm 5 %, thunderstorm 7 %, rain 28 %, "overcast,summer,wet" 18 %, drizzle 22 %, overcast 20 %; dry turns unchanged.
- Tests: `battle_screen_test._weather_cases` (snowcover and wet: no flakes or streaks alive; tempest denser than storm with its layer; the token parse; the campaign mapping gives the new looks; the sim hash the same), v3d_test part 9 (the heavy storm's bigger spike returns). Shots at 844 x 390 in the session scratchpad wx2/shots/. Known: the heavy storm's cost, see STATUS; no rain or thunder audio; the ground tokens on a town's streets and decals as before (none).
- **Snow flakes smaller** (the owner, from the phone: "the flakes are HUGE"): 3D flake size a third (0.0025 of the view size, the blizzard 0.0032; was 0.0075), the 2D layer's radius 1.0 / 1.6 / 2.2 px by parallax layer (was 2.4 / 4.2 / 6.0; the blizzard 1.3 x), the counts unchanged.
- **Snow on every top of the kit** (the owner: "snow should be on the top of all of the walls as well"): `kit_mesh3d.gdshader` whitens every face whose world normal looks up (N.y from 0.5 to 0.8, feathered by the baked paint's grain) at full strength, roofs as before, none on vertical faces; `battlekit.gdshader` (top and oblique) does the same from the sprite normal (nz 0.78 to 0.97, 0.9 strength, was 0.22) for every mask class, so wall walks, tower decks, parapet and merlon tops, drums, palisade tops and rubble take it. A few instructions in the fragment stage, no geometry. The Season dropdown's tip: "The tint; pick a snow kind or Ground: snow cover for snow". Known: the shots found no wall in frame (the camera aids land on the town's houses), so the before / after (scratchpad wx2/shots/fort_before_* / fort_after_*) show the houses' flat tops going white, the walls not seen.

- **The rules half (2026-11-09)**: the view now reads the battle's weather from the sim's scenario and the campaign state, never choosing its own: `Battle._ld_scenario` takes the scenario's `"weather"` (the campaign's pending battle `b["weather"]`, decided by the rules in campaign/cweather.gd; the custom battle's picks), `--weather=` / `?weather=` reaching the sim as well as the look; `Weather.for_campaign` is now a wrapper over `CWeather.for_turn` kept for the view tests. The rules: battle_sim.md "Weather in battle (as built, 2026-11-09)".

## Men on the walk surface and stones with depth (as built, 2026-11-07)

Three fixes from one Rome siege on the owner's phone in the 3D view. Part 1 and part 2 are view only (no `sim/` or `campaign/` change); part 3 is names (`campaign/data/rome.gd`, see campaign_rules.md "The Rome specials' names").

**1. "The siege units are below the floor of the palisade on some of the walls."** A probe (a garrisoned siege, every man with `u_wall > 0`, against the kit's wall rows `WK_WALK`, `BattleKit._ob_wall`, and the kit3d.res meshes' top faces; the list is `decks.md`) found the wall stretches and the stockade's walk exact (`wall_h`, 650 men, 0 dm off) and four kinds of piece whose deck did not meet the height the men are drawn at (`SoldierLayer._stand_dm`, the sim's `wall_h`):
- the gates' jambs, lintel top and inner deck stood at `max(wall_h + 1, 7 hw / 4) + 0.3`, 1-4 m over the men on the walk beside them (walls 3: +39 dm); now flush at `wall_h` (`BattleKit._ob_gate_rows`: `jh = hm`, the lintel's top at `jh`), the stockade's gate the same;
- the square tower's platform at `9.9 x r / 6.1`, 2-3 m over its men; now at `wall_h` (`_ob_sqtower` takes the walk height), in the oblique view too;
- the round tower (`tower_round` mesh, deck 10.0 x `r / 6.4`: 7.8-10.9 m over 5-9 m walls: its men stood inside it, hidden), the timber tower (`tower_timber`, platform 2.8 under a 4.4 m log ring: its men floated 2-4 m above the platform) and the West fort's bastion (deck 5.0): the mesh is fitted in the vertex stage (`kit_mesh3d.gdshader`: below the deck's height the body is stretched or squeezed to `wall_h`, above it the parapet keeps its own size, a timber tower's log ring at 0.3 so it reads as the stockade's stake line); the instance's custom data carries (deck height in the mesh, walk height m, scale above), `View3D.DECK_FIT` / `_deck_fit`; a tower is lower on a low wall, its deck level with the walk the men cross onto it;
- the flat roofs the men hold (`BattleKit.DECK_DM`: house_flat_s 32, house_flat_m 35, shop 38, governor 70): the table ignored the instance's scale (0.63-1.22 in a West town: 1.2 m high to 0.8 m low), now `DECK_DM x sy`, as the mesh scales.
A ship's deck is the crew's by construction (`ship_layer` freeboard = `_unit_ext`'s formula), except on a sinking ship (the hull's freeboard x 0.6, the crew's unchanged; open). The round tower's sprite card in the oblique view is unchanged (the men there still stand at `wall_h`). Test: `battle_screen_test._deck_cases` (3D): a stone city of walls 3 and a palisade town stepped 6 s, 282 and 212 men on the walls, none with a walk surface over them, none off it, every round and timber tower fitted to the wall height. Shots (844 x 390, before / after: a tower with its men hidden / on the deck, a gate, a wall, a palisade) in `/home/ggiordano/.cache/sc_look/shots/{before,after}/`.

**2. "The exploding rocks look good, except they are drawn over the houses ... " and "The boulders are actually drawn over everything, so landing and rolling in an enemy army is a bit odd."** The flying stone was already a card in the 3D scene with depth (`projectiles3d.gdshaderinc`); what the 2D overlay drew over the scene was everything after it came down: `Overlay._draw_impacts` (the dust ring, the roll, the bounce, the chips, the shatter at a wall's face) and the dust and blast of `_draw_fx` (`FX_BLAST` the explosive stone's flash, ring and smoke; `FX_DUST`, `FX_CHIP`, `FX_RUIN`). `game/impacts3d.gd` (a child of `Fx3D`, 3D view only) draws them in the scene: one MultiMesh of little spheres (`fx_stone3d.gdshader`, 8 x 4: a stone or ball at its place on its run, its chips falling, a sinking one lower and darker, lit half-Lambert along the world lamp), one of ground discs (`fx_disc3d.gdshader`: the soft shadow under a stone in the air, the stones' roll and the flying ones from the projectile slots, the dust ring where one came down, the blast's ring; depth-tested, 8 cm over the ground), and the dust, flash and smoke as billboards with depth appended to the smoke MultiMesh (`Fx3D._update_smoke`, up to 140 more). A house or a line of men in front hides them: a stone that lands behind a house is no longer drawn over its roof (shots `stones_before_over_house.png` / `stones_after_hidden_behind_house.png`). While the layer is alive `Overlay.impacts3d` keeps the overlay's draws off (the fire arrows' flames stay the overlay's; `impact_stats` is counted by the layer so the old test still reads it). The same sim rings and the same run, break, sink and shatter rules (`Overlay.stone_run_at`, its constants), a rolling stone's size kept readable at any zoom. Oblique view: the stone's drawing order against a house is the overlay's, behind the sorted kit, as before; not changed (open: the oblique ghost pass). Top view unchanged. Cost (3 stone-thrower units of 18 against two spear blocks, 3D, High, 1280 x 720, vsync off, 8 s after 3 s, two runs each, frame ms before / after): 3.44 / 3.51 and 3.34 / 3.36, GPU 1.09 / 1.15 and 1.08 / 1.10; the layer's CPU 0.14 ms a frame on average (13 puffs, 12 discs, 8 spheres at most in that run); the phone about 3-4 x. Test: `battle_screen_test._roll_frame` (3D): the layer drew spheres, discs and dust and the overlay none.

### Stage A, the 3D-only gaps (as built, 2026-11-09)

The owner's decision (2026-11-09, after playing the 3D view on his phone): the 3D battle view becomes the only battle view; the plan is in four stages (A the gaps, B 3D the only view, C delete the flat code, D the sea screen in 3D). Stage A adds to 3D what the flat views still did; the flat views are untouched. Built here: G1, G2, G3, G4, G9, G10, G11 (G5 the men-behind-walls ghost and G6 the map camera are another pass).

- **G1, one download.** `sprites_ob`, `battlekit_ob` (the atlases, `kit3d_albedo.png`, `kit3d.res`) are in `index.pck`: the "Web" export preset no longer excludes them (only `assets/kit_ob` stays out), the "Web oblique pack" preset and the `--export-pack` step of `tools/export_web.sh` are gone (the script deletes a stale `oblique.pck`), `game/oblique_pack.gd` shrank to `sheets_present()`, `wanted()` (always false) and `ensure()` (null: nothing to wait for), the battle no longer waits or draws Top (`BoardView.web_top` is set false), the Options Battle view row no longer starts a fetch, `BattleWarm` no longer waits for a mount. `index.pck` 19,149,540 -> 35,190,028 bytes (+16.04 MB, the old `oblique.pck` was 16,084,308); `build_stamp.txt` keeps the `ob:` hash. `--battle-view=top|oblique|3d` (and `?battle-view=`) work as before. `tests/oblique_pack_test.gd` now checks the resources, the trivial `ensure` and the export files (17 checks).
- **G9, webcheck.** The default flow's battle part is the 3D view: a West town (the kit meshes, `V3D_PROBE ... path=v3d-gpu`), `?soldiers=cpu` (`v3d-cpu`), `?v3d-probe-fail=1` (the gpu probe sees 0 pixels, the view switches to the compatible shaders, which draw) and the next battle on the remembered path. `-v3d` and `-soldiers` run that same flow (`-v3d` is accepted as before); `-oblique` is the one-download check (an Oblique battle draws from the main pack, no `oblique pack` line, `/oblique.pck` is a 404). `View3D._probe` now reads the web query for `--v3d-probe-fail` (`SoldierLayer._launch_args`).
- **G2, devices.** `prints_stamp.gdshader` reads its ring texture in a vertex stage (`texelFetch`), the thing the compatible path exists for, so there the footprints drew nothing and the work behind them (the ring fill, the stamp batches, a 16 MB window) was wasted. Chosen: **footprints off on the compatible 3D path**, the cheaper of the two (feeding the ring per instance through the MultiMesh's custom data means a 2.4 MB buffer upload a second and a second shader; not worth it for a device that is on Low anyway). `BoardView.vtf_off` (set at the battle's start from the soldiers preference or `--soldiers=cpu`, and by `View3D._use_compatible` when the probe fails), `PrintLayer.process` returns and stops its window; the Options Soldiers tip says "in the 3D view it draws no footprints". Graphics Low alone keeps the prints (the Low window is 1024 px). Telemetry: a new `battle_view` event 10 s into a battle (`Battle._send_look`): `view` (3d / oblique / top), `v3d_path` (gpu / cpu / ""), `quality` and `quality_pref`, `fps_first10` (mean over the first 10 s of frames, `frames`, `seconds`), `prints_off`, `soldiers`, `scenario`. The server stores telemetry as opaque JSON lines, so no Go change. Not done: the device pass (Tab S7, the phone, High and Low), the owner's.
- **G10, Quality Auto in 3D.** `TerrainLayer._process` (the first-3-seconds measurement, under 40 fps, Low on the compatible soldiers preference) runs while the layer is hidden in 3D (`visible = false` does not stop `_process`; v3d_test checks it), but its downgrade only reached the 2D layers and trees. `TerrainLayer.apply_quality` now calls `View3D.apply_quality()`: lamp shadows off (the board's painted hill shade takes over), the board's `low` parameter, the ground decals, the pooled flash lights dropped (`Fx3D.drop_lights`), the precipitation quartered (`Weather3D.apply_quality`) and the weather layer's lightning off. Left for the next battle: the board mesh cap, the kit meshes (kept on Low anyway) and the footprints window's size. v3d_test part 10 checks each of these after `Quality.session_low = true` and `apply_quality()`; the downgrade checks run only when Graphics is Auto and the soldiers path is gpu (`--quality=auto --soldiers=gpu`; with a saved High, `--quality=high` or the compatible path the branch is skipped and only the hidden-layer, footprint and telemetry checks run).
- **G11, painterly.** The 3D honours Options > Battle look: the board is the terrain shader's body with the 2D material's parameters (diorama's splat, steps and foam bands, painterly's softer shade), the ground decals' board flag, the smoke tint and the quantised heights read `BattleLook.is_diorama()`; the two shots (west_town, `--battle-look=diorama|painterly`, 844 x 390) differ in the ground, the contour steps and the tree edge. The row stays. One line in ui.md.
- **Verification (2026-11-09).** v3d_test `--quality=high` and `--quality=auto --soldiers=gpu` PASS (part 10's telemetry stand-in is a Node, since `Battle._tele` is typed Node); oblique_pack_test (17 checks), battle_screen_test, custom_battle_test, lockstep_test, determinism_test --only=deploy, menu_test PASS; hud_fit_test PASS (1809 checks; windowed it stalls at low frame rates on an occluded window, run with `--disable-vsync --max-fps 60`); scripts clean; export 35,192,716 bytes with no `oblique.pck`; webcheck's full default flow PASS against the worktree's export. The nettest browsers carry `&server=<url>`: without it the page's origin probe (6 s) timed out on this machine and the page fell back to the default server, at HEAD too.
- **G3, G4: input and tutorial in 3D** are in ui.md "Stage A, input and tutorial in 3D".


### The ghost and the map camera (as built, 2026-11-09)

Stage A, G5 and G6 (the owner's answers of 2026-11-09 to the plan's questions 2 and 3: "Men behind houses and walls should show a ghost"; "a top down camera as an overview is good, it can be a key and a chit. No need for a gesture"). View only; no sim, campaign or net change, no state hash moves.

**G5, the ghost.** In 3D depth hides a man behind a house, a wall, a tower or a crest and only the marker shows. Built: a faint own-side silhouette drawn where the depth test hid him.

- **The renderer's choice: the stencil buffer**, not a depth compare. The Compatibility renderer of Godot 4.7.2 has `stencil_mode` in spatial shaders (a statement after `render_mode`, not a render mode; checked on the desktop GL driver). The men's shader (`soldiers3d.gdshader`) writes stencil 1 (`stencil_mode write, compare_always, 1;`) in the opaque pass wherever a man is drawn (an alpha-cut fragment that passed the depth test); the ghost (`game/soldiers3d_ghost.gdshader`, the same include with `#define GHOST`, a second `MultiMeshInstance3D` on the men's own MultiMesh: no second buffer) draws in the transparent pass with `depth_test_disabled, depth_draw_never` and `stencil_mode read, compare_not_equal, 1`, so it lands only where no man was drawn: behind a building, a wall, a tower, a crest, a tree (and not over another man of the line: a man hidden by a man in front is not ghosted, which a depth compare would do and which would grey the whole formation). A visible man is never ghosted, with no depth bias to tune: his own pixels carry the stencil, so a man on a wall walk seen through a parapet or at the tower's deck fit is ghosted only where he really is hidden. The depth-texture compare (a `hint_depth_texture` read with a bias) was the alternative: it needs a bias per piece (the deck fits differ by metres) and ghosts a man over the man in front.
- **The silhouette.** Flat, the card's alpha cut (the sheet's silhouette, no sprite detail), the faction's palette colour (palette texel 0, lightened 18 %), `ghost_k` 0.35 (`View3D.GHOST_K`), fading with the view's size: from the full strength at a view 150 m high (`GHOST_NEAR_M`) to 0.3 of it at 500 m (`GHOST_FAR_M`, `GHOST_FAR_K`), since a speck of men through a roof is clutter. Own men only: the vertex stage throws away a card whose side is not `own_side` (the viewer's `viewer_side & 1`, so allies on the same side count, an enemy never, and fog and sight stay honest: a unit hidden from the viewer has no men in the buffer) and the dead and the engines (`gskip`).
- **High and the GPU path only.** Not built on Graphics Low or on the compatible soldiers path (`View3D._build_men`); dropped when the view goes Low mid-battle (`apply_quality`) or switches to the compatible shaders (`_use_compatible`) through `_drop_ghost`. `--ghost=0` turns it off for a run (shots, the cost). The men's stencil write stays on every path (the compatible shader has none).
- **The web: checked, works (2026-11-09).** The Godot web template creates the WebGL2 context with Emscripten's default attributes, so the page's `getContextAttributes()` says `stencil=false`, `STENCIL_BITS` 0 (the default framebuffer has none); the 3D scene renders into the renderer's own buffers, which carry the stencil, so the test holds. `webcheck -ghost` (a skirmish, `?soldiers=gpu&quality=high`, `?ghost-probe`; `View3D._ghost_probe`, headless Chromium on swiftshader, so software GL) pauses, zooms to an own unit and compares the frame with the ghost pass shown and hidden: in the open 0 pixels changed (2 units), and as a positive control with the men's pass hidden (nothing writes stencil) 437 changed, so the pass does draw where the stencil is unset. `?ghost=0` works on the web too (`SoldierLayer._launch_args`). Headless needs `quality=high` (the Auto measurement at 0.6 fps drops to Low and the ghost with it). Still unchecked: real GPUs on the Tab S7 and the phone (the owner's device pass); the depth-texture compare stays the fallback if one lacks it.
- **Cost** (`tests/v3d_shot.gd --bench=8 --ticks=400 --quality=high --soldiers=gpu`, 1280 x 720, two runs each, a loaded machine; `--ghost=0` is the pass off, the men's stencil write still in; frame ms avg / p95, GPU ms, draw calls): battle_2000 (1989 men, fit view) off 5.07 / 8.23, 5.01 / 7.87, GPU 1.44 / 1.42, 875 draws; on 5.05 / 8.18, 4.92 / 7.72, GPU 1.43 / 1.42, 876 draws; west_fort_storm (605 men) off 4.04 / 5.29, 4.07 / 5.32, GPU 1.16 / 1.17, 673 draws; on 4.13 / 5.47, 4.09 / 5.37, GPU 1.17 / 1.17, 674 draws. The pass is one more draw call and no measurable cost at the fit (the men are specks and mostly not hidden; the fort's +0.05 ms is within the runs' spread). Before the whole change (the men's shader without the stencil write, ghost off): battle_2000 4.94 / 7.59 and 4.97 / 7.85, GPU 1.43 / 1.42, 951 draws; west_fort_storm 4.14 / 5.47, GPU 1.19, 749 draws: so the stencil write and the pass together cost nothing measurable on this machine (the runs' spread is about 0.1 ms; the draw counts differ by the state sorting, not by work). The Tab S7's and the phone's cost is not measured.
- **Tests** (`tests/v3d_test.gd` part 11, `--quality=high --soldiers=gpu`): a hidden own unit leaves ghost pixels of its faction's colour at its men's chest positions (the frame with the pass shown differs from the one without by 0.94 in summed channels and moves toward the faction colour), an enemy unit behind the same house leaves none (0.000), an own unit in the open is not ghosted over itself (0.000), Graphics Low (the pass dropped; and a battle built with `Quality.session_low`) draws none.
- **Shots** (`~/.cache/sc_drop_a2/shots/`, 1280 x 720 and 844 x 390, `ghost_<scene>_<size>_g0.png` before and `_g1.png` after; the own unit set down by a scratch script behind the building or the wall): `ghost_west_town` (men behind a big house), `ghost_west_fort` (men behind a roofed building inside the fort), `ghost_rome_siege` (siege_punic, men behind the gate's wall: the ghost shows through the wall face while the men on the wall walk, visible, are not ghosted).

**G6, the map camera.** The tilt of the free camera stays 25-60 degrees; the map camera is a preset outside that clamp. Built: `Battle._map_set` (key **N**, the compass chit in the top bar; ui.md "The map camera, the chit and the key"): yaw 0, tilt 85 (`V3D_MAP_TILT`), the fit of the whole battle (the deployment zones too in the deployment phase), the saved camera back on the second press, a turn or a tilt down leaves it.

- **`BoardView.set_view` near 90.** Nothing divides by the tilt's cosine: at 85 degrees `ob_c` (the ground depth) is 0.996, `ob_s` 0.087 and `lift_k` 0.114 (the stored lifts at 40 degrees scaled down, so hills flatten on the board's own transform, as from above they should). `to_world` / `to_board` round-trip to 0.000 px and `Camera3D.unproject_position` agrees with the canvas transform to 0.00 px at 85 degrees (v3d_test); the camera's near / far (`View3D.sync_camera`) use `max(sin e, 0.1)` and are right at 85.
- **The cards seen from overhead.** A standing card seen from 85 degrees is the painted oblique figure laid in the camera's plane, extending north of his feet: a man at the south wall of a house has his body drawn under the house's roof and cut off. Chosen: **from 75 degrees (`cam_b.y > 0.966`) the men lie on the board as the top-down atlas frames** (the stand-in's flat path of `soldiers3d.gdshaderinc`, rotated by their facing, the bases and the shading as before), in the camera's own pass only; the lamp's shadow pass keeps the standing card, so a man's shadow is the same (a long streak to the lamp's far side at this tilt, readable as a figure's shadow). Chosen over lying the standing cards flatter (a partial squash still smears the figure and needs a blend per tilt). The top-down frames exist for every set the 2D top view drew. The ghost uses the same path (flat silhouettes).
- **Shadows and weather at 85.** The lamp's shadow map is fitted by `cam.near / far` from the same formula, so the houses' and trees' shadows are the right length (shots `map_west_town_*`); the precipitation volume (one MultiMesh of streaks along the wind) reads from above as long diagonal strokes over the board, dense but legible, men and flags still readable (shot `map_west_town_storm.png`, storm and winter); nothing in the weather layer assumes a tilt below 60.
- **The clamp and the fit.** `_v3d_turn` returns for a tilt up in the map camera (85 is past the 60 clamp: nothing to add), and for any turn or a tilt down it leaves the map camera first (to the clamp's steepest, 60, keeping yaw 0, zoom and place) and goes on; `_fit_camera(true)` is the usual fit (the same HUD-clear rectangle and margins) over the armies' extent and the zones. Pan and zoom are untouched (`_clamp_camera` reads `BoardView.board_field()` at the current tilt).
- **Tests** (v3d_test part 12, hud_fit_test `_top_check`): the chit is in the 3D view's top bar and not in the flat views; N and the chit enter (yaw 0.000, tilt 85.0, chit pressed), lift_k 0.114; every army's extent (52 points) and, in a deployment, both deployment zones are inside the frame (overshoot 0 px); pan and zoom keep it; a tilt up changes nothing, a turn and a tilt down leave it and un-press the chit; the second press (key or chit) restores yaw 37, tilt 33, zoom 1.70 and the position; the men are drawn from above (107 of 121 samples around a unit differ from its middle); hud_fit_test: the chit is 46 x 42 px (as high as Pause) inside the viewport, clear of its neighbours at 844 x 390 and 1280 x 720.
- **Shots**: `map_battle_2000_<size>.png` (and `_pre`, the camera before), `map_west_town_<size>.png`, `map_west_town_close_<size>.png` (the men as top-down frames), `map_west_town_storm.png` (heavy weather from above).
- **Open.** The device pass (the ghost on the Tab S7 and the phone; the map camera on the phone's touch layout); the map camera is a snap, no ease; the shadows of the men from overhead are long streaks; the compass chit has no label (the tip says what it is); the map camera is not remembered across battles.

## Stage B, the 3D view is the only view (as built, 2026-11-09)

The owner (2026-11-07): "I don't think I want to maintain the other views, I want to focus on the 3D and drop the other 2 views." Stage A (the 3D-only gaps, the ghost, the map camera) landed 2026-11-09; this is stage B: the 3D view is the only view players get, the flat views' code stays in the tree as a hidden developer aid until stage C deletes it (after the owner's play days and his Tab S7 check); stage D moves the sea screen to 3D.

- **Players.** `BoardView.pref()` always answers "3d": a saved `[video] battle_view` of top or oblique (an old settings file) reads as 3d, the Options sets none (the Battle view and Crest ghost rows are gone, ui.md "Stage B"), and the web query parameter is honoured for 3d only (a `?battle-view=oblique` link opens the 3D view). `BoardView.crest_ghost_pref` answers only `--crest-ghost=`.
- **The developer aid** (what stage C removes): `--battle-view=top|oblique` on the command line and the tests' `BoardView.force`; `BoardView.oblique`, `web_top`, the flat layers' branches and every shader of the flat paths are untouched. The campaign's city preview and the sea battle screen are 2D and keep the top-down kit atlases.
- **Tests** default to 3D: battle_screen_test runs its [3d] pass alone (`-- --all-views` runs top, oblique, 3d as before), hud_fit_test the same flag, muzzle_flash_probe and held_height_shot default to 3D (`--top`, `--oblique`, `--view=`); menu_test checks the removed rows and the old setting. The shot scripts that force a flat view are left for stage C.
- **The view contract** (checked by grep and by reading): nothing under `sim/`, `campaign/` or `game/net/` refers to BoardView, view3d, View3D, v3d or battle_view; the view is only the BoardView statics and `Battle.view3d`; the co-op rebind (`Battle._rebind` sets `view3d.sim`) follows the session's sim, and `Lockstep.restore` restores the same sim object in place. One view-side gap found and fixed: `View3D._GroundDraw.sim` (the city's ground canvas) kept the sim the battle was built with when a co-op session replaced it; `_ground_canvas_refresh` now follows `sim` and redraws once.
- **Stage C will delete:** see the removal inventory in the plan (kit_occluder, ground_depth, the flat soldier, base, projectile and terrain shaders, the trims of overlay, soldier_layer and battlekit, `web_top`, the other `force` values, the flat passes of the tests, the shot scripts forcing a flat view).


### The room's builders: table3d.gd (as built, 2026-11-09, view only)

Stage D1 of the sea battle in 3D moved the room's builders out of `game/view3d.gd` into `game/table3d.gd` as static functions so two views
stand their boards in the same room: `Table3D.build_env(host, shadows)` (the environment, the world lamp with its two shadow splits, the
`--v3d-splits=` aids), `lamp_basis()`, `slab_mesh(edges, foot)` (the cut sides from four runs of top points and their outward normals),
`slab_material(band_m, foot, flock, resin)` and `table(centre, board_rect, size)`; the constants (`AMBIENT`, `LAMP`, `LAMP_DIR`,
`SHADOW_SPLIT`, `SLAB_BELOW`, `TABLE_BELOW`) live there and View3D's names are aliases. View3D calls them with the numbers it had (v3d_test
passes unchanged); nothing there reads a sim or BoardView. `board_slab3d.gdshader` gained `resin_k` / `resin_col`: 0 (the default) is the
land board's foam layers, 1 a cast-resin board (the sea's: the layers above the MDF foot read as resin in its depth colour, lighter toward
the top with a pale meniscus). The sea view's board is the field plus a 300 m margin at y 0 with a 3 m slab and the table 3x the field.

## Soldier sheets under 4096 (as built, 2026-11-09)

The fault: on the owner's Samsung Tab S7 (Adreno 650, Chrome, WebGL 2.0) a 3D battle drew the board, towns and kit but every soldier as a
black box; in the map camera (tilt 85, the small top-down atlas frames) the men drew right. The oblique soldier sheets
`assets/sprites_ob/atlas_shade.png` and `atlas_mask.png` were 4096 x 5784 px; every other texture the 3D view samples is at most
2048 x 2496. A texture taller than the context's MAX_TEXTURE_SIZE (4096 there) is incomplete and samples black.

The design (option A, two pages; the frames' pixels and rects are untouched, so the look is the same):
- A tighter single 4096 x 4096 sheet cannot hold the frames: the 3,640 distinct frames are 19.5 M px (4096 x 4096 is 16.8 M), the current
  shelf packing already fills 82 % of the sheet by frame area (88 % with the 4 px alignment steps), so there is no 30 % to win.
  A texture array needs a runtime build from two images and a different loader; two ordinary imported textures were the smaller change.
- `tools/sprites/pack.py` cuts the packed sheet pair at the empty row band nearest the middle that no frame crosses (`split_pages`):
  page 0 `atlas_shade.png` / `atlas_mask.png` (4096 x 2894), page 1 `atlas_shade_1.png` / `atlas_mask_1.png` (4096 x 2890); the mask is
  cut at the same row as its shade. Total PNG bytes 10.23 MB -> 10.24 MB (lossless, no rescale; the web index.pck is reported in STATUS).
- Frame rects stay in the pages stacked ("virtual sheet", 4096 x 5784; the table, `SIZE`, the tests unchanged): a frame at
  y >= `split` (2894) is in page 1 at y - split. No frame crosses the cut and every strip lies in one page.
- Manifest version 2: `atlas.pages` (shade, mask, y, size per page) and `atlas.split`; the unit entries lose their shade / mask names.
  `SpriteOb._load_ob` refuses another version with `SpriteOb.load_error` ("manifest.json is version 1, this build reads version 2
  (re-pack: ... --repack)") and a warning, falling back to the stand-in or flat figures. `pack.py --oblique` writes the new layout from
  rendered frames; `pack.py --oblique --repack` converts a version 1 pack in place with no render (the frames are not kept in the repo).
- Shaders: `game/sprite_pages_ob.gdshaderinc` (included by `soldiers.gdshaderinc` and `soldiers3d.gdshaderinc`, so the gpu and cpu
  paths, the ghost pass and the 2D oblique path) declares `ob_shade1`, `ob_mask1`, `ob_sheet1` (page 1's size) and `ob_split`;
  `ob_read(page0, page1, px)` branches on `px.y >= ob_split` and samples with `textureGrad` using the derivatives taken before the
  branch (GLSL ES 3.0 forbids implicit-LOD reads in non-uniform flow; no second read, no extra texture cost); `ob_read_lod0` for the
  2D occlusion edge test. `ob_sheet` is now page 0's size. `SpriteOb.apply_sheets(mat)` sets all of it for both layers.
- The three old shot scripts that reloaded the sheets from files (rome_battle_shot, rome_audit_shot, rome_town_cav_shot) no longer do.
- Tests: `oblique_sheets_test` checks the version, two pages within 4096, mask paired page for page, the pages stacking to the atlas,
  no frame crossing the cut, `SPLIT_Y`, both pages loaded by `SpriteOb`, and the refusal of a version 1 manifest.

### The ship models and the one ship look (as built, 2026-11-09, view only)

`tools/battlekit/export_ships.py` (Blender) and `ships3d_res.gd` make `assets/battlekit_ob/ships3d.res` and `ships3d_albedo.png` (ten ship
models, 14,438 triangles, a painted swatch atlas, a mask class in UV2.x and a baked occlusion in UV2.y; the kit3d pipeline's shape,
without the Cycles bake: the swatches are painted with numpy, the occlusion is mathutils BVH rays). The sea battle's 3D view
(`game/sea_ship3d.gd` `model()`, `sea_ship3d_model.gdshader`) draws the hull from them with the faction's colour through the mask; the
land battle's shore ships (`game/ship_layer.gd` `_model3`) read the same model as flat triangles, so a ship looks the same in both. The
sea view's scale is toy (2 x) and its water a live displaced swell with a resin finish (sea.md "stage D2"). Reference: the owner's OcCre kit
photos (Endeavour for the frigate class, Santa Maria for the galleon, the schooners for the sloop, the Black Swan and Buccaneer for the
brigantine). Command: see `tools/battlekit/README.md`.


## Muzzle flashes light only what is near (as built, 2026-11-11)

The owner: "Muzzle flashes make all buildings on the whole terrain flash, it should only be the houses close to the muzzle flash."

**Cause.** The pooled flash lights (game/fx3d.gd, an OmniLight3D each, range 9 m small arms / 22 m guns, decay 1.3) reach the kit
meshes through their own `light()` functions (game/kit_mesh3d.gdshader:84, the same line in game/solid3d.gdshader and
game/battlekit3d.gdshaderinc), which add `LIGHT_COLOR / PI * (0.45 + 0.29 * ATTENUATION)`. The 0.45 is the lamp's flat share (the paint carries
its own light, the lamp adds only shadows), and it does not depend on ATTENUATION, which for a point light is its distance falloff. A
light is handed to a whole object whose box it touches (the compatible renderer picks lights per object, a MultiMesh being one object
of a whole kind of house), and for every fragment of such an object beyond the range ATTENUATION was 0 but the flat 0.45 stayed: every
house of a kind with one house near a flash lit up at full strength, eight pooled lights lit eight times that. The weather's lightning
is a different path (the lamp's and the ambient's energy, game/weather3d.gd `_apply_lamp`) and the gate flash (game/battlekit.gd
`_ob_gate_flash`) is a hit's, neither is touched by gunfire.

**Fix.** In the three `light()` functions a point light's share is multiplied by `smoothstep(0.0, 0.04, ATTENUATION)` (the directional
lamp, `LIGHT_IS_DIRECTIONAL`, unchanged): full strength inside about 8 m of a small-arms flash, falling smoothly to nothing at the
range. The ranges are now 12 m (small arms) and 25 m (guns), the two reaches asked for; the men's and smoke's `flash_pts` (8 m) were
already local. Low has no lights, the compatible path is the same code.

**Numbers** (tests/v3d_test.gd part 14, west_town, 8 musket flashes spread over the town, High, 1280 x 720, a 9 x 9 patch of each
roof, luminance change with the flash against without): houses within 15 m 0.227 before / 0.201 after (the look near the muzzle is
kept, the single flash's near house 0.184 / 0.141); houses 40-75 m from the nearest flash 0.051 before / 0.000 after; houses beyond
80 m 0.000 / 0.000; lightning still lifts a far house (0.32 to 0.53). The town is too small for a 300 m band with spread flashes, and one
flash alone showed no leak at 300 m even before. Cost (siege west_fort_storm, 6 lights, frame / render CPU / GPU ms): 4.25 / 1.33 / 0.76
before, 4.55 / 1.43 / 0.71 after (noise). Shots: ~/.cache/sc_flash/shots/before.png and after.png (the same flash frame over the town).

## Impact effects (as built, 2026-11-13)

The owner: "We should also add some impact effects to the cannon balls and to the rock thrower projectile impact." View only (`game/impacts3d.gd`, 3D view; nothing under `sim/`, `campaign/` or `game/net/`; no hash, golden or pin moved).

**Where the view learns of a landing.** The sim's fx ring (`BattleSim.fx_x / fx_y / fx_t / fx_k / fx_r / fx_h`, written by `_fx_add`, never hashed, never read by the sim) was already the source of the dust ring, the ball's hop and run and the stone's break (see "Men on the walk surface and stones with depth"). `Impacts3D._landed` now registers each ring slot the first time it sees it (`_regt` remembers the slot's `fx_t`) in a fixed pool of `IMP_MAX` = 24 records (the oldest dropped), each a kind, a size (ball or stone), the sim tick, the place, the height up a face and the shot's direction. Everything drawn from a record is a function of `sim.tick` minus its tick (10 ticks a second, as for the rest of the layer), so a replay or a joiner sees the same frames.

**What each kind shows.**
- Ball or stone on open ground (`IK_EARTH`): 7 (ball) or 10 (stone) dark clods thrown in a ring on ballistic arcs (`Overlay.FX_G`, 0.6-1.3 s up and down, then fading), one dust puff drifting with the weather's wind, a scar (soft dark blot with a darker core) that fades over 20 s (`SCAR_TICKS` 200; ball radius 1.8 m, stone 3.0 m). The stone's clods are bigger and a second, wider dust ring races out over the ground (to 6 m); its run, break into pieces and sinking are the existing `_stone_run`. The ball's hop and its puff are the sim's own (`fx_r`), unchanged.
- In water (`IK_WATER`; the sea by the veg grid's `V_WATER`, the sea gate's `C_WATER`, a river's channel outside its ford): a white column of seven stacked spheres rising and thinning, six droplets falling round it, a foam ring and a foam puff; the tan dust ring and the resting ball or stone are not drawn there (it sank).
- On a work's face (`FXK_STRIKE`, `FXK_BALL_STRIKE`; and a stone or ball landing on a wall's walk): the material is the obstacle cell just past the face (`obs_kind`): a gate or building gives brown splinters (8), stone (walls, towers, rock, cliff) pale chips (6), both thrown back and sideways and falling to the foot, with the existing dust burst. A ball stopped by open ground (`FXK_BALL_STRIKE` with no work) gives the earth burst. A stone striking open ground on its way shows nothing new. On men: the existing dust kick only, no gore.
- Explosive stones (`FXK_BURST`, `FX_BLAST`): unchanged (flash, ring, smoke), already in the game's look.
- Weather (`battle.wx_spec`, read once): mud darkens the clods (and whitens them under snow cover), and shrinks the dust (`dust_k` = 1 - 0.9 mud: a downpour has almost none; the existing dust ring is dimmed with it).
- Sound: the existing `stone_impact` / `bolt_impact` / `burst` clips (`Battle._au_land`); nothing added. No screen shake.

**Budgets.** Clods, chips and the column are spheres in the existing sphere MultiMesh (`SPH_MAX` 360 to 560), scars and rings are ground discs in the disc MultiMesh (`DISC_MAX` 300 to 360), dust the billboard puffs (`PUFF_MAX` 140 to 200): no node per impact. Records outside the view rect (grown 6 m) are skipped. Graphics Low draws only the cheap dust puff (and a single foam puff in water), no clods, scars or chips. `--impact-fx=0` turns the new records off (the bench's "before" and a testing aid).

**Measured** (`tests/impact_shot.gd --sc=guns --pre=250 --bench=15`, 16 field guns against six pike blocks, 1280 x 720, vsync off, frame ms mean / p95, before -> after): High 5.61 / 7.58 -> 5.81 / 7.75, Low 5.21 / 7.03 -> 5.08 / 6.68 (24 records live at the peak; the layer's CPU 0.11 -> 0.34 ms a frame on High, 0.10 -> 0.13 on Low; the phone about 3-4 x). Shots: `~/.cache/sc_fx/shots/` (`tests/impact_shot.gd`: a landing found in the sim, or `--inject=water|wood|stone`).

Open (as of 2026-11-13, closed by the next section): the clods and column are plain spheres; the ball's bounces show only the sim's hop puff; a palisade reads as stone or wood by its cell kind only; the wind blows along +x as the rain's streaks lean (the sim has no wind); no device check.

### Impact effects (as built, 2026-11-26)

View only (`game/impacts3d.gd`, `game/fx_clod3d.gdshader`, `game/fx_disc3d.gdshader`; nothing under `sim/` or `campaign/`, so the rules hash did not move). Pictures: `~/.cache/sc_fx/shots/{before,after}/`; tests: `tests/impact_fx_test.gd` (shapes, the pool, the cost line), `tests/impact_fx_shots.gd` (a river field, each case at the usual camera and close).
- **Clods of earth.** A ball or stone on open ground throws 9 (ball) or 12 (stone) lumpy clods (`fx_clod3d.gdshader`: the low sphere's vertices pushed in and out by a hash of the vertex and a per-clod seed, shaded flat per facet, so each is an angular lump with a lit top and dark underside), two thirds of them in a cone along the shot's direction and the rest in a ring, falling and lying, then fading; a fan of dry dirt on the ground in the same direction (a ground quad in the disc shader's new shape 2: rays out of the strike point, turned to the shot, 2.2 s); and a ragged scar (shape 3: an outline that wanders, a darker core under a stone) that fades over 20 s. The scar is a disc in the effects' own layer, not stamped into `game/track_layer.gd` (a stamp is permanent there; the fade is wanted).
- **The ground's colour.** From the battle's palette (`GroundPalette`, `sim.ter_info["palette"]`): the soil is the palette's grass darkened toward earth (sand-coloured on the arid and dry palettes), the fan the same lighter, mud darkens it, snow whitens it and the fan. On a road, plaza or the town's paving (the veg grid's `V_ROAD | V_PLAZA | V_URBAN` cells, `_surface`) the clods are pale chips in the palette's rock colour (3 more, smaller, faster), the fan grey dust and the scar a pale scuff, not a pit.
- **Water.** A column on a river or the sea's edge (the sea colour of the terrain material lightened toward foam, so the spray is the water's own colour): a narrow jet that shoots up (0.7 s), a crown of 7 lobes that opens at its top and droops, the jet breaking and falling with the crown sheeting down round it, 8 droplets, a flat mound of foam at its foot, two rings spreading on the surface (the second 0.5 s late), a foam puff. 4.0 s in all.
- **The second touch.** The sim has one hop (40 % of the run, `Overlay.stone_run_at`); there is no third bounce. The view now draws a small strike there (`_bounce`, from the age since the hop) on what is under the ball: water a 0.45-scale column with half the pieces, paving small chips, earth 4 small clods and a short fan with a small scar of 7 s; the sim's own hop puff stays.
- **Palisades.** What was read: the strike's material came from the one cell 1 m beyond the face point, and the face point lies on the cell's edge, so a strike on a thin 2 m stake palisade could read open ground (a gun ball: an earth burst; a stone: nothing). Camp palisade cells (`C_PALI`) are not struck at all (shots pass over them, `_obs_top` is 0) but would have read as stone chips. Now `_face_kind` reads 1, 0.5 and 2 m along the shot, a stake palisade's cell (`stk_c`, already in the sim, read only) is timber at once and `C_PALI` is timber; no sim change.
- **Cost** (`tests/impact_fx_test.gd --bench=12 --quality=high`, 4 field guns against six pike blocks, 1280 x 720, whole scene, frames with impacts live, the layer before -> after): primitives in a frame mean 131,198 -> 131,485 (+287), max 132,430 -> 133,142; draw calls mean 516.2 -> 513.2 (the scene's own swing), max 539 -> 540: one added draw call (the clod MultiMesh, 240 clods at 7 x 4 segments, the same triangles as the spheres they replace) and no new texture. Pools: clods 240, spheres 560, ground quads 360, records 24, all fixed; nothing is allocated in a frame.
- **Not done.** The sea view (`game/sea_fx3d.gd`) has its own splash code (a tapered column of 11 spheres, droplets, ring) that never read the land's: left as it is. Low quality draws the cheap puff only, as before. No device check. A fan under a stone that falls on a slope lies on the ground height at its centre only.

## Organic wood edges (as built, 2026-11-12)

The owner: "We have square corner cutouts of the forest when we are out in the field. This looks really unnatural." (a field
battle in the map camera: a large wood with straight edges and an L-shaped right-angle notch, a dark undergrowth tint with a hard
stepped outline). Cause, found with shots:

- **The generator carved rectangles** (`sim/mapgen.gd`, the field branch of the map build): the centre of both deployment zones was
  kept clear by two rectangles (x 15-85 % of the field, y 72 to 190 m either side of the centre) that `_forest` stamped to
  density 0 over the blobs. The blobs themselves are round, so the only straight lines and right angles on a field map were the
  carve: a 392 m ruler edge and 118 m vertical cuts (the owner's notch).
- **The view drew the cells exactly**: the ground shader read the 4 m cells (a linear-filtered texture, three density steps), the
  contour, the undergrowth tint and the crown discs all ran along cell sides; the tree layer scattered each cell's trees
  inside that cell, so they stopped dead at the cut; the crown lattice (one crown per 5.5 m cell, centres jittered +-0.35 cell)
  made rows along its axes.

What changed:

1. **Generator (hashed map data)**: the carve is `MapGen._clear_organic`: a rounded rectangle (corner radius 36 m) whose outline
   is moved by two octaves of integer lattice noise (`_vnoise`, 30 m and 11 m, from 6 m inside to 20 m outside the old rectangle)
   with a 10 m fringe of density 1 outside it, deterministic from the map seed; the excl entry carries a fifth element (1) to
   say so (landforms read only its first four, other callers' rectangles stay hard: settlements). The woods' own density field
   gets two octaves of lattice noise (36 m and 14 m, about +-12 % of a blob's height) before the thresholds, so an outline wanders
   instead of tracing a circle (field and crossing maps only: a settlement map's woods are unchanged, an emergent siege test
   ("fort fallback") moved with them). Integers only, no state change; every field and crossing map with woods changes (the four
   scenario goldens are flat, forest 0 maps: none moved).
2. **View (`game/wood_mask.gd`, `terrain_body.gdshaderinc` `woodmap`)**: the woods the view draws are their own 2 m texture: the
   cells read bilinear between cell centres through a two-octave warp (3.3 m at 14 m, 1.6 m at 5.5 m; `WoodMask`), R = density x 85
   as before. The floor tint, the crowns (discs now gated at density 0.27-0.40, were 0.18-0.30), the shadow, the felt and the
   rock gate read it; so do the trees and the tufts (`WoodMask.at()`), so tint, trees and tufts agree. The undergrowth tint
   fades over the warped, bilinear edge instead of a stepped line.
3. **Trees (`tree_layer.gd`)**: each tree is kept only where the drawn mask is above 0.15 and thins out with it (accept
   `1.4 m + 0.25` below density 1), its size and species take the local density, and a cell just outside a wood grows now and
   then a lone bush or sapling (30 % of the cells touching the drawn fringe), the edge's outliers. The crown lattice's jitter
   is the full cell (shader and layer, `* 1.0`; was `* 0.7`), so no rows of crowns.

Distances (tests/v3d_test.gd part 15, five generated maps, forest 25-40, kinds rolling / flat / hill / ridge / valley, 560 m field,
the outer 12-20 m left out): the drawn edge (the shader's 0.075 contour of the mask) against the rules' cell edge, both ways
(each drawn-edge texel to the nearest wood cell, each cell-boundary point to the nearest drawn-edge texel; a one-cell glade or notch
is drawn closed and left out): mean 1.1 - 1.2 m (limit 3), max 5.4 m (limit 6; the five maps 4.6, 5.4, 5.0, 5.4, 4.6). The longest
straight run of the drawn edge on one texel row or column 24 - 28 m (limit 30; the cells' own up to 60 m on a gentle blob side);
at most 7 tree clumps on a straight 20 m line at a wood's edge (limit 8). Cover, speed and sight still read the cells.

Cost: the mask is built once at load (the map-view terrain build 308 -> 397-419 ms on a 560 m map), the trees' layer
about the same (176 ms). Frame / GPU ms, 1280 x 720, 240 frames, three runs each, paused battle_2000 and the same with 40 % woods on rolling
ground, seed 5 (tests/wood_shots.gd --bench): battle_2000 3.63 / 0.47 before, 3.70 / 0.47 after; wooded 3.53 / 0.45 before,
3.79 / 0.65 after (the GPU figure swings 0.38 - 0.78 between runs of the same build: noise).
Shots: ~/.cache/sc_woods/shots/ (before_ / after_ map and normal at 1280 x 720 and 844 x 390).

## Ship models, the second pass: a class at a glance (as built, 2026-11-12)

The owner: new ship models "visibly different for their different roles", from his reference photos of wooden model kits
(`~/Documents/git/strategic_command_reference/Ships`: OcCre Buccaneer, HMS Endeavour, Black Swan, Polaris, Santa Maria, Albatros
schooner). View only (nothing under `sim/`, `campaign/` or `game/net/`; no hash or pin moved). The first pass (2026-11-09, "The ship
models and the one ship look") modelled ten rows from one plan; this one gives every row of `sim/sea_types.gd` (15) a hull of its own.

**The exporter** (`tools/battlekit/export_ships.py`, Blender for `mathutils` only): a `Hull` class lofts every row from a class plan
(half breadths, sheer, stepped decks with bulkheads, a raked stern, tumblehome), paints strakes by class (ochre gun stripes on black
for the frigate and the three-decker, mahogany and friezes for the galleon, tar for the fire ship) and fits the gunports with their
lids and guns run out, stern lights, galleries, quarter galleries, the taffrail, lanterns, the beakhead or head rails and figurehead,
the bowsprit, catheads and anchors, channels and deadeyes, and the deck furniture (hatches, boats, capstan, wheel, belfry, ladders).
Masts, yards, sails, a galley's oars and the corvus are not in the model (the rig stays dynamic).

**The class table** (what reads at a glance in a whole battle):

| Class | The look |
|---|---|
| sloop | a low flush racing hull, one cabin trunk, a long bowsprit, 4 small guns |
| brigantine | a low quarterdeck, a faction stripe along the rail, 6 guns, a boat on deck |
| frigate | long and lean: one ochre gun stripe end to end, low forecastle and quarterdeck, quarter galleries |
| galleon | short, fat and tall: the high narrow stern castle in three steps, the long low beakhead, checker friezes, two tiers |
| ship of the line | a wall: three ochre gun stripes on black (the chequer), a broad stern with two rows of lights, three lanterns |
| fire ship | an old tarred hulk, her ports triced open, the deck heaped with barrels and faggots, grapnels over the side |
| war canoe, piragua, great canoe, fire canoe | dugouts: the carved prow; the washstrakes and stern platform; the two tall posts and the canopy; the heap of brush and fire pots |
| lembos, trireme, quinquereme, Punic quinquereme | galleys: the open pirate boat; the outrigger, eye and ram; Rome's towers and the crow's post; Carthage's horse-head stern and crescent standards |
| corbita | the round Roman merchantman: the swan's neck at the stern, a deckhouse, steering oars, the cargo hatch |

**Hull heights.** The game's freeboard is capped at 3.6 m for the procedural slab (`clampf(beam * 0.28, 0.9, 3.6)`); the sailing classes
now get a hull height of their own (`hf`, a share of the length) and the exporter writes the main deck's height amidships as the
model's `fb`. `SeaShip.dims()` uses the model's `fb` (and a taller mast, `ln * 0.5` up to 46 m, was 0.46 up to 27) where the model
stands higher than the slab (sloop, brigantine, frigate, galleon, ship of the line, fire ship, corbita); galleys and canoes keep the old
freeboard (their models' `fb` equals the slab's), so the oars (`SeaOars.port`) and the corvus did not move. `masts_at()` puts the
corbita's masts at [0.36, 0.03] (artemon and mainmast). The land battle's shore ships (`ship_layer.gd`) draw the same models scaled to
the shore ship's length and beam; their crews stand on `SeaShip.shore_deck(key, ln, bm)` (the model's deck scaled, else the old 0.22 beam
rule), which `soldier_layer.gd` uses too: without it the crews stood at the old height under the new stepped decks.

**The rig plan by class** (`SeaShip.rig()` with `_plan`, `_mast_h`, `_gaff`): a lower mast, topmast and top, shrouds from the channels;
square sails in two or three tiers narrowing upward with alternating cloth shades; a gaff sail where the class has one (sloop mainsail,
brigantine main, the spanker of the frigate and the three-decker); the galleon's lateen mizzen and spritsail; jibs on stays to the
bowsprit (sloop 2, brigantine 1, fire ship 1, frigate 2, line 3); the fire ship's darker canvas; the corbita's two square sails. Furled
and shot-away states are kept (a torn rig has fewer parts; a furled one has no cloth: `tests/sea3d_test.gd` counts the cloth, since a few
furled bundles can outnumber a sloop's cloth quads). The pennant flies from the mainmast.

| Class | Square sails a mast (fore to aft) | Fore and aft | Head sails |
|---|---|---|---|
| sloop | none | gaff mainsail | 2 jibs |
| brigantine | 2 on the fore | gaff main | 1 jib |
| fire ship | 2 on the fore (dark canvas) | gaff main | 1 jib |
| frigate | 3, 3, 2 | spanker on the mizzen | 2 jibs |
| ship of the line | 3, 3, 2 | spanker on the mizzen | 3 jibs |
| galleon | 2, 2 | lateen mizzen | spritsail |
| corbita | 1, 1 (artemon raked forward) | none | none |

**The atlas.** One albedo atlas of painted swatches (`ships3d_albedo.png`), now 8 x 4 swatches of 64 px (was 4 x 4); the corners'
UVs address it, the mask class is in UV2.x (1.0 none, 0.7 the faction's colour, 0.4 the treasure galleon's gilt), the baked occlusion in
UV2.y. `SeaShip.model_flat()` reads the colour at the triangle's centre by UV, so the land battle's shore ships did not need to know the
grid; nothing in `game/` assumes 4 x 4.

**Triangles per row** (55636 in all, was 14,438):

| Row | Length x beam (m at VIS 2) | Main deck (fb, m) | Triangles |
|---|---|---|---|
| sloop | 40 x 12 | 3.67 | 2746 |
| brigantine | 52 x 14 | 4.98 | 3758 |
| frigate | 80 x 20 | 7.36 | 5660 |
| galleon | 88 x 26 | 9.17 | 9120 |
| ship_of_the_line | 108 x 30 | 13.35 | 8888 |
| fire_ship | 44 x 12 | 4.13 | 3806 |
| war_canoe | 26 x 6 | 1.68 | 1136 |
| piragua | 36 x 6 | 1.68 | 1334 |
| great_canoe | 48 x 6 | 1.68 | 1356 |
| fire_canoe | 26 x 6 | 1.68 | 1064 |
| lembos | 40 x 8 | 2.24 | 2664 |
| trireme | 74 x 12 | 3.36 | 3264 |
| quinquereme | 90 x 14 | 3.60 | 3522 |
| quinquereme_p | 90 x 14 | 3.60 | 3874 |
| corbita | 56 x 18 | 5.68 | 3444 |
| all 15 | | | 55636 |

**Cost** (`tests/sea_shot.gd --bench=8 --no-hud`, 1280 x 720, mean frame ms / GPU ms; before = `git archive HEAD` with the old
models; the line battle's hulls went from about 12.3k to 47.2k triangles, the duel's from 2.9k to 11.3k):

| Scene | Quality | Before ms | After ms | Before GPU | After GPU | Draws |
|---|---|---|---|---|---|---|
| duel (frigates, 2 ships) | High | 2.66 | 2.89 | 0.54 | 0.59 | 13 |
| duel | Low | 2.48 | 3.21 | 0.15 | 0.17 | 10 |
| line (8 ships) | High | 5.82 | 5.90 | 0.56 | 0.57 | 42 |
| line | Low | 5.44 | 5.16 | 0.22 | 0.30 | 33 |

The frame time is the CPU's (the rig and sea rebuilds), not the hulls': the line battle's rise on High is 0.08 ms (limit 1 ms); the
draw calls did not change (the models are one mesh a ship).

**Build.**

```
~/.local/bin/blender -b --factory-startup -P tools/battlekit/export_ships.py -- --out ~/.cache/sc_ships/frames
godot --headless --path . --script res://tools/battlekit/ships3d_res.gd -- --frames=$HOME/.cache/sc_ships/frames
godot --headless --path . --import
godot --path . --script res://tests/ship_models_shot.gd -- --out=ships.png [--keys=a,b] [--norig] [--cell=XxZ] [--yaw=] [--tilt=] [--size=] [--zoom=M]
```

`tests/ship_models_shot.gd` is the contact-sheet viewer (the rig on or off, a cell size per ship, a single close ship with `--zoom`).

**Tests.** `sea3d_test` ("the ship models load for every row": 15 models, 1000-9500 triangles each; the furled check counts cloth),
`sea_galley_view_test`, `sea_select_test`, `sea_screen_test` (3D only since stage D5), `v3d_test --quality=high`, `battle_screen_test`.

**Open.** The hand-painted resin finish pass (the kits' look: washes, edge highlights, a worn deck) is not done; no figures on deck;
the defects list of the pass (`~/.cache/sc_ships/defects.md`: canoes' ensign staff floating behind the stern, the galleys' furled sail
as a white bar, the lembos' oars 0.9 m off the hull, the Roman quinquereme's towers as cubes, the galleon's lateen over the quarterdeck,
the fire ship's ports and grapnels invisible at game scale); a crew on a shore ship's raised fore or quarter deck stands at the waist's
height; no device check.

## The fortified camp (as built, 2026-11-13)

The owner: "can you do a beauty pass on the forts now? If an army is fortified and is attacked, the fort that is deployed could use some
detail, maybe some tents and fire pits, torches at the entrances, maybe with some theme from the time period. Since we have Caribbean and
Roman, they should differ. It would be cool if in the Caribbean the forts were themed per army." View only: nothing under `sim/`,
`campaign/` or `game/net/`; no hash, golden or pin moved. The sim's camp is still a ditch and a rampart in sections with open gaps
(`Scenarios.camp`, siege_and_towns.md "Field works and the fortified camp"); this dresses it in the 3D view.

**The pieces** (`tools/battlekit/export_camp.py`, models by the main session, commit 87555e9): 54 meshes in
`assets/battlekit_ob/camp3d.res` (13,395 triangles, an 8 x 4 swatch atlas `camp3d_albedo.png`), one surface a piece, meta `models` (piece ->
[surface, triangles, bounds]), `themes` (theme -> `work`, `gate`, `tent[]`, `big`, `std`, `fire[]`, `light`, `gear[]`), `factions` (campaign
faction key -> theme), `len_work` 5 m. Piece frame: x to the front (a tent's door), y up, z to the right, metres, ground y 0. A breastwork
module runs along x with the enemy on +z; a gate post has its fire on +x. `game/camp3d.gdshader`: the swatch times the baked occlusion,
class 0.7 takes the `faction` colour (valances, standards, stripes), class 0.2 is fire (unlit, swaying and flickering; uniform `fire` 0 puts
it out, `glow` lifts it in dim weather).

| Theme | Factions | Look |
|---|---|---|
| rome | rome | turf bank and stakes, papilio tents, the praetorium, signum, stacked shields, a cooking tripod |
| hellene | macedon, epirus, greeks, syracuse | bank and wattle, ridge tents with a faction stripe, a pennon |
| punic | carthage | bank and wattle, striped pavilions, the crescent-and-disc standard, amphorae |
| tribal | gauls, iberians | bank and wattle, hide shelters, the boar standard, a spit |
| euro | new_spain, tierra_firme (merged into new_spain since 2026-11-30; its camp kind stays in the exporter), england, france, dutch | earth and gabions, wedge and bell tents, the officer's marquee, stacked muskets, kegs, a brazier, lantern posts, the colours |
| pirate | brethren | a barricade of casks, chests and a spar, sailcloth lean-tos, rum casks, a boat, the black flag |
| native | itza, miskito | a lashed log palisade, palm-thatch shelters, a weapon rack, a canoe, a feather staff |

**The node** `game/camp3d.gd` (added by `View3D._build_camp` when the sim has field works on a field map and the models load; `View3D.camp`,
updated every frame, `--no-camp3d` leaves it out, `--camp-theme=` forces a theme):

- **Theme and colour.** The faction with most men on the camp's side: the unit's campaign faction (`Battle.unit_faction`), else the soldier
  layer's palette row (a custom or tutorial battle's units say Rome or Carthage); no faction at all: `euro` for the West pack, `rome` for Rome.
  The `faction` colour is `CData.faction_color`, else the palette's. Two fortified armies of different factions: the larger.
- **Breastwork.** One module row per rampart section (`BattleSim.EQ_RAMPART`, any `q_state` but stowed): `round(len / 5 m)` modules scaled
  along x to fill the section exactly, their +z the section's outward `q_face`, the origin `WORK_OFF` (1 m) beyond the section's centre line
  so the outer edge of the 4 m footprint carries the palisade and the men behind it stand clear; each module's ground height is the board's
  (`BoardView.ground_m`) at its two ends, so it follows a slope. A section the sim burnt down (`q_state` not fixed, checked every frame) swaps
  its modules for `work_burnt`, and its gate posts drop away. The flat 2D works layer keeps the ditch, the stakes and the caltrops and gives up
  its bank and palisade in the 3D view (`WorksLayer.hide_ramparts`; shots: the module carries its own bank, the flat tan rectangle under it
  only muddied the edge).
- **Gates.** Openings are the gaps between consecutive sections of a face; a `gate_*` post at each side, x toward the opening (mirrored for the
  one side), tied to its section. At a river crossing the sim's own openings are used (the flank ones).
- **Free ground.** Everything inside the rampart that is clear: `RIM` 3 m from the line, `BOX_PAD` 2 m from every unit's start box (the sim's
  `u_minx`..`u_maxy` at the build, tick 0), out of each opening's lane (`LANE_HALF` 5 m either side of a line from the opening to the camp's
  middle), off water, ditch and obstacles (`nav_at`, `river_at`), and off every piece already laid. The big tent goes at the free spot farthest
  to the rear (away from the enemy's units, the middle preferred) with the standard beside it; tents in rows along each face (door toward the
  middle, a row 3 m and a tent's radius inside the line, a second row if it fits, one tent in ten left out), a fire in front of every third
  tent, gear beside every other, lanterns or torches at the lane edges. A small camp keeps what fits (the standard alone, a fire, two tents).
  Pieces are discs for the test (`r` the larger half-extent, scaled); there is no collision.
- **Deterministic.** The layout is made once at the build from the sim's seed (`sim.seed_value`), the rampart sections, the units' boxes and the
  map, with the node's own `RandomNumberGenerator`: never the sim's, never the clock, so both co-op peers and a replay lay the same camp.
  Positions use only + - * on floats and the rng. Not in the hash or a snapshot; a co-op joiner builds at tick 0 like the host (its view is
  built before the session restores a later state) and reads `view.sim` live afterwards.
- **Men on a piece.** In a timed deployment (or a charge) men can stand where a tent is: four times a second each tent, fire and gear piece
  counts the men on its footprint (the units' boxes' share of it, a coarse count); more than 3 and it drops flat (y scale 0.05), back up under
  1.5.
- **Scale.** `CAMP_SCALE` 1.4 for every piece, matched to the men's drawn size (the men are miniatures: a spearman is about as tall as a papilio
  tent at 1.4); the breastwork's height and depth carry it too, its length never (the sections fix that).
- **Weather and light.** Fires out in rain (`wx_spec.rain` 0.5 or more: drizzle keeps them), `glow` up as the lamp dims (overcast, fog,
  snow). On High two of the flash pool's lights (`Fx3D.reserve`: the muzzle flashes then use six) stand at gate fires, flickering on the
  view's clock; none on Low. A wisp of smoke (two puffs a fire pit or spit) is written into the flash layer's smoke buffer after its own
  puffs (`Camp3D.puffs`), over six seconds, none when the fires are out.
- **Drawing.** One `MultiMeshInstance3D` per piece kind in use (9-10 on High, 7 on Low), a mesh per piece cut out of the source once and cached,
  the camp's AABB as the culling box, shadows as the kit's (on with High's). Low draws only the works, the gates, the big tent, the standard
  and every other tent.

**Measured** (`tests/v3d_shot.gd --fort=rome --men=1.45 --bench=8`, 1280 x 720, a 2,030-man fortified battle, this machine; `--no-camp3d`
the before): the camp costs no frame time we can measure on this machine (a loaded one: other sessions ran), avg / p95 ms, draws, triangles: High before 3.97 / 5.25, 325, 157,928 -> after 3.65 / 4.68, 272, 416,838 (second run 3.67 -> 3.57); Low before 3.65 / 4.62, 311, 61,760 -> after 3.50 / 4.58, 246, 179,466 (second run 3.67 -> 3.30). Draw calls fall because the flat bank and palisade (canvas draws) go; the triangles rise by 259,000 on High (the breastwork's 130 modules of 350-930 triangles, twice with shadows) and 118,000 on Low. The build adds about 40 ms to the view's build.

**Tests.** `tests/camp3d_test.gd` (headless): each of the seven themes builds (works on every section, two posts at every opening, tents, the
big tent and the standard), nothing in a lane, a start box, outside the rampart, on water or over another piece; same seed the same layout and
another seed another; a burnt section swaps its modules; rain puts the fires out and overcast does not; Low draws fewer pieces and kinds; a
tent with men on it drops flat and comes back up; a ford's and a bridge's camp build; no camp without a fortified side.

**Gate dressing (as built, 2026-11-13).** The owner's review of the shots: the camp read sparse near its gates. View only (`game/camp3d.gd`; the
models, `sim/`, `campaign/` and `game/net/` untouched, no hash moved). The lane through an opening is now straight in from it for
`LANE_STRAIGHT` 12 m and then on to the camp's middle (`lane_dist`; it was the one diagonal line to the middle, which cut across one side of an
opening), `LANE_HALF` each side as before. `_gate_dress` (before the tents, so they keep the ground): a theme light each side just inside the
posts (the posts were already laid on both sides), the army's standard beside one of them, and on High a guard group on the other side of the
lane, never nearer than its width plus 2 m: the theme's arms stand facing the lane (4.5 to 9.5 m in), a fire beside it and one or two supplies.
`_ring_scatter` (High): every 15 to 20 m along each face a wood pile, supplies, kegs and so on, every third an arms stand, `RIM` + 2 m off the
line. `_lane_lights` (High): from the pair on, a light every 8 to 10 m on alternating sides along the lane, stopping where a tent is near. A
spot that is not free (a start box, water) is skipped, never forced. The same seeded RNG, drawn in a new order, so every camp's layout changed.
`--camp-nofill` lays the camp as before this pass (the test's budget reference). Pieces (tests/camp3d_test.gd seed 9, High, before -> after):
rome 168 -> 200, euro 167 -> 195, pirate 203 -> 217, native 216 -> 219 (a quarter more at most); Low (posts, a light pair and a standard an opening
only) 133 -> 143, 131 -> 141, 146 -> 158, 155 -> 164, no fires. Frame cost (`tests/v3d_shot.gd --fort=rome --men=1.45 --bench=8`, 1280 x 720, avg
ms, `--camp-nofill` -> now): High 4.35 -> 4.32, Low 4.11 -> 4.14, within the noise. Shots by `tests/camp_fill_shots.gd` (default camera and low at a gate).
Tests: `camp3d_test` gains per theme the lane clear straight through, the guard group's 2 m, a light pair, a standard and a guard fire at the
openings, and the budget. Open: the units' start boxes sit at the faces, so a gate beside a deployed line gets fewer pieces; the standard's
banner is large against the breastwork; no device check.

**The lived-in camp, gates and tone (as built, 2026-11-20).** The owner: "There are also no doors on the forts ... I want the fort to look more lived in for a small
time, not just be a perfect empty rectangle." View only (`game/camp3d.gd`, `game/camp_worn.gd` (new), `game/ditch3d.gd`, `tools/battlekit/export_camp.py`; nothing under
`sim/`, `campaign/` or `game/net/`), after the sim gave the camp real gates (siege_and_towns.md "The camp's gates and trace").

- **Gates.** Per theme a leaf piece modelled once (hinge at the origin, 5 m along +x, 2.4 m high before the 1.4 scale): `leaf_rome` planked with iron straps and a bronze
  boss, `leaf_hellene` / `leaf_punic` planked with a painted band in the army's colour (punic: bronze discs, gilt studs), `leaf_tribal` a wattle hurdle on a pole frame with
  a skull, `leaf_euro` a barred field gate with pointed stakes angled out along the top beam, `leaf_pirate` ship's timbers across spars with a chain, `leaf_native` lashed
  poles ringed red and white; `leaf_burnt` (charred boards, every theme), `gate_wreck` (stumps at the posts, planks, chars, ash), `gate_flames` (the camp's fire class,
  out in rain). A lintel over the opening (`top_*`, 10 m scaled to the opening, with its own thin posts where the gate post is low): a watch platform with a rail and the
  cohort's shields (rome), a board in the army's colours with angled stakes and two lanterns (euro), a painted beam with gilt ends (hellene, punic), a pole hung with
  skulls, torcs and a horse tail (tribal), a spar with the black flag (pirate), a pole with feather strings (native). Each gate in an opening is matched to the sim's by
  position (`g_x`, `g_y`); the hinge stands `HINGE_IN` 0.22 m inside the post, the leaf reaches to the middle (the two meet). States from `camp_gate_state`: shut across the
  opening; open for its own side: both leaves 86 degrees inward (`OPEN_ANG`), along the lane's edges (the tip 0.35 m in from the post line), eased over half a second
  (`DOOR_RATE`, a smoothstep; never snaps); broken: one leaf lies flat inward, one hangs askew (turned 0.55 rad and rolled 0.5 rad), the wreck between the posts; `g_burn`
  above 0: flames across it, the leaves as they were; once it has burnt (the view remembers it saw the fire) a break leaves a charred leaf lying and the wreck, no standing or
  hanging leaf. The lintel goes when a neighbouring section is burnt down, as the posts do. Parts are packed first in their MultiMesh (visible count), so a wreck nobody
  sees costs nothing. The placeholder panel is gone. Fixed on the way: the breastwork modules were scaled in length by `CAMP_SCALE` as well as to the section (a 40 % overrun that
  stood in the openings, 1 m each side); their length is now the section's share only.
- **Tent lines by theme** (`STYLES`; tents are discs of `BODY` 0.74 of the piece's radius, the guy lines reach further): rome a strict grid of facing rows with 5.4 m streets,
  a main cross street through the praetorium, cooking fires down each street and stacked arms at the street heads; euro wedge tents (a bell tent now and then) in double
  rows back to back with the streets outside, a fire at every fourth door, the marquee on the main cross street; hellene and punic rows a little looser (turned a few
  degrees, uneven pitch, a tent in twelve left out); tribal, pirate and native rings of 3-5 tents round a fire (doors to it, a woodpile by it) spread over the free ground.
  Every existing rule holds (`is_free`: rim, start boxes, lanes, water, ditch, obstacles, laid pieces) and the disc must also lie inside the sim's trace (`camp_in`; the notched
  corners were not respected before). The big tent is laid first, the standard in front of it; the baggage (carts, supplies, kegs, a gun, boats) is parked in a row each side
  of the back gate's lane (the opening farthest to the rear); the same seeded RNG. Tents (seed 9, before -> after): rome 27 -> 82, hellene 20 -> 70, punic 28 -> 79, tribal 58 -> 122, euro 28 -> 119, pirate 47 -> 83, native 54 -> 115.
- **The palisade's inside** (High): `step_plank` or `step_earth` along every standing section (a firing step; men standing on one flatten it as tents do; gone with a burnt
  section), a ladder leaned on the palisade, a sheaf of stakes and a water butt every 12-18 m along each face.
- **Worn ground** (`game/camp_worn.gd`): one soft-edged mesh 4 cm over the ground (`decal3d.gdshader`), 2 m cells (4 m on Low), stamped from the lanes (gate to the
  middle), a patch inside every gate, the tent streets, a pad round each fire (under the ring of tents in the clusters), a doorstep per tent and a thin path round the inside of the
  palisade; cut to the cells inside the trace and off water. Smoke: three puffs a lit fire, larger and thinner than before (`SMOKE_PUFFS`), none in rain or on Low.
- **Tone.** `soil` is the ground palette's base pulled toward a brown (`_soil_colour`); the ditch's floor, slope and lip are darker shades of it, the worn ground a lighter one,
  and the kit's `earth` and `turf` swatches are darker and cooler (0.44, 0.33, 0.22 -> 0.34, 0.28, 0.20) so the bank and ditch sit in the field and no longer outline it. The
  firing step is dark wood.
- **Cost** (`tests/campv_cost.gd`, seed 9, triangles of everything drawn, the ditch and worn ground included; before = the old layout with the three placeholder panels):
  the history row has the table (High without the breastwork 27,000-33,000 -> 49,000-56,000 triangles, 13 -> 20 draw calls; Low 7,600-11,000 -> 15,000-22,700, 7 + 3 gate panels -> 10; the breastwork's 38,000-103,000 keeps the whole camp over 60,000). `tests/camp3d_test.gd` adds the gate, state, worn-ground and tent-count checks and a triangle budget in place of the old "a quarter more".

**Open.** No device check (phone or Tab S7; the breastwork's triangles are the cost to watch there); the gates are dressed now (above); the mirrored gate post and the door side of the lean-to were judged from shots only; a tent's disc test is coarse (a lean-to's
corner can overlap a neighbour's); the scale 1.4 is by eye; smoke is two puffs a fire, not a weather-driven plume; the burnt section's

- **The ditch, drawn as dug earth (2026-11-20).** The flat works layer drew every ditch piece as a perfectly straight dark bar beside the new breastwork (the owner:
  "the leftover geometric bars on the ground should be removed"). While the camp stands, `game/camp3d.gd` owns `game/ditch3d.gd` and the layer gives its ditch up
  (`WorksLayer.hide_ditch`, set with `hide_ramparts`; the 2D view and a battle without a camp keep the bars). The ditch is one mesh laid 6 cm above the ground (it follows
  `BoardView.ground_m`), drawn with `game/decal3d.gdshader` (vertex colour and alpha, no depth write, the world lamp's half-Lambert on its own normals), from a distance field
  over the sim's `EQ_DITCH` pieces' centre lines (any number, any of the four facings, so a new trace needs nothing): a damp dark floor over the pieces' real 4 m width shading to
  turned earth, edges roughened by value noise (no outline), the ends rounded at the openings, a crumbled rim of lighter earth, a spoil lip 0.3 m high on the camp's side (-facing),
  and where two pieces at right angles reach within 7 m of each other's line each is carried to the crossing, so the front ditch joins the side ditch at a corner. A piece is drawn
  when the flat layer drew it (fixed or wrecked, `works_known` to the viewer's side); rebuilt only when one changes. Low: a 2 m grid instead of 1 m. Other flat leftovers under the
  camp: none found (the flat layer's bank and palisade were already hidden; the stakes and caltrop fields are real works pieces and stay flat). `tests/camp3d_test.gd` checks the
  pieces drawn against the sim's in number, centre, length, width and the mesh's extent.

**The breastwork cut to a fifth (as built, 2026-11-20).** The owner's phone draws a full camp at 108,000 to 160,000 triangles on High, and the breastwork was most of
it. View and art only (`tools/battlekit/export_camp.py`, `game/camp3d.gd`, `assets/battlekit_ob/camp3d.res`; nothing under `sim/`, `campaign/` or `game/net/`; the module's
5 m length, footprint, height and the way `camp3d.gd` scales it along its section are as they were). **Where the triangles were:** a camp has 111 modules at seed 9 (the
sections' lengths over 5 m), so every triangle of a module is spent 111 times: rome 918 (11 stakes of 40 triangles with caps at both ends and a second
cone, 8 crossed pila of the same, 10 turf boxes, a bank in two repeats), euro 928 (five gabions with hoops, 10 chevaux stakes), native 736 (15 five-sided
logs with caps and a cone), pirate 480, wattle 348, burnt 236. **What was cut:** posts are three-sided (four for the native logs and the wattle stakes), no bases (they stand in
the bank or the ground), the point a true cone (`post`, `M.spike`; `bar(..., caps=False)`); the bank is one quad a profile segment with no repeat cuts (`bank2`), its
turf courses as bands of the profile (rome: pale and turf) in place of boxes; gabions six-sided with a dome; fascines and rails four- or three-sided without caps;
casks five-sided (`cask_lo`); the pirate chest without bands; the native module's firing step drawn once (it was the same bar three times). Per module (High): rome 918 ->
209, wattle 348 -> 126, euro 928 -> 200, pirate 480 -> 194, native 736 -> 212, burnt 236 -> 78. **Low** draws a `_lo` twin per piece (`work_*_lo`, `work_burnt_lo`; `Camp3D.work_piece`
/ `burnt_piece`): the bank and one card of pointed stakes both ways (`teeth`: 2 + n triangles a side) for rome (34), wattle (26), native (38) and the burnt (24), the bank with
four-sided gabions and a fascine for euro (72), a handful of casks and boxes for pirate (62). **Measured** (`tests/campv_cost.gd`, seed 9, breastwork / whole camp, before -> after):

| Theme | High breastwork | High camp | Low breastwork | Low camp |
|---|---|---|---|---|
| rome | 101,898 -> 23,199 | 150,811 -> 72,112 | 101,898 -> 3,774 | 117,997 -> 19,873 |
| euro | 103,008 -> 22,200 | 159,421 -> 78,613 | 103,008 -> 7,992 | 122,833 -> 27,817 |
| pirate | 53,280 -> 21,534 | 108,043 -> 76,297 | 53,280 -> 6,882 | 69,705 -> 23,307 |
| native | 81,696 -> 23,532 | 135,956 -> 77,792 | 81,696 -> 4,218 | 104,423 -> 26,945 |
| tribal (wattle) | 38,628 -> 13,986 | 98,740 -> 74,098 | 38,628 -> 2,886 | 56,228 -> 20,486 |
| punic (wattle) | 38,628 -> 13,986 | 88,277 -> 63,635 | 38,628 -> 2,886 | 53,591 -> 17,849 |

`tests/camp3d_test.gd` gains the two bounds (25,000 High, 9,000 Low, every theme) and that Low draws the `_lo` piece. **Three kit defects fixed:** `gate_wreck`'s black hairlines were the
0.11 m char bars of `rubble` (a thin dark bar is a hairline from a high camera): char bars there are 0.3 m (`char_min`); `gate_flames`' ember domes were six-sided and the ember
swatch has dark patches, so they read as dark hexagons: now flat eight-sided fans in the flame swatch's orange (`ember_disc`, also under the burnt module's fire), 8 triangles each;
`fire_discs` for the ring layouts uses `ring - 1.0` on purpose, not a loose fit: the worn mark's core is `r + 1.6` (camp_worn.gd), so the pad is full to `ring + 0.6`
(0.6 m past the tents' centres, under their doors) and fades out near the tents' outer edges; `ring - 1.6` would stop it at the tent centres, so it stays.


## The river bridge (as built, 2026-11-20)

The owner: "the river crossing with bridge has no bridge." A river battle with a bridge (`map.river` kind 1) drew only water in the 3D view (the flat view's
`CityLayer.draw_bridge` was the only bridge). `game/bridge3d.gd`, owned by the 3D view (`view3d.bridge`, built by `_build_bridge` when `map_info["river"]` has kind 1; none
for a ford or a map without a river; `--no-bridge3d` / `?bridge3d=0` switch it off), reads the sim and writes nothing. The geometry is the sim's crossing: the box of its
`R_BRIDGE` cells (`sim.rv`; width x0 .. x1 = `MapGen.BRIDGE_W` 6 m, from one water edge to the other along y) plus a 2 m abutment on each bank, the deck at the ground's
height plus 6 cm at the banks and up to 24 cm over the middle (the men walk at the ground's height, so a deck much higher would bury their feet; a raised trestle would
need the soldier layer to lift a unit on the bridge as it lifts one on a wall, `_unit_ext`, not done). One procedural ArrayMesh (under 1,500 triangles: about 750 for a 26 m
bridge on High, 380 on Low), `game/works3d.gdshader` (painted vertex colours with a baked darkening, the camp shader's half-Lambert, no textures, cull off; web renderer safe):
plank quads (varied tones, thin gaps over a dark bed), fascia beams, rail posts every 3.4 m with a top and a middle rail, trestle bents every 5.5 m in the water
(three piles, a cap beam whose ends stand out past the rails, a cross brace; the posts over a bent are its piles run up) in the West pack, squared stone piers with cutwaters
(`CData.pack == "rome"`), wing walls (earth and logs, or stone) at each bank, and a worn track leading on and off (`game/decal3d.gdshader`). Low: piers every 11 m, planks
twice as wide, one rail, no braces, no shadows. The ford already reads (the terrain shader's paler shallows across its width), so it is unchanged. `tests/bridge3d_test.gd`.

ditch stays whole.

## Sea effects and weather shaders (as built, 2026-11-13)

Stage D3 of the 3D sea view (sea.md "The 3D sea view, stage D3: effects and weather") adds two spatial shaders and no texture or model:
`game/sea_smoke3d.gdshader` (the land's cotton puffs, `game/fx_smoke3d.gdshader`, with a tint from the instance colour so one MultiMesh draws white
gun smoke, black fire smoke and grey fog banks; the atlas is `GunSmoke.texture()`) and `game/sea_flame3d.gdshader` (an additive flame tongue
shaped in the fragment, leaning downwind and flickering with the game clock the effects node passes as `t`; yellow-white core, orange body,
red tip). Everything else reuses the land's shaders (`fx_flash3d`, `fx_stone3d` for the balls and boxes, `fx_disc3d` for foam and rings,
`weather_precip3d` for rain and snow). `sea_water3d.gdshader` gains three uniforms (`wx_dark`, `wx_caps`, `wx_flash`: the weather's darker
water, extra whitecaps in a gale, the lightning's lift), `sea_ship3d.gd` `flags()` an optional `haul` (the ensign's height on its staff).
## Ferry entries in the map atlas (as built, 2026-11-13)

`ship_ferry__h0..7` (ships at `--sizes 128,64`) and `p_ferry_stage__y0..7` (pieces at `--sizes 300,140`) were rendered and added to the committed atlases with
`python3 tools/structures/pack.py --frames DIR --append ship_ferry,p_ferry_stage` (new: packs only the given prefixes onto new shelves below the last one, existing
pixels, rects and anchors untouched: the old region of every atlas page is byte for byte the committed one, checked). "big" grew 1216 -> 1280 rows (+0.5 MB shade,
+0.4 MB mask in video memory), "small" fitted in its spare rows (327 of 384 used before; 374 now). `game/minis_atlas.gd` regenerated (+16 sprites each set). Draws: `game/campaign/ferry_layer.gd`, overworld_view.md "Ferry crossings".

## The animation pilot (as built, 2026-11-13)

**Stage 2 below (the same day) supersedes this stage where they differ: every set, the extra pages, the gallop, the encoding's fifth count.**

Goal (b) of the 2026-11-06 notes ("idle motion for the men, attack variation, and a real crouch pose for suppression") as a pilot on three
sprite sets, view and art only (nothing under `sim/`, `campaign/` or `game/net/`; no hash, pin or golden moved). The main session built the
figures and poses; this pass packed them and wired the 3D view. `--anim-pilot=0` (the web query `?anim-pilot=0`) draws the old frames.

- **The sets.** `legionaries` (the Roman principes and extraordinarii), `musketeers` (the West musketeer line) and `archers` (the archer
  line; `native_bowmen` keeps its old frames). Their bodies are reshaped, `tools/sprites/gen_figures_v2.py` writes `tools/sprites/figures_v2.json`
  and `build.py` `merge_figures_v2()` lays it over the spec (`--v1` builds the first figures; new primitives `loft` and `arm`). A re-render
  of every other unit gave the same pixels as the committed sheets bar a handful of noise pixels in 9 sets (4 to 106 px of the frames).
- **Four actions** (spec.json `actions`, each `"units": [the three sets]` and `"ob_only": 1`: not in the top-down sheet, whose tables and
  pixels are untouched): `rest` (8 frames, 4 fps, loop; a looping easy stance), `crouch` (4 frames, 6 fps: 0-1 going down on one knee, 2-3 the held
  kneel), `attack2` (4 frames, 9 fps: a second melee attack; the musket's loading; the bow's nocking), `fall` (6 frames, 8 fps, a forward fall, the
  last frame face down). Action indexes 6 to 9 after backstep. A set without them has the rows alias (`pack.py` `OB_ALIAS`: rest and crouch
  to idle, attack2 to attack, fall to death; the manifest entry says `"alias": "idle"`), so `sprite_atlas_ob.gd` and the table are complete
  (49 sets x 10 actions x 8 directions) and the view counts only a set's own frames.
- **Render and pack.** `build.py --oblique-only --mirror --units a,b --out-ob DIR` (`--mirror` renders S, SW, W, NW, N only: 5/8 of the time;
  `pack.py --mirror` flips the rest). The packer needs every unit rendered: 52 units in 5 parallel Blender processes took about 9 minutes
  (aux passes on). `python3 tools/sprites/pack.py --oblique --mirror --jobs 12 --frames DIR` (1 min) writes assets/sprites_ob and the two generated
  tables; the manifest gains `pose` per unit (`musket` / `archer` pick the set's kind below). **Sizes:** the two pages 4096 x 2894 and 4096 x 2890
  (stacked 4096 x 5784) became **4096 x 3086 and 4096 x 3130 (6216 stacked)**: room left 1,010 and 966 rows a page before the 4096 limit
  (the Tab S7's). PNG bytes: shade 3.05 + 4.21 MB -> 3.20 + 4.58, mask 1.31 + 1.67 -> 1.39 + 1.86, manifest 1.1 -> 1.6 MB. The three sets'
  new frames are 1.45 M px of the sheet; all 49 sets at that rate would not fit, a full rollout needs fewer frames or a third page.
- **The encoding.** `SpriteOb.ACTIONS` is 10 long; `tab` is 10 x 8 x max_frames x 2 texels wide (1,280 at 8 frames). The six old counts stay in
  `cells[set].w`, 4 bits each (the 2D oblique shader reads them unchanged); the pilot's four counts and the set's kind ride in a second uniform
  `ob_cell2[16]` (a vec4 holds 4 sets: `[set / 4][set % 4]`, exact in a float: rest + 16 crouch + 256 attack2 + 4096 fall + 65536 kind, kind 1 musket,
  2 bow, 0 other), read in the 3D vertex stage only: no texture, no vertex texture read, no constant table, one more uniform array of 16
  vectors, so the compatible (CPU-fed) path and the Tab S7 take the same code. Pilot off zeroes it. The 2D shaders and the top-down tables
  are not touched. A death's age travels in the state word and the crouch age in the unit flags (below), no new column.
- **The rules** (`game/soldiers3d.gdshaderinc`, the vertex stage, all from what the sim already exposes; Low and both soldier paths alike):
  - *Idle:* a formed man standing still plays `rest` at 4 fps, each man on his own phase (`fract(idx * 0.618)`, the existing offset).
  - *Suppression:* with `crouch` the man (standing, not shooting or moving) shows the held kneel (frames 2-3 alternating at 1.5 fps, no squash, still
    a shade darker); the unit's level rising from none plays frames 0-1 first (`SoldierLayer._crouch_age`: the flags carry 256 x the ticks since
    the rise, capped at 4; each man waits up to 0.2 s, on his phase); a unit suppressed at the first look is already down; the level falling
    stands them up at once. A man who is shooting or marching under suppression, and a set without `crouch`, keep the squash.
  - *Fighting and shooting:* with `attack2` the men alternate attack and attack2 each cycle, by a hash of the man's index (neighbours differ).
    The musket set (kind 1), shooting (not melee), runs a 3.6 s cycle per man from his phase: 40 % loading (attack2 frames 0-3), then the old
    aim (frames 0, 2, 3 slow); the bow set (kind 2) a 2.4 s cycle: 45 % nocking, then the draw and release (attack 0-3) spread over the rest.
    **Not tied to the sim's reload:** the sim's `s_shot` / reload ticks are per man and change every tick, and the unit-level `shot_t` the layer
    has is one tick for the whole unit; a per-man column to upload each tick was not worth the frame cost for a pilot. The muzzle flash stays the overlay's.
  - *Death:* `SoldierLayer._casualties` gives a man the view first saw dead (`_cas_dt`'s tick, kept as `_cas_at`; men already dead at the first look
    count as long dead) an age code in the heading field of his state word for `CAS_ANIM` 12 ticks (state + 16 x (sink code + 64 x (1 + tick - 1 mod 1000))), 3D
    view and pilot on only. The shader plays, by the man's index parity: half the `fall` (frame floor(age x 0.8), to the last), half the `death` frames
    through (floor(age x 0.6), 3 frames, so a set without `fall` plays its death too: sets without pilot frames change in this one way), then
    the last frame as before (fall's last frame for the fall half, from the 12th tick on: the same pose, no pop). The body's tint ramps in over the fall
    (0.4 x min(age / 0.6 s, 1)); the sink after 10 s and the alpha are unchanged. The fall is forward along the man's facing as rendered (the sheet's direction).
- **The switch.** `--anim-pilot=0` / `?anim-pilot=0` (`SpriteOb._pilot_flag`): `ob_cell2` zero, no age codes, no crouch age: the shader takes the old
  paths (rest -> idle, squash, one attack, last death frame at once). Default on.
- **Shots and tests.** `tests/anim_pilot_shot.gd` (windowed; `-- --out=DIR --size=1280x720 [--anim-pilot=0]`): six units (two rows of the three sets) standing,
  suppressed, fighting, dying, each a shot and ten frames at 0.1 s; shots under `~/.cache/sc_animwire/shots/<size>/<old|new>/`, the side by side
  `~/.cache/sc_animwire/sheet.png` (old left, new right) and `anim_<state>.gif` (old above, new below). `tests/anim_pilot_test.gd` (windowed): the tables
  (counts, aliases, pages within 4096, pilot off), then in a real 3D battle the shader compiled with `PICK_DEBUG` (the card painted with its
  action and frame) on the gpu and the compatible path in every state, and pilot off. `tests/battle_screen_test.gd`'s body checks read the state
  word through `_body()` (the age code taken out).
- **Frame cost** (1280 x 720, `tests/v3d_shot.gd --sc=battle_2000 --ticks=300 --z=3 --bench=6`, avg ms, two rounds interleaved, a copy of HEAD against this
  tree): High 4.53 / 4.53 before, 4.51 / 4.48 pilot on, 4.54 / 4.52 off; Low 4.47 / 4.42, 4.41 / 4.44, 4.44 / 4.44; GPU 1.23 ms High and 0.88 Low in every run (the gate was
  +0.2 ms). The view's own cost: the dead's age code runs only for men dead under 1.2 s (a state-word copy per tick while some are).
- **Open.** The musket's loading and the bow's nocking are on the view clock, not the sim's reload; the kneel reads weakly from the front on the archers (the poses
  are the main session's); a fallen man facing the camera lies over the rank in front of him; the 2D oblique shader and the top-down sheet know nothing of the
  pilot (3D only); not seen on the Tab S7; `oblique_sheets_test` keeps its 2 earlier kit-piece failures (`p_ferry_stage__y0`, `__y4`).

### The animation set, stage 2: every set, extra pages, the gallop (as built, 2026-11-13)

The owner saw the pilot and asked for the reshaped bodies on every set, the four actions on every foot set and a run for horses, camels and
elephants. View and art only; nothing under `sim/`, `campaign/` or `game/net/`; no hash, pin or golden moved.

- **Figures.** `gen_figures_v2.py` / `figures_v2.json` (the main session): shaped bodies for all 43 humanoid sets and riders, kit refitted by rule
  (three builds; the cloak a hip-length cape); `merge_figures_v2()` handles `rider` / `riders`. All 52 units were re-rendered (5 Blender processes,
  about 70 minutes on a machine sharing its GPU with other renders; `build.py --mirror`) and the five pole sets again after the main session's jab
  pose for `attack2` (pikemen, w_pikemen, spearmen, hoplites, triarii; `POLE_SETS`).
- **Actions.** `rest` 8, `crouch` 4, `attack2` 4, `fall` 6 for the 34 foot sets (body humanoid; spec.json `units` lists), `gallop` 6 frames at 11 fps for the 10
  mounted sets (shock_cavalry, elephant, camel, camel_archer, lancers, pistoleers, dragoons, mounted_arquebusiers, equites; draft_horse is a prop and not
  in the shaders' tables, so its gallop is rendered but not packed). All `"ob_only": 1`.
- **Pages.** `pack.py --oblique --mirror` writes two packs. **Base: `assets/sprites_ob`** holds today's six actions (idle, walk, attack, death, sidestep,
  backstep) for every set with the new bodies, two pages 4096 x 2898 and 4096 x 2890 (before 4096 x 2894 / 2890), the manifest and
  `sprite_atlas_ob.gd` / `sprite_frames_ob.gdshaderinc` in the pre-pilot shape (6 actions; no alias rows, no `pose`). **Extras: `assets/sprites_anim`**
  holds rest, crouch, attack2, fall, gallop of the sets that have them, 43 sets, two pages **4096 x 3161 and 4096 x 3187** (`split_pages` now cuts any number of
  pages at gaps no frame crosses), `manifest.json` version 1 (rects in the extras stacked from row 0, per unit `pose`, `atlas.pages`).
  Room left: base 1,198 and 1,206 rows, extras 935 and 909 rows before 4096 a side.
- **Who loads them.** `SpriteOb.want_anim(gpu_path, low)`: on at Graphics High on the GPU soldier path; off at Low and on the CPU path (the Tab S7 and this
  machine's saved `soldiers=cpu`); `--anim-pilot=1` (`?anim-pilot=1`) forces it on for testing on any path, `--anim-pilot=0` off (the flag's name kept).
  `View3D._build_men` asks; `SpriteOb.enable_anim()` loads the extras, shifts their rects below the base pages (`split2` = the base pages' height, `split3`
  = `split2` + page 2's height) and rebuilds `tab` (11 actions) and `ob_cell2`; off: `disable_anim()` frees them and the counts are zero, so every new
  action falls back as for a set without it: rest to idle, crouch to the squash, attack2 to attack, fall to death (the death frames still play through), gallop to
  walk. Four shader files: `soldiers3d.gdshader` / `soldiers3d_cpu.gdshader` (the base pages) and `soldiers3d_anim.gdshader` / `soldiers3d_cpu_anim.gdshader`
  (`#define ANIM_PAGES`: `ob_read_s` / `ob_read_m` in `sprite_pages_ob.gdshaderinc` read pages 2 and 3: four more samplers, 13 fragment samplers in all), and
  the ghost pass's `soldiers3d_ghost_anim.gdshader`. The CPU path never compiles the extra samplers unless forced. Graphics going Low in a battle, or the
  compatible fallback, `View3D._anim_drop()`: pages freed, shaders swapped, counts zero. On the web `assets/sprites_anim/*` is excluded from `index.pck`
  and exported as **`anim.pck`** (preset "Web anim pack"); `game/anim_pack.gd` fetches it in the background only when the battle wants the set
  (the men use the base frames until it lands, then `View3D._anim_fetched` upgrades them); a failure leaves the base frames.
- **Encoding.** `ob_cell2[16]` per set, 4 bits each: rest, crouch, attack2, fall, **gallop** (bits 16-19), kind (bits 20-23: 1 musket, 2 bow); exact in a float; read in the
  vertex stage; no texture read, no table. `tab` is 11 x 8 x max_frames x 2 wide (1,376 at 8 frames).
- **Gallop rule.** In the vertex stage a man whose action is the walk, in a set with gallop frames, plays `gallop` when his unit runs or charges (`F_RUN` 2048 in the unit flags, set by
  `SoldierLayer._run_flag` from `sim.u_run` / `sim.u_charge`, 3D view with the set on only) or he is routing (state 2); otherwise the walk. The rider's (an elephant's crew's)
  frames are part of the mount's set. Formed men walking sideways / backwards keep their walk rule.
- **Fallen men over the rank in front.** A forward fall carries the body half a metre out along his facing: for the `fall` action the card eases back half a metre along the
  facing as the fall plays (`feet -= fwd * 0.5 * min(age * 0.8 / 5, 1)`), so he lies about where he stood. The archers' kneel from the front is the pose's, left.
- **Top-down sheet.** The new bodies change it (same spec): re-rendered (`build.py --no-iso`, the new actions skipped) and repacked: still 1024 x 2808, shade 1.11 -> 1.10 MB,
  mask 0.51 -> 0.47 MB; only the flat map-camera stand-in draws it.
- **Memory** (from the import settings: `compress/mode=0` lossless, no mipmaps, so a page is RGBA8 in video memory, 4 bytes a pixel; the web export does not VRAM-compress them
  either, they ship lossless in the pack): base pages 180.9 MiB (shade 90.4 + mask 90.4; main was 180.8), extra pages 198.4 MiB (measured by `SpriteOb.anim_bytes`); a battle
  with the set off loads 180.9 MiB of men sheets, with it on 379.3 MiB (+ the top-down 21.9 MiB, the board and kit as before). PNG bytes: base shade 3.00 + 4.13 MB, mask 1.24 + 1.58
  (9.95 MB; main 10.24); extras shade 2.02 + 4.84, mask 1.00 + 2.22 (10.08 MB).
- **Web weight** (export to `~/.cache/sc_animwire2/web`, 8091): `index.pck` 37,176,332 (main) -> **36,945,048** bytes (gzip 34.96 -> 34.73 MB), the same download for a phone;
  `anim.pck` **7,528,676** bytes (gzip 7.03 MB) only for a High GPU battle. webcheck `-soldiers` gained two cases (High GPU: the pages come down and the men use them;
  Low: nothing is fetched).
- **Shots** (`~/.cache/sc_animwire2/`): `tests/anim_parade_shot.gd` (every sprite set, one block each, 12 a shot, `--cam=front|rear`; old = a copy of main in
  `~/.cache/sc_animwire/base`), `anim_pilot_shot.gd --types=a,b,c` (standing, suppressed, fighting, dying, ten frames each), `anim_charge_shot.gd` (cavalry, lancers, camels,
  elephants standing and charging); `tools/sprites/preview/anim_sheet.py` makes the pairs, the GIFs (old above, new below) and `sheet.png`.
- **Tests.** `tests/anim_pilot_test.gd` now runs on the real GPU path (a flat scenario gave the coarse grid, so stage 1's "gpu" pass was the CPU shader: the test scenario has
  `ROLLING` terrain with 1 m relief to get the fine field): tables and counts for every foot and mounted set from spec.json, `want_anim`, `enable_anim` / `disable_anim`, and the
  `PICK_DEBUG` picks per state (standing, kneel, run, fighting, shooting, fall, lying) on four configurations: GPU with the set on, the CPU path (set dropped, today's frames),
  the CPU path forced on (same picks as the GPU path), the GPU path with `--anim-pilot=0`. Run with `-- --soldiers=gpu --quality=high`.
- **Frame cost** (`v3d_shot --sc=... --ticks=300 --z=3 --bench=6 --soldiers=gpu`, avg ms, two interleaved rounds): battle_2000 High 4.57 / 4.60 main, 4.58 / 4.60 set on,
  4.62 / 4.61 off (GPU 1.27 / 1.31 / 1.29 ms); test_cav_spears (129 men, cavalry) 1.41 / 1.41, 1.42 / 1.43, 1.44 / 1.42; Low battle_2000 4.45 / 4.45 main, 4.47 / 4.45 default, 4.45 / 4.44
  forced on; Low test_cav_spears 1.34 / 1.34, 1.36 / -, 1.36 (the gate +0.2 ms met everywhere).
- **Open.** Textures: 379 MiB of men sheets with the set on is a lot for the GPU path's weakest devices (the set is off below High and on the CPU path by design, nothing measured on a
  device); the fragment shader has 13 samplers with the set on (fine on this desktop, a device with 16 is near the limit: webcheck in headless Chromium passed); draft_horse's
  gallop is unused; the archers' kneel reads weakly from the front; the musket's loading and the bow's nocking stay on the view clock; the parade at the camera's top zoom is the closest look made.

## Fighting on the sim's beat (2026-11-14, as built, view only)

The owner: men in a melee "loop the attack" three times as often as the sim strikes, and fall any way; asked for fighting men that swing when the
sim's blow lands, fall away from the man who hit them, and (his steer, later the same day) "formed lines fight shoulder to shoulder and keep
their front; one-on-one fighting only belongs to units whose line has broken". Built from `~/.cache/sc_duel/design.md`'s stages 1 and 2 (option
(a), view only: nothing under `sim/`, `campaign/` or `game/net/`; no hash, golden or pin moved, no `VERSION`). Applies where the animation set is on
(Graphics High on the GPU soldier path, or `--anim-pilot=1`); with it off the men draw as before. **`--duel=0` / `?duel=0`** (`SpriteOb.duel`)
turns it all off (today's looped attack, the sim's facings, today's death mix).

- **Where.** `game/duel_view.gd` (a RefCounted, `SoldierLayer._duel`): a look after each tick reads the sim's arrays (`state`, `target`, `cooldown`, `facing`,
  positions, the unit's `u_reach`, `u_fighting`, `u_face`, `u_ax`, `off_x`) and writes only its own packed arrays (per man: cooldown, blow due, last blow, blow
  count, target, drawn facing, striker, killed flag; no node, no per-frame allocation bar the two copies a look returns while some man fights). The layer
  swaps the fighters' state words and facings for its copies (`upload`) and applies the turned bodies after `_casualties`. Cost of a look: 36-44 us a
  look in battle_2000, 100 us in bench_2000 (headless, desktop).
- **The swing.** A man in melee (state 1) in reach of his man (`u_reach` + 0.16 m, less a big body's radius) has his next blow at the look's tick + his cooldown (the sim
  strikes the tick the cooldown runs out while in reach); a cooldown that went up (>= 5) since the last look is a blow, due the tick predicted at the last look
  (else this tick), struck at his man of the last look. His state word's heading field carries (+1): in reach (1 bit), the next blow's hand (1), its tick - 1
  (mod 64, 6 bits), the last blow's tick - 1 (mod 64): the shader (`soldiers3d.gdshaderinc`, the vertex stage; both soldier paths) plays **one** swing whose strike
  frame (`DUEL_STRIKE` = 2: attack and attack2 both have the thrust on frame 2 of 4, 0 wind-up, 3 recovery) lands on the blow (`now` = tick - 1 + alpha, the blow's
  state is drawn from the tick before it: strike at tick - 1), the frame from the age (9 fps), then the guard; alternating attack and attack2 blow to blow by
  `(index hash + blows seen) & 1` (no RNG); a gun set's blows are always attack2 (its attack frame 1 is the muzzle flash). Out of reach and moving: the walk; else the
  guard. A look at the same tick twice finds no new blow.
- **The guard** is the **rest** action (8 frames, the easy stance, its spear / musket held level), not attack frame 0: frame 0 is the pulled-back wind-up and reads as a
  man about to strike for a whole second; rest ends where the swing's frame 3 (the recovery) starts, so thrust -> recover -> rest is one motion (looked at in the frame
  strips, `~/.cache/sc_duel1/frames_W.png`). `DUEL_GUARD_REST = false` takes attack frame 0.
- **Deaths.** A man seen dead the look his striker's blow was found (the man who targeted him at the last look and whose cooldown went up) is "killed in melee by a found
  man": turned to face him (his body's facing kept for as long as the body lies, a list of at most 1,200 bodies applied to the facing copy each upload) and drawn with the
  old `death` frames (falls on his back, away from the blow); the flag rides in the age code (+1024). Other deaths keep today's mix (half `fall`, half `death` by index).
  The view looks once a frame after up to 4 ticks and does not scan each stepped tick: a blow is found from the cooldown jump at the look, so it is exact at any speed;
  what is missed is a kill whose striker changed target or died inside the gap. **Share found** (`tests/duel_probe.gd`, battle_2000 seed 42, 2,500 ticks, 364 deaths,
  198 melee deaths = a living man targeting the victim the tick he fell): **161 (81 %) looked at every tick, 168 (85 %) every 4 ticks** (2 flagged with no man targeting
  him at the end); bench_2000: 353 of 435 (81 %, every 4).
- **Facing pairs, and who they apply to.** A fighting man's drawn facing turns toward his man (the sim's facing already points there) or, with no man in reach, toward an
  enemy in reach who targets him; turned at most 40 units (14 degrees) a tick, not snapped; no man's position moves. **Only a broken line fights one on one**: a man is
  *formed* when his unit is ready (not routing), not skirmishing (`u_skirm`), has `u_disorder` under 25 and he is within 3 m of his place in the line (`u_ax` + `off_x`
  of his slot, the way `_update_yaw` reads it). A formed man keeps his unit's facing (`u_face`) and turns at most 25 degrees from it (the swing goes to the front, the rank
  stays a rank); a disordered or skirmishing unit, a routing one, and a man far off his place (pursuing, broken out) turn freely. In battle_2000 about 35 % of the
  fighting man-looks are formed (44 % in bench_2000). Deaths face the killer in both cases.
- **Tests.** `tests/anim_pilot_test.gd` part 4 (`--only=duel` runs it alone): a real one-on-one (two principes, the sim stepped, the debug card colours, the other man
  hidden for each shot): the strike frame at every blow (attack 2:2 / attack2 8:2), both actions appear, rest between blows, the dead man's melee flag and death card, his
  facing within 1 unit of his killer; `--duel=0`: the old loop, no guard, no flag; a formed unit's man drawn within 71 units of his unit's facing while the sim turns him
  510, a skirmishing unit's man drawn 510 off. `tests/duel_probe.gd` (headless): the shares above. Shots: `tests/duel_shot.gd` (two units fighting, the sim stepped, `--duel=0`,
  `--broken`), GIFs old above new in `~/.cache/sc_duel1/`.
- **Frame cost** (`v3d_shot --sc=battle_2000 --ticks=300 --z=3 --bench=6 --soldiers=gpu --quality=high`, 1280 x 720, avg ms, interleaved rounds): main 4.92 / 4.81 / 5.00,
  this tree 4.79 / 4.88 / 4.93, `--duel=0` 4.93 (GPU 1.36-1.42 ms in every run; the gate was +0.2 ms, met within the run-to-run noise of 0.1).
- **Shots** (`~/.cache/sc_duel1/out/`, `tests/duel_shot.gd`, 1280 x 720 and 844 x 390, old above new): `duel_infantry` (legionaries / hoplites), `duel_muskets` (musketeers out of
  ammunition, native warriors charging), `duel_dying`, `duel_formed_over_broken` and `duel_dying_formed_over_broken` (a formed line meeting a line over the same fight with both
  units disordered), `duel_still_pair`. What reads wrong: in a dense scrum the guard between blows is hard to pick out (rest and the recovery frame are alike); the
  hoplites' second rank stands apart from the melee (the sim's pairing, not the view), so a "line meeting a line" is one rank on one rank with the rest waiting; the broken
  melee is a heap of overlapping cards and the free turning is visible mainly at the edges; the musketeers' attack2 blow is a gun moving, not a bayonet thrust.
- **Open.** The gun sets have no real melee frames (their attack2 is the musket's loading, so a "blow" is a level gun moving); the kill and the fall start on the tick the
  view sees it (up to 4 ticks after the blow's own frame at a high speed); the view's formed test reads the unit's flags, not its rank geometry (a unit mid-wheel counts as
  formed); no block or recoil on the struck man (stage 3 of the design note, a sim change); nothing seen on a device.
### The horse remodel (2026-11-14)

The owner asked for a better horse. View and art only; nothing under `sim/`, `campaign/` or `game/net/`; no hash, pin or golden moved. `gen_figures_v2.py` now writes a lofted horse body
(`bodies.horse`: a barrel deep at the girth and tucked at the flank, round quarters, a sloped shoulder, a deep narrow crested neck, a wedge head, round tapering legs with knees and hocks, a tail that
leaves the dock) and a horse rig rest pose (`rigs.horse`, the hock set back; `build.py merge_figures_v2` applies `rigs`). Re-rendered with the oblique build (`--mirror`, all actions incl. the gallop)
and repacked: shock_cavalry, lancers, pistoleers, dragoons, mounted_arquebusiers, equites and draft_horse (the only units whose rig and body are `horse`; elephants and camels have their own rigs).
Pages are the same size (base 4096 x 2898 / 2890, extras 4096 x 3161 / 3187); every cell of the other 45 (base) and 37 (extras) sets is pixel-identical (compared by rect through the manifests). The top-down sheet is
re-rendered too: 1024 x 2808 -> 1024 x 2724 (the horse boxes are tighter); only the seven horse sets' cells differ. The draught horse's harness was fitted to the old box body: the two straps stood
about 0.06 m outside the barrel (half width 0.28-0.34 now), the belly band sat 0.03-0.05 m above the back and 0.06 m wider than it, the traces 0.02-0.06 m off at the shoulder, the collar was lost in
the narrower neck; `gen_figures_v2.py` writes a `draft_horse` `replace` (collar on the neck axis, straps on the barrel surface, belly band at z 1.57 and 0.64 wide, trace start at y 0.27).

### Pose fixes (2026-11-14)

The plain `attack2` (the shield punch of the sword, round-shield and club sets) keeps the shield upright as it goes out: the upper arm goes forward (-16, -36, -22, -8 degrees), the forearm turns back against it (6, 24, 10, 0) and the step in is longer (0.2 m), where before the arm rose to -56 and the shield lay nearly flat, reading as lifted overhead. The `crouch` kneels a little deeper (spine 27, head -20, drop 0.46 m); the pole sets' jab, the musket reload and the bow nock are unchanged, and the 34 foot sets were re-rendered and the two packs repacked (base pages unchanged).

## Melee sets (as built, 2026-11-15)

Art and view only: nothing under `sim/`, `campaign/` or `game/net/`, no hash, golden or pin moved (the sim's own `sidearm_out(i)` is read, not changed). The unit doctrine (CLAUDE.md "every unit says how it fights hand to hand", `battle_sim.md` "Unit melee doctrine") asks that a man show the weapon he fights with: the pike slung and the short sword out, the bayonet on the musket, the cutlass in the hand. Seven more sprite sets carry that, each a **variant** of a fitted unit with its kit changed, and the view swaps a man to his melee set while he fights hand to hand.

**The sets** (ids 50 to 56, appended to `spec.json` `atlas.sets`, no existing id moved; 56 of the 63 the 6-bit set field allows):

| id | set | of | kit change | pose |
|---|---|---|---|---|
| 50 | `w_pikemen_side` | `w_pikemen` | pike slung on the back, short sword drawn | as base |
| 51 | `pikemen_side` | `pikemen` | pike slung, short sword drawn | as base |
| 52 | `musketeers_bay` | `musketeers` | bayonet fixed; attack = thrust, attack2 = butt stroke; no muzzle flash | `bayonet` (new) |
| 53 | `marines_side` | `marines` | cutlass drawn, musket slung | none (melee) |
| 54 | `grenadiers_side` | `grenadiers` | hanger drawn, no grenade | none (melee) |
| 55 | `colonial_militia_club` | `colonial_militia` | the musket clubbed | `club` (new) |
| 56 | `pistoleers_side` | `pistoleers` | mounted, sword in hand, pistols away | rider pose none |

**The variants mechanism.** `tools/sprites/figures_v2.json` `variants` (generated by `gen_figures_v2.py`): per variant `of` (the unit copied after the fit), `name`, `drop` (part names removed), `add` (parts appended), optional `pose`, `render_box`, `rider_drop` / `rider_add` / `rider_pose` (a mounted unit's rider) and `skip_actions`. `build.py` `merge_figures_v2` builds the unit from the base's, appends it to every action's `units` list its base is in (except `skip_actions`), so it renders and animates like its base; `pack.py` `_register_variants` does the same bookkeeping for the packer (name, pose, action lists). The two new poses are in `build.py` (`bayonet_attack`, `bayonet_attack2`, `bayonet_carry`; the club uses the butt stroke as its attack). The melee sets have **no `rest` and no `crouch`** (`skip_actions`): a man on a melee set is fighting, not standing at ease, and with them the extra pages stay at two (with them they came to three, which the loader and the shader's two extra pages do not take). Where a set has no rest the shader's guard between blows is the attack's first frame.

**The packs.** `atlas.melee_sets` in `spec.json` lists the seven: the oblique pack (`pack.py --oblique --mirror`) packs them, the top-down pack (`assets/sprites`, `game/sprite_atlas.gd`) **skips them** (its 49 sets and its tables are unchanged; the top-down sheet is not regenerated). The one place the shaders meet a melee set on the top-down table is the flat stand-in (the map camera's tilt, the 2D fallback): `td_set` in `soldiers3d.gdshaderinc` / `soldiers.gdshaderinc` maps ids 50 to 56 back to the base set's frames. `SpriteOb._collect` reads the set names from `SideView.all_sets()` (the top-down sets, then the melee sets) and gives each melee set the shader kind 3 (below).

Sizes (oblique sheets, the pages are no wider or taller than 4096; stacked rows in brackets): base 4096x2898 + 4096x2890 (5788) -> 4096x3477 + 4096x3459 (6936); animation pages 4096x3157 + 4096x3207 (6364) -> 4096x3805 + 4096x3779 (7584). PNG bytes: `assets/sprites_ob` 9.89 -> 11.18 MB (+1.29 MB, +13 %), `assets/sprites_anim` 10.04 -> 11.20 MB (+1.16 MB, +11.5 %); the imported textures that ride in `index.pck` (base) and `anim.pck` (extras) are 8.0 and 7.7 MB now. Every cell of the 52 existing sets is pixel-identical (21,632 base and 12,832 extra cells compared, shade and mask; `tools/sprites` re-pack with the old frames plus the new ones, nothing re-rendered).

**The swap** (`game/side_view.gd`, one table `MELEE`: base set key, melee set key, kind; used by `SoldierLayer`). View only, per-man state in packed arrays, nothing in any hash:
- **pike sets** (`w_pikemen`, `pikemen`): a man in state 1 whose `sim.sidearm_out(i)` is true draws the side set, held 5 ticks (0.5 s) after it last was true. Formed ranks that do not meet the enemy at the front keep the levelled pike.
- **shot and the mounted pistols** (`musketeers`, `marines`, `grenadiers`, `colonial_militia`, `pistoleers`): a man in state 1 with his man within his unit's reach (as `duel_view.gd` reads it, plus 0.16 m of slack) or the man a fighting man of an enemy unit has in reach (the blow he receives) draws the melee set, held 20 ticks (2 s) after the last of it; a unit that is shooting (`u_ftarget` >= 0) keeps its normal set, immediately.
- A man who dies keeps the set he died in. Only units whose row has a melee set (`sprite_set` through the table) are looked at, and only their fighting men (`u_fighting`).
- The oblique view only (the sets are in `assets/sprites_ob`, never in the top-down sheet), on every soldier path that draws the base pack and every Graphics setting: the CPU-fed path (the whole 3D view, both shader flavours, and the 2D oblique CPU path) writes the man's look word (`set + 64 x palette`, the unit's palette row unchanged) into the buffer's look column for the men whose set changed; the 2D texture path carries `4096 x set` in the per-man block 10 (`soldiers.gdshaderinc` decodes it). Tier, `engine_set` and palette handling are untouched. Where the animation set is off the man uses the melee set's six base actions (the gun sets' slow attack loop then skips frame 1, the musket's flash frame, on the bayonet set: a small known roughness).
- Shader kind 3 (`SpriteOb._kind`, cells2): in the duel look (`soldiers3d.gdshaderinc`) a gun man's melee blows were always attack2 (attack frame 1 is the muzzle flash); on a melee set (no flash, a thrust then a butt stroke) the two blows alternate like any set's, and the between-shots loading / aiming branch is the musket and bow sets' only.
- `--side=0` (web `?side=0`, `SpriteOb.side`) turns it off: every man keeps his normal set.

**Cost.** `SideView.look` once an upload: 5 us in battle_2000 (no melee set unit in it), 50 us on average and 90 us at most in a 2750-man West fight with 150-man musketeer and pike units engaged (66 men on the sets at the most, 771 changes in 3000 ticks), plus a `set_pixel` per change. Windowed frame time (`v3d_shot --sc=battle_2000 --ticks=1500 --bench=6 --soldiers=gpu`, High, with `--side=0` / without): 5.76 / 6.15 and 7.32 / 5.74 ms with the machine loaded by other work, so under the noise; the measured part is the look.

**Tests.** `tests/side_set_test.gd` (headless): the table (every melee set in both packs at its id with its base's actions but rest and crouch, none in the top-down sheet, pages within 4096), a block attacked in the rear (men with the sidearm out draw `w_pikemen_side`, none stale past the hold) against the same block attacked in front (a handful at most), musketeers shooting on their normal set and in melee on `musketeers_bay`, the look reset, and the layer's look column (melee set, palette row unchanged). Shots: `tests/side_set_shot.gd`.

**Not done.** The cutlass men's pistol shot (the `cutlass` and `marines_side` sets have no pistol frames: a man with his cutlass out does not fire); a short-sword set for the spearmen (the doctrine table gives them a sidearm; `spearmen` keep the spear in melee); legionaries need none (the sword is their weapon). The `rest` and `crouch` actions of the melee sets (above). The `pistoleers` and `grenadiers` melee blows use their base attack, only the sword and the hanger differ. No device look.

## Shader texture budget (as built, 2026-11-15)

Phones give a WebGL 2 context 16 texture units (Adreno 650 in Firefox on Android: MAX_TEXTURE_IMAGE_UNITS 16) and Godot's scene shader adds its own samplers (radiance_map, ltc_lut1, ltc_lut2 in the lit variant) to a spatial shader's; a program over the limit fails to link ("Sampler location or component exceeds max allowed") and what it draws is missing: the ground on the owner's phone from 2026-11-12 (terrain3d at 16 declared samplers). The budget: at most 14 sampler uniforms, `#include`s counted, in a `spatial` shader and 15 in a `canvas_item` one; `tests/shader_budget_test.gd` (headless) prints every shader's count and fails over it. Today: the soldier spatial shaders 14, the 2D soldier shaders 15, terrain3d 12, terrain 9. The ground's five tiles are one `sampler2DArray` (`tile_array`, layers 0 grass or dry grass, 1 dirt, 2 rock, 3 sand, 4 plough; `terrain_layer.gd` `_tile_array`) for that reason; the sea's own land shader (`sea_land_body.gdshaderinc`) still binds its three tiles one by one. Headless Chromium has 32 units and cannot show the failure: count, do not wait for a device.

#### The ground pass (as built, 2026-11-16)

The 3D battle view's ground, redone as the buildings were: sharp and painted up close, never a satellite photo (view only: `game/ground2.gd` new, `game/terrain_body.gdshaderinc`, `game/terrain3d.gdshader`, `game/city_streets.gd`, `game/terrain_layer.gd`, `game/track_layer.gd`, `game/view3d.gd`, `game/battle_look.gd` (a test `force`), `tests/ground2_test.gd`, `tests/ground2_shot.gd` new; nothing under `sim/`, `campaign/`, `game/net/` or `server/`, no hash, golden or pin moved; the owner on the Spanish pilot: "I like the look of the buildings very much, I think we will need to add a pass to the terrain and vegetation after this, especially in towns. The ground itself now needs the same treatment"). Built on the pass's tiles (`assets/battlekit/ground2/*.png`, `tools/battlekit/paint_ground.py`).

- **The switch.** `Ground2.enabled()`: the 3D view (`BoardView.v3d`) on High (not `Quality.is_low()`); `--no-ground2` on the command line or `?ground2=0` in the web query turns it off (read as `--no-siege3d` is); `Ground2.force` is the tests'. On, `terrain_layer._splat` sets the shader's `ground2` and the new array; `view3d` sets `g2_streets` and the street uniforms. Off, and in the top and oblique views and on Low, every changed line of the shader is behind `ground2` / `g2_streets` (false by default) and the old code runs: the flat views drew the same pixels as before (the test: `tests/ground2_test.gd`; the pixel counts in the history row).
- **The tile array** is eight 512 px layers (0 grass or dry by the palette, 1 dirt, 2 rock, 3 sand, 4 plough, 5 cobble, 6 flag, 7 litter), one sampler as before. Repeat lengths are the shader's constants `G2_S8` (8 m: grass, dry, sand, plough, litter) and `G2_S6` (6 m: dirt, cobble, flag, rock); `grass_mean` is the new tile's. Grass and dirt: the large procedural tone noise stays over the tile, and the grass takes a second read of its layer at 3.7 x the scale turned 30 degrees (35 %) so the 8 m repeat does not show. `G2_DIRT_K` keeps the dirt's old brightness (the old tile's mean x 2 over the new one's).
- **Flock close up.** Within a pixel of 0.12 m the grass is the tile's own colour times 0.4 + 0.6 the palette's tint (the patches and grain ride on that); past 0.5 m a pixel it is the old brightness ratio on the palette colour (`far_c`), so the palette still colours the land at a distance; between, a smoothstep. Sand and rock read their tile at the new scale with the palette's tint, as before.
- **The specks were a leak, not a design.** The tracks layer's `SubViewport` cleared to the project's default clear colour (0.0902, 0.098, 0.0902), not black: every texel of `marks_tex` read as a faint track, and the board shader's wear and hoof thresholds (`thr` can fall under 0.1) let a brown 0.45 m clod through wherever the noise dipped. With the switch on `track_layer` uses a transparent target (clear 0) and the shader gates wear, ruts and hoof by the marks' own strength (`mk_gate`, 0.03 to 0.09); real marches still draw (the shots). The flat views keep the old target.
- **A West town's streets, lanes and yards.** With the switch on `city_streets.gd` builds not colours but soft zone fields in `street_tex` (RGBA8, 0.5 m cells): R streets, G yards and lanes (3 m round each footprint), B the plaza, A the foot against a house wall. Each is 0.5 at the zone's edge and ramps over `Ground2.RAMP_M` (2 m), computed from the distance to the segment or rectangle (no blur pass, no stair steps; more than 250 distinct levels in R). A street's free end (not at a gate, the plaza or another street) narrows to a point over about 3.5 m (`G2_TAPER_M`). The shader (`g2_ground`) cuts each field at 0.5 plus noise (`g2_wob`: two octaves, 1.2 m and 0.35 m, +-0.6 m), antialiased to a pixel, so an edge is a crisp slightly ragged line at any zoom. The street: the dirt tile in the town's street tone (a quarter of the palette's sand), a paler harder middle deeper than 1.8 m, a darker rougher 0.8 m margin with the grass breaking in (a verge), no rim line. The yard: the same tone darker, patches of grass in its outer band; the foot: dirt 15 % darker in a 0.5 m band at each wall. The vegmap's trodden class (G) keeps its meaning and is cut by the same wobble (no 4 m cells at close range); its road and plaza channel (A) is silenced under the new texture. The weather (season grade, snow, rain) is applied to the street colours, which the old texture skipped.
- **The plaza** is drawn from the layout's agora rectangle (always axis-aligned; `plaza_m` = centre and half size in metres, zero = none): the cobble tile bordered by a 1.2 m course of flag and crossed by 0.9 m flag bands every 9 m from the plaza's centre (one band through the well), a 0.15 m dark joint on the straight kerb (the one edge that is not ragged), `pave_col` at 50 % over the stones' own tones. A Rome-pack town with paved streets (`st_paved`): the plaza all flag, the streets and lanes cobble (the yards' lanes darker with square corners), straight edges and a kerb line. The native and Celtic plazas stay earth (street tone, no plaza).
- **The woods' floor.** `crown_discs` (default 1.0 = today). At 0.0 the lit crown discs and their drop shadows are not drawn; the floor is the litter tile by the drawn wood density with a noise-cut edge fading over about 3 m outside, the felt kept at 40 %. The plant models' agent sets it on `view3d.terrain_mat`; `tests/ground2_shot.gd --crown=0` shows it.
- **Cost.** Texture reads added per pixel: open ground 1 (the grass's second read); a street or yard pixel 2 (the dirt tile and nothing more, the street texture was read already); plaza 2 (cobble, flag) inside it; woods with `crown_discs` 0 one (litter). The ground shader stays at 12 of 14 samplers. Numbers (tile array, load, frame times) in the history row.
- **Not done:** the fort's parade ground, the paler path from gate to barracks and the damp band at the foot of walls (item 7 of the brief: left, the fort ring needs a polygon fill in the street texture); tracks on streets still vanish under the street paint (as before); ruts, drains and puddles; no phone has seen it.
- **The second ground pass (2026-11-16): fields, a fort's ground, mud, the plaza's tone, the shore.** All behind `Ground2.enabled()` (the top and oblique views and Graphics Low unchanged); no new sampler (12 of 14).
  - **Crop fields** (`game/field_sdf.gd` new, `terrain_layer._build_veg`, `terrain_body.gdshaderinc g2_field`). With the switch on the vegmap's B is no longer a 0 / 255 mask but each field as a signed distance (`R_M` 8 m across, 0.5 at the edge, read with the 4 m cells' linear filter, so a straight side is exact and the cut is crisp), and its A holds a code: kind (bare plough, green rows, ripe pale crop, fallow) and the rows' turn (-0.15 .. +0.15 rad and a quarter turn). Two sources: the surround's fields (`CityDraw.plan_surround`: rotated rectangles, the exact distance, their own kind and `rot`, the rows along the long side after the same swap `plants3d.gd _maize` does, so the plough tile's furrows run the way the maize rows do; the rows' phase is not matched, the green-rows kind is soft) and the sim's own V_FIELD cells (the West town's gardens, a village's patches: each connected group a field, kind from a hash of its first cell, rows along its long side; cells within 5 m of a house are left out, the yards cover that ground). The shader cuts the distance at 0.4 m of the wobble, a 1 m raised bank about the edge (grass and dirt, darker on the side away from the lamp by the distance's gradient, taken from screen derivatives before any branch), the field inside it: plough tile along the rows (bare), soil with green leaf rows 1.3 m apart (young), straw stripes 1.5 m apart (ripe), grass and dirt patches (fallow), a worn dark headland; rows fade out by pixel size. The ground canvas leaves the old field decals (blocky 5 px a metre, the blob hedge, the post and rail fence) out with the switch on (`draw_surround(..., no_fields)`); the orchards' rectangles stay. The vegmap's old A (street / plaza) is dropped under the ground pass: a town's streets come from its street texture.
  - **A fort's ground** (`city_streets.gd _g2_fort`): for a settlement whose `cit` has a trace (`cit.fort`, `cit.poly`: the West forts and Cartagena's round-towered fort) the street texture reaches 40 m past the ring and gets, from the sim's 2 m cells (a distance to wall, tower, stair, gate, building, rock and water cells read bilinear): B the parade ground (inside the ring, stopping 1.5 m short of any of them, a soft field; the shader draws it as packed earth browner than the street with the grass breaking in at its margin; B was the plaza's, which the shader never read, and a West town's plaza is no longer written there), A the darker foot (0.9 m) on open ground against the walls, inside and outside. Neither is clipped by the 2 m cells (the walls cover what the paint shares with them). The main gate's trodden path is a street segment 30 m out along the gate's direction, 3 m wide, tapering over 14 m (the segment list takes a taper as a sixth value).
  - **Mud**: `g2_wx(col, earth)`: earth streets, yards and the parade ground in rain darken by a power, warm and keep their colour, and the season's desaturation is held back as they get wet; paving still darkens and cools. The roughness is the board's wet gloss as before.
  - **The plaza's cobble repeat**: `g2_tone`, a second read of the tile at 3.7 x the scale turned 30 degrees from mip 5 (tone only, no detail) times the first: the 6 m repeat is gone from the plaza's cobble and flag and from a paved town's streets.
  - **The shore**: the wet-sand band's edge is cut at a wobbled threshold (crisp and ragged, not the 4 m cells' blur) and a darker wet strip runs along the waterline (metres from the waterline from the water mask and its derivative).
  - **Not done / weak:** the field rows' phase is not matched to the maize (only the direction); the fence the old fields sometimes had is gone (the bank replaces hedge and fence); a field's corners round a little (the distance is read from 4 m cells); the gate path is pale and thin where the grass is dark; no phone has seen it; the parade ground is a flat tone (no tracks, no drill marks).

#### Wall towers and gate fronts (as built, 2026-11-16, view only)

The Rome pack's stone rings and palisades draw the `tw_*` and `gt_*` models of `town3d.res` (`game/walls3d.gd` new, `game/battlekit.gd` `wall_marks()` / `_wm_note`, `game/view3d.gd` `_build_walls`, `game/town3d.gd` `walls_on()`; nothing under `sim/`, `campaign/`, `game/net/`, `tools/` or `assets/`; `tests/walls3d_test.gd`).

- **Towers.** `tw_sq_ro` (Latin, and any square tower of a town that is not Punic), `tw_sq_pu` (Punic), `tw_rd_gr` (Greek, and any round tower of a town that is not Celtic), `tw_rd_ce` (Celtic: the oppidum's gate towers); the sea-gate pair of a stone harbour is round too. One MultiMesh a key; origin at the deck's middle at ground + the walk's height (the model's floor at y -0.01 is the sim's `elev_at` walk, 0.0000 m off on walls 1 / 3 and r 5 to 9), scale r / 7 in x and z, 1.0 in y, a square tower at the tower's angle. The kit no longer builds `_ob_sqtower` rows or the `tower_round` mesh for a modelled tower (`wm_inst`: the instance numbers; `_fill_meshes` skips them); `tower_timber` stays. A tower the sim brought down (`_tower_down`) is left out and its rubble draws; a breach beside it changes nothing.
- **Gate fronts.** `gt_ro`, `gt_gr`, `gt_pu`, `gt_ce` by culture, `gt_pal` on every palisade (any pack). Origin on the wall's outer face at the opening's middle on the ground, the field at -z, scale hw / 4 in x, walk / 7 in y. They stand in front of the kit's gate, whose jambs, lintel, deck and door leaves stay drawn behind and above (the kit's lintel shows above the front as an upper course). Closed or open: the front; broken: none (the kit's stumps and stones). The citadel's gates are gates and take a front; a sea gate has no wall piece and none.
- **Colour.** The models' baked stone is darker and browner than the wall strip's texture, so the walls' own material multiplies the town's `stone_tint` by one constant per culture (`Walls3D.TINT_K`, measured on faces turned the same way: Latin 1.39 / 1.41 / 1.52, Greek 1.31 / 1.32 / 1.5, Punic 1.33 / 1.35 / 1.5, Celtic 1.64 / 1.72 / 1.8); the kit's own material is not touched.
- **Switch and scope.** The town models' gate (not Graphics Low; the top and oblique views build nothing new); `--no-walls3d` / `?walls3d=0` restore the old rows, round meshes and bare gates (rebuild the battle). A West-pack town keeps the old rows: its walls-3 ring (`lay.west` unset, the Castrum plan on a Spanish town) is Roman in style, and a West trace fort is `Fort3D`'s.


## 3D figures: the pilot (as built, 2026-11-19)

The owner: "I also may want to commit to just all 3d models now that your modeling is so much better ... full 3d may look better", then,
to a one-unit pilot, "Yeah let's try it out". One unit type's men drawn as real low-poly figures in place of their cards, to judge the look
and the cost. View and art only; nothing under `sim/`, `campaign/` or `game/net/`; no hash, golden or pin moved. On with `--soldiers=model` /
`?soldiers=model` (3D view only; default: the cards; `model` stands for the texture path, `SoldierLayer.forced_path()` says "gpu", so the saved
`cpu` preference does not hide it). Off the flat top and oblique views are untouched.

- **Pipeline.** `tools/sprites/export_fig3d.py` (`blender -b --factory-startup -P ... -- --units musketeers --out DIR`) imports `build.py` as a
  module (its last line is now `if __name__ == "__main__": main()`, nothing it renders changed) and reuses its part builders, rig, armature and
  keyframed actions, with `build_part_mesh` swapped for a low-poly wrapper (UV spheres 6 x 3, or 4 x 3 under 12 cm; cylinders, lofts 6 sides, arms 5, no
  bevels, no belly, lofts at 3 sections; far: 4 sides, spheres 4 x 2, lofts 3 sections). Per frame of every action the sprites have (idle, walk,
  attack, death, rest, crouch, attack2, fall) it samples each bone's rest-to-posed matrix (`ev.matrix_world @ pb.matrix @ bone.matrix_local^-1`,
  checked against the bone-parented objects' own evaluated matrices: 1e-6 m). Parts that appear and disappear (`show` / `hide` lists, the
  bayonet that only the melee set has) get a slot of their own whose matrix is zero while hidden, so a part simply collapses: no per-vertex animation, no
  skinning. `musketeers_bay` (the melee set 52, bayonet fixed, its own `bayonet_*` poses) is exported as variant 1 of the same mesh and slots. Dropped:
  the muzzle flash (the overlay's), cords (none on this unit), the cloth check (`pattern`), and what a 400 triangle man cannot carry (neck, belt, the
  six charges of the bandolier, the skin arms under the coat sleeves, the shoulder pads, cuffs, collar, hat braid and band, lapel, pouch, sash tail and knot;
  the `RULES` table of the exporter says which and why). `tools/sprites/figures3d_res.gd` packs `assets/figures3d/west.res` (28 KB).
- **Format.** One ArrayMesh, a surface per unit and LOD (`musketeers/near`, `/far`), not indexed (flat normals): COLOR (the part's fixed colour,
  raw like the sprites' materials, white for the team classes), CUSTOM0 (slot, class 0 fixed / 1 primary / 2 secondary / 3 accent, metal), and the rest-space
  position in CUSTOM1 and the normal in UV / UV2.x **because the men's shaders use `world_vertex_coords`, which hands VERTEX and NORMAL in already multiplied by
  the instance's buffer row, and that row holds the man's data (the soldier layer's CPU-fed buffer, 12 floats a man)**. Winding is reversed in the packer (Blender
  CCW, Godot front faces CW). Metadata `units`: the surfaces, triangles, slot count, the action table (2 variants x 12 actions x first row, count, fps, loop) and the bone
  texture: **RGBAH, x = slot * 3 + row, y = the frame's row, 48 x 60 texels (23 KB raw)**, each texel a row (m0 m1 m2 t) of the slot's 3 x 4. Half floats put a vertex
  within about 1 mm. It is read with `texelFetch` in the vertex stage (nearest, no filter needed; RGBA16F is texturable in WebGL2).
- **Numbers.** Musketeers: **418 triangles near** (394 the man with musket, hat and kit, 24 the bayonet and its plug that only the melee set shows), 1,254
  vertices (not indexed), **100 triangles far** (300 vertices; torso, coat skirt, shins, head, hat brim, barrel), 16 slots, 60 frame rows. Height 1.97 m with the plume.
- **Code.** `game/figures3d.gd` (a Node3D of the view): a MultiMesh per unit and LOD (the near and the far, one visible), one draw call each; the buffer is the layer's
  rows for the unit's runs (`buf.slice`, copied once a tick from `SoldierLayer._upload_cpu`: `fill_us` 50-140 us for 500-2000 men). `game/figures3d.gdshader`: the card
  shader's own vertex logic (copied, as `atlas_frame` is, the same numbers, animation set on: this model has every action: ground height from the lift field, the real
  yaw (the sim's facing, smooth, not snapped to 8), the action and frame by the same rules (rest, kneel, attack / attack2 alternation, loading, the sim's-beat duel, the fall
  with its half-metre shift), the faction's palette from `pal_tex` by class, the card's tints (routing, dying, under fire, selected, the kneel's shade; the dead's sink), the
  melee set 52 as variant 1) and a blend of the two frames an action cycles between (the position, 6 fetches: this is smoother than the sprites' 4-12 frames); the
  light is `town3d.gdshader`'s (same ambient, key, saturation, contrast, the weather globals, the lamp's shadow, the flash's omni lights) with a half-Lambert, the dark
  underside from the hemisphere term, a 16 % lift on metal facing the key, no specular, no outline. The cards of the model sets are hidden in the men's pass and the ghost's
  by a uniform `fig_hide` (default -1: the card shader draws exactly what it did). Shadows from the figures: `--figures-shadow=1`, off by default (the cards' shadow was the card's).
- **Where it applies.** The unit rows whose `sprite_set` is 16 (`musketeers` and `musketeers2`, the veterans) and their melee set 52 (the bayonet), 3D view only, only where the
  vertex stage reads a texture (`Figures3D.vtf_ok`: not `--soldiers=cpu`, not the view's compatible fallback). The probe (`View3D._probe`) puts the figures on its layer and, if
  it sees no man where the cards are hidden, drops the figures and shows the cards again ("FIGURES3D dropped"). Every other unit keeps its card in the same battle.
- **LOD.** `set_zoom(cam_size, viewport height)` from `sync_camera`: a man is 1.5 x height / cam_size px tall on screen (15 x the camera zoom: 30 px at zoom 2); the far figure under
  **26 px** (zoom 1.73), hysteresis 8 %.
- **Look, as seen** (`tests/figures3d_shot.gd`, shots and sequences under `~/.cache/sc_fig3d/shots/`: pairs `pair_*.png`, `b/contact_states.png`, `b/seq_sprite_over_model.gif`).
  Carried: palette by class, faction colours, the poses of every action and the pick of its frame, the real facing at any camera yaw (no 45 degree snapping), a man's size
  (measured: a lone musketeer 74 px as a card, 73 px as a model at zoom 4, within 5 %), the dying and the lying, selection and routing tints. Lost: the painted black-lining and
  edge highlights (they are texture), the cloth check, the varnish lobe, the ghost silhouette behind walls for these men, the flash frame (the overlay has it), the wide hat's
  painted shading; the figures read lighter and flatter than the cards (cream coats show almost white: the sprites' paint darkened the lit side).
- **Cost** (`tests/figures3d_bench.gd`, this desktop, RTX 3070, 1280 x 720, High, musketeer lines marching and firing, 600 frames after 3 s; sprites / models):
  | men | zoom 2 (30 px) avg ms | p95 | GPU ms | draws | prims | zoom 0.7 (far figure) avg ms | GPU ms | prims |
  |---|---|---|---|---|---|---|---|---|
  | 415 | 2.19 / 2.18 | 2.70 / 2.37 | 0.50 / 0.62 | 149 / 150 | 82k / 283k | 2.16 / 2.23 | 0.50 / 0.54 | 82k / 130k |
  | 855 | 3.81 / 3.87 | 4.61 / 4.68 | 0.80 / 1.07 | 285 / 286 | 92k / 493k | 3.83 / 3.83 | 0.82 / 0.91 | 92k / 188k |
  | 1731 | 5.57 / 5.67 | 8.00 / 8.13 | 1.12 / 1.70 | 448 / 449 | 110k / 937k | (not run: the 2000-men far case) | | |
  The frame is CPU / driver bound on this desktop (5.6 ms against 1.1 to 1.7 ms of GPU), so the models cost nothing in frame time at any count tried; GPU time grows about 0.8 to 1 ns a
  triangle-instance (+0.58 ms for 724k triangles near, +0.09 ms for 85k far). **No triangle count makes the GPU time equal the sprites'** (the quad's pixel work is not what the figures add; they add
  vertex and small-triangle cost): by frame time on this machine even the 418 triangle man passes; by GPU time, 2,000 men at 100 triangles add about 0.2 ms, at 400 about 0.8 ms. A phone's GPU is 10 to 30 times slower than a 3070:
  the figure to watch there, not measured (no device).
    The phone-sized window (844 x 390, High forced; sprites / models; zoom 2 = 30 px a man, zoom 0.7 = the far figure): 855 men at zoom 2: 3.66 / 3.63 ms avg, p95 4.74 / 4.70, GPU 0.62 / 0.94 ms, prims 92k / 493k;
  1,740 men at zoom 2: 5.41 / 5.30, p95 7.94 / 7.71, GPU 1.25 / 1.52, prims 110k / 937k; 1,740 men at zoom 0.7: 5.47 / 5.41, p95 7.86 / 7.78, GPU 1.39 / 1.22, prims 110k / 308k (the 500-men phone case, and what the game picks
  for that window at Auto, not run: High was forced).
  Instance buffer fill: 50-140 us a tick (the slices); the layer's own upload 0.3-1.1 ms as before. Memory: mesh 1,254 + 300 vertices x 52 bytes = 81 KB, bone texture 23 KB, shader one more material.
  Download: `west.res` **28 KB**, against this unit's share of the sprite sheets (area of its frames in the manifests x the PNG bytes): **257 KB** of `assets/sprites_ob` (2.3 %, with the bayonet set) and **345 KB** of
  `assets/sprites_anim` (3.1 %), 0.6 MB in all, and 22 MB of VRAM for its sheet pixels (RGBA8, 4 B a px: 12.0 MB base, 9.8 MB extra pages) against 0.1 MB for the figure.
- **WebGL2.** The vertex stage reads two textures (the lift field, as before, and the bone texture: RGBAH, `texelFetch`, nearest); CUSTOM0 and CUSTOM1 float attributes. On this desktop the
  gl_compatibility renderer (the project's, OpenGL 3.3) runs all of it (tests, shots, bench). The web: `server/cmd/webcheck -soldiers` has a new case (`?soldiers=model&quality=high`: "FIGURES3D on", the probe sees the men, no "dropped").
  The web: exported to `~/.cache/sc_fig3d/web` (Web preset, a folder of my own, served on 8097) and loaded in headless Chromium by `webcheck -figures` (new: `?soldiers=model&quality=high` on `west_town`): **PASS** (420 men as models, the probe saw 804 pixels on the
  `v3d-gpu` path, the figures were not dropped; screenshot `~/.cache/sc_fig3d/webshots/web_figures.png`). That is headless Chromium's WebGL2 (software or ANGLE), not a phone's GPU: the Tab S7 class (no vertex texture reads) keeps the cards by design, and a real device is unverified.
- **Tests.** `tests/figures3d_test.gd` (windowed, `-- --soldiers=gpu --quality=high`): the pack (triangles, RGBAH, the action table), 12 instances for 12 musketeers, their cards hidden (no pixel of
  theirs with the figures hidden), every other unit still draws cards, the actions and frames of the figures equal the cards' in standing / kneeling / walking / fighting / shooting / falling / lying (both shaders compiled
  with `PICK_DEBUG`), the height within 5 %, the far figure at a far zoom (100 triangles a man), the switch off draws none.
- **What the figure needs from a modeller.** At 300 to 400 triangles: the hat (a 0.9 m wide brim with a plume: a flat black triangle from above, no crown or turn-up; wants its three-cornered shape,
  8 triangles more), the face (a 24-triangle ball: a nose or a brow ridge would help at 120 px), the hands (16-triangle spheres: the musket is held by them but the fingers are not), the musket (a box
  barrel and stock: no lock, no match, no rear sling), the coat (3-section lofts: no turned-back skirts, no lapel, buttons or cuffs: the sleeves are plain tubes), the boots (a box foot), the sash (a 20-triangle
  band). Proportions are the sprites' (a 1.97 m man with the hat). The vertex colour is flat per part: a painter would want a second colour on the coat edges and a darker waist.
- **Converting the other units.** Every foot unit that is rigid-on-one-bone converts with the same exporter: the humanoid rig is shared (43 foot sets and riders: the same bones, `humanoid_pose`
  and its variants per `pose`), so each is a parts list, a `RULES` entry and a pack row (about 400 triangles each, 20-30 KB of pack a unit, one 23 KB texture each). Needs: `Figures3D.KIND`
  per unit (musket 1, bow 2, melee 3), the melee twin per `SideView.MELEE`, and the cords (bows, slings) either as extra bones with a computed matrix (the `DYN` cords; they are dropped now) or left out. Not rigid on
  one bone: the horses (the rider is a second rig in the same armature: the gallop, the mount's legs are bones, fine; but the rider's parts are on `r.` bones: one table covers both), the elephant and camel
  (rider crews, the howdah), engines and carts (wheels, the throwing arm on `engine_pose`: still rigid bones, so doable; the cannon's carriage recoil is a bone move), flags (cloth: none today, the overlay draws them),
  and the cloth check. The slot count is the limit (the texture's width, 3 x slots): a horse with rider is about 40 slots. Every unit's set id rides in the buffer, so the MultiMesh per unit type is the whole mechanism.
- **Not done.** The 2,000-men far case at 1280 x 720, a phone-class device, the Low-graphics setting (the figures also draw at Low, unmeasured), shadows measured, the 20 px lower
  bound of the near tier tuned against the look.

## 3D figures: the kit (as built, 2026-11-19)

The owner, after the pilot: "I like the model direction. I want to go completely for it. Approved on reworking the musketeers". The pilot's figure was the
sprite's parts cut down (a flat triangle for a hat, a ball for a head, hands that only came near the musket). The kit is the figure made for the model path, and
the pattern every other unit follows. The main session's work (models are the main session's); view and art only, nothing under `sim/`, `campaign/` or `game/net/`,
no hash, golden or pin moved; still behind `--soldiers=model` / `?soldiers=model`.

- **`tools/sprites/fig3d_kit.py`** (new). Geometry half, plain Python (no Blender): a small mesh builder (`Mesh.tri / quad` with a paint, a smoothing group and
  a per-corner shade; `ring`, `tube`, `limb`, `box`, `place`; the winding fixed by an inside point or a facing direction), the rig's rest joints, and the parts of a
  coated foot soldier of 1650, each written at three details (0 hero, 1 mid, 2 far): the coat's trunk with a linen falling band and brass buttons, the bandolier
  round the trunk with its wooden charges, the flared coat skirt with the front corners turned back on the facing colour, the sash with knot and tails, a hanger
  in its scabbard, a pouch, sleeves with big turned-back cuffs and fists, breeches, stockings with a calf, buckled shoes, a head with a long face, nose, eyes,
  moustache, pointed beard and hair to the collar, the cocked hat (a low crown, the brim turned up on three sides by `u = (1 - cos 3θ) / 2`, laced at the edge, both
  faces) with a swept plume, the matchlock (butt, wrist, fore-end, barrel, lock and serpentine) and the plug bayonet. **Normals are smooth across a form and hard at
  an edge** (summed per smoothing group at a point): the pilot's flat facets are gone. Paints are the kit's `COL` (skin, hair, felt, buff, hose, linen, leather, wood, gun,
  steel, brass ...) or a class (primary: the coat; secondary: cuffs, turn-backs, sash, hat lace; accent: the plume). **A shade per corner is the painter's wash** (under the
  skirt 0.4, the jaw, the cuff's inside); the shader now multiplies the faction's colour by the vertex colour so a class part carries it too.
- **The drill (the pose half, mathutils).** The rig's keyframes were drawn for a 40 px card: the piece hangs on the trunk and the hands only come near it. The figure
  states where its piece is each frame and where each hand holds it, and the arms are solved (two bones and a pole for the elbow, `ik2`, `set_arm`); the legs, the walk, the
  kneel and the falls stay the rig's. The musket and the bayonet are **slots of the figure's own** (a slot is only a 3 x 4 a frame; the bayonet's is zero in the base set).
  Musketeers: port arms standing, walking and kneeling (the piece across the body, muzzle over the left shoulder); firing with the trunk turned 42 degrees, the butt at the
  right shoulder, the piece levelled, the head down to the stock, the left arm out under the fore-end, a kick on the shot's frame; loading with the butt grounded by the left
  foot, the right hand to a charge, up over the muzzle and down (the rammer's stroke), then back to the port; the melee set at the charge (levelled at the hip, both hands on
  it), the thrust along the barrel, the butt stroke with the trunk's swing; the dead man's piece comes to lie flat beside him. The frame counts and what each frame means
  are the sprites' (attack 1 is the shot), so the shader's pick rules are unchanged.
- **Three details.** `export_fig3d.py` (`export_kit`, for a unit in `K.FIGURES`; other units keep the pilot's cut-down path) writes three LODs; `figures3d_res.gd` packs
  `<unit>/near`, `/mid`, `/far` and `meta.lods`; `game/figures3d.gd` shows the hero figure over `HERO_PX` 56 px a man, the far one under `FAR_PX` 26, the mid one between
  (hysteresis 8 %). Musketeers: **1,299 / 559 / 124 triangles**, 13 slots (11 bones, musket, bayonet), 60 frame rows, `west.res` 95 KB.
- **The modelling sheet.** `tests/figures3d_model_shot.gd` (needs a window): reads the exporter's JSON before packing, poses it on the CPU by its slot matrices and draws
  rows of turned copies (a frame each) with the game's figure light approximated; export + sheet is about 3 s, which is the loop the figure was modelled in.
- **Cost** (this desktop, RTX 3070, 1280 x 720, High, 1,731 musketeers marching and firing; sprites / models): 30 px a man (mid): 5.69 / 5.63 ms a frame, GPU 1.11 / 1.77 ms,
  1.22 M triangles; 67 px (hero, every man of the type drawn: the MultiMesh is not culled per man): 5.49 / 5.59 ms, GPU 1.03 / 2.81 ms, 2.68 M; 10 px (far): 5.73 / 5.65 ms,
  GPU 1.20 / 1.46 ms, 0.36 M. The frame is still CPU bound here. **Not measured: a phone or the Intel HD laptop**, where the hero tier with a whole army in the buffer is
  the number to watch (a cap on the tier by quality is the lever).
- **Open.** Other units (the kit's parts are written to be reused: 43 foot sets share the rig; mounted men, engines and flags are their own work); the rammer as a part;
  blending between a fixed pick's frames (the firing and loading poses snap); per-man variety (hair, a hat's tilt); the figures' shadows (`--figures-shadow=1`, off); the
  ghost behind walls; an outline or a darker rim at the far tier (the cards' black line is what makes them pop at 15 px).
- **Variety** (the owner: "Is there any way to add some variety to the models too? So the entire unit isn't identical?"). No second model: the kit marks vertices
  (`CUSTOM0.w` = a paint a man's own tone replaces: 1 hair, 2 skin, exported white x shade; + 4 x a group only some men have: beard, moustache, plume; + 32 on the hat)
  and `figures3d.gdshader` reads it with fractions of the man's index (view only, stable for a man through the battle): one of six hair colours and five skin tones, a beard on
  half the men and a moustache on three in four, a plume on two in three, the hat turned up to 12 degrees and tipped back, forward or to a side, height 95 to 105 %, build 95 to
  107 %, the faction's cloth faded or fresh (84 to 105 %). `fig_var` 0 switches it off. A missing group collapses to a point (no extra draw).

## 3D figures: many unit types (as built, 2026-11-20)

- The game side is ready for 25+ unit types in one battle (view only; nothing under `sim/`, `campaign/` or `game/net/`, no hash moved). A pack unit absent from the battle costs nothing (no material, no MultiMesh); a unit may appear in several runs and on both sides.
- Hiding the cards: `fig_hide` in `game/soldiers3d.gdshaderinc` is now `uniform ivec4`, a bit mask of 24 bits a lane: set `s` (0..95) is hidden when bit `s % 24` of lane `s / 24` is 1. Default `ivec4(0)` hides nothing, so the cards draw as before. `Figures3D.hide_value(ids)` builds it; `setup()` sets it (men's and ghost passes) for the base and melee twin set of every model unit present, `drop()` clears it.
- The kind comes from the pack (`e["kind"]`: 1 musket, 2 bow, 0 other); the const table is gone. `figures3d.gdshader` takes `fig_kinds = vec2(base, twin)`; the twin is kind 3 as every melee set is on the cards (`sprite_ob.gd` `_collect`). A unit with no twin gets `fig_sets.y = -1`, so variant 1 never draws.
- `fig_guard` (float, default 0, from the pack meta `guard`): when 1, a man in a melee holds attack frame 0 between strikes instead of the rest action (for figures that stand with the weapon upright at rest, such as the pikemen).
- A unit with fewer details than the pack's most keeps its far figure last (`_eff`).
- The detail cap: `Figures3D.max_tier_cap(n)`: Graphics Low never uses the hero tier of a three-tier pack (the mid figure is the nearest); `--figures-tier=N` / `?figures_tier=N` (0, 1 or 2: the nearest tier allowed) overrides it.

## 3D figures: the units as they are modelled (2026-11-20 on)

The owner: "I like it, I say we keep at this for the rest of the units, this looks great". Each unit is a function of `tools/sprites/fig3d_kit.py` built from the
kit's parts (the coat's trunk, skirt, arms and legs take a paint, a collar and a cuff; a new unit adds its own headgear, weapon and drill), its melee twin in `TWIN`, its
own slots in `OWN_SLOTS`, its pick kind in `KIND`, its melee guard in `GUARD`; exported together (`--units a,b,...`) into `assets/figures3d/west.res`. One line a unit:

- **w_pikemen** (and the melee set `w_pikemen_side`): comb morion with a small plume, buff coat, steel gorget, the faction's sleeves and breeches, sash, hanger, a 5.2 m pike
  (own slot; the shaft cast thicker at the mid and far details). Drill: **the pike upright at rest** (the butt grounded by the right foot, the left hand on the hilt), carried
  upright on the march, **levelled at the shoulder in both hands to fight** (the trunk turned, the thrust along the shaft), braced low against horse when kneeling; `GUARD` 1 so a
  melee's guard is the levelled pike, not the rest. The melee set: the pike gone (its slot zero), a short sword in the right fist (own slot on the forearm), the rig's cut.
  1,100 / 604 / 146 triangles.
- **buccaneers**: a knotted head cloth (the faction's colour), a rawhide vest over a short-sleeved shirt, bare forearms, crossed belts, a sash, a machete, canvas breeches,
  bare shins and hide shoes, a fusil with a 1.45 m barrel (own slot; the musketeer's drill: port, the shouldered aim, loading; kind 1). 1,133 / 553 / 142.
- **rodeleros**: comb morion, a steel breast, gorget and pauldrons over a buff coat, the faction's sleeves and breeches, the round rodela (the faction's face, a rim and ring of
  the facing colour, a steel boss) on the left forearm and a long sword in the right fist; both ride the rig's bones, so its guard, cut and shield punch are the rig's (no drill). 1,153 / 680 / 178.
- **cutlass** (the boarding party): a head cloth, an open waistcoat in the faction's colour over a bare chest, a wide sash with two pistols, canvas breeches, bare legs and feet, a
  broad curved cutlass in the right fist and a boarding axe in the left (the rig's bones, no drill). 996 / 493 / 148.
- Kit parts added for these: `bandana`, `vest`, `pistols`, `blade_part` (any blade from a centre line and half widths), `axe_part`, `rodela`; `arm_upper(cap=)` (a pauldron, a short
  sleeve), `arm_fore(cuff=None)` (a bare arm), `leg_lower(hose=, shoe=)` (bare legs, bare feet, plain shoes), `bandolier(flip=)`, `musket_local(muzzle=)`, `SEAT` (the breeches' seat
  for a figure without a coat's skirt). A figure with no entry in `POSES` keeps the rig's poses.
- **marines** (and `marines_side`): a round hat with a band, a short sea coat with broad cuffs, a white crossbelt, a cartridge box, canvas slops, a cutlass at the belt; the
  musket is an own slot with the musketeer's drill, and in the melee set it is slung across the back (`SLUNG`, on the posed trunk) while the cutlass (own slot) is in the fist. 1,051 / 533 / 150.
- **grenadiers** (and `grenadiers_side`): the tall cap (a stiff front in the facing colour, a brass plate, a fur band, a tuft), coat and turn-backs, a crossbelt and a big pouch, the
  musket slung on the back (part of the trunk), a grenade in the right fist (own slot: zero on the two frames after the throw, so it leaves the hand); the melee set draws the hanger. The throw is the rig's. 1,143 / 591 / 134.
- **colonial_militia** (and `colonial_militia_club`): shirtsleeves and a drab vest, canvas breeches, bare shins and feet, a musket (the musketeer's drill; the melee set holds it at the
  charge and swings the butt), and **each man one of three hats**: a farmer's straw, a slouch felt with the faction's band, a knitted cap in the faction's colour. That is variety groups 4 to 6
  (`V_ALT`): the shader shows one of the three by the man's index (variety off: the first). 1,109 / 557 / 150.
- **coureurs**: a fur cap with the tail behind, a fringed hide coat to the knee, the faction's sash, hide leggings and moccasins, a trade musket with a 1.4 m barrel (the musketeer's drill). 963 / 473 / 130.
- Kit parts added: `round_hat` (crown, brim, band, droop), `soft_cap` (a knitted cap or a fur cap with a tail), `mitre`, `grenade_part`.
- **The natives** share `_native` (a bare body in the fixed tone `skin_n`, black hair, clean shaven, a breechclout in the faction's colour, two bands of body paint, an armband) and differ by
  headdress (`feathers`: a ring or a fan, count, height) and arms: **native_warriors** (nine tall feathers, a round woven shield, a macuahuitl with obsidian teeth: 960 / 563 / 180),
  **native_bowmen** (a quiver, a long bow and string in the left fist, the rig's draw; kind 2: 878 / 549 / 142), **canoe_raiders** (a short ring of feathers, a javelin in the hand, two on the
  back: 822 / 489 / 148), **atlatl** (the thrower with a dart laid in it, a bundle of darts: 833 / 510 / 160), **w_slingers** (one feather, a sling, a net bag: 780 / 463 / 136),
  **torch_raiders** (a trade axe, a burning torch, two clay fire pots: 836 / 512 / 165), **shaman** (a tall fan, a bone necklace, a cape, a staff with rattles, a gourd: 908 / 563 / 148).
- **holcan**: quilted cotton armour and skirt with the faction's bands, a cotton cap under a tall fan of feathers, a long macuahuitl in the right fist with the left arm solved to its haft
  (`pose_holcan`: the rig's two-handed swing). 928 / 491 / 156.
- **maroons**: the fixed tone `skin_m`, a head cloth, cut-off canvas breeches, a rope belt, a machete; **one man in three wears a torn shirt and one in three has a captured musket slung**
  (variety groups 4 and 5, the third alternative empty). 913 / 477 / 132.
- **w_crew** (the gunner): bandana, shirtsleeves, a leather apron (bib and skirt in front), a pouch, no weapon. 801 / 408 / 124.
- **boarding_grenadiers**: the cutlass men's body with a crossbelt and pouch, the cutlass in the right fist and a grenade in the left (own slot, gone while it flies). 1,057 / 514 / 132.
- **sea_captain**: a broad hat with two plumes, the long coat with big cuffs, sash, crossbelt, two pistols, tall boots, a drawn cutlass. 1,049 / 528 / 128.
- **privateer**: a cocked hat with a cockade (no plume), coat, a neck scarf and sash in the facing colour, boots, a knife in the right hand and a pistol in the left. 1,035 / 532 / 130.
- **missionary**: a brown habit to the ankle with a cowl thrown back and a rope cord, a tonsured head, a tall cross in the right hand, a book in the left. 710 / 409 / 132.
- Kit parts added: `remap`, `head_of` (other tones, shaven, tonsured), `feathers`, `loincloth`, `paint_band`, `armband`, `bar_part` (any straight piece in a fist, with teeth), `bow_part`,
  `on_back` (quiver, javelins, darts, a slung musket), `cape`, `hood`, `_body`. **All 23 foot sets of the West pack are figures** (`assets/figures3d/west.res`, 1.75 MB); open: the four mounted
  sets and their horse, the guns and their limbers, the Rome pack.
- **The horse and its rider (2026-11-20).** A mounted figure is one figure on the unit's one armature: the horse on the horse rig's bones (`body`, `neck`, `head`, `tail`, `leg.FL` ...
  `shin.BR`) and the rider on its `r.` bones. `horse(parts, d, ...)` models the cavalry horse (a barrel of nine sections `BARREL`, neck with a crest of mane, head with ears, eyes and
  a bridle, tail, four legs of two pieces with hooves) and its tack (a saddle cloth in the class's colour with trimmed ends, a saddle, a girth, stirrups, saddle holsters on request).
  **The coat is the hair paint**: with the variety on each man's horse takes the hair pick's colour (bay, black, chestnut, dun, sorrel, grey), the mane, tail and hooves dark. The rider is
  the foot figures' own parts under `r.` slots (`rider_slots`), modelled in the foot figure's rest space: the pose half folds the seat (`H_SEAT`, the spec's rider seat) into his bones'
  matrices (`_mount` / `_dismount`), so the hat's tilt and every foot part work unchanged. `_seat` sits him down: the feet to the stirrups by a two-bone solve (`set_leg`, the knees out
  round the barrel; `STIRRUP` is in the horse's body space, so the modelled stirrup irons are under his feet in every frame) and the bridle hand to the reins (`REINS`); the reins are an
  own slot, a metre of strap stretched each frame from the bit (on the horse's head) to the hand (the slot's matrix carries the stretch; dropped to the withers while both hands aim).
  While he is thrown (the death's later frames) the rig's fall stands. Mounted sets have the cards' five actions (idle, walk, attack, death, gallop). New parts: `coat_tails` (the skirts
  spread over the rump), `cuirass`, `hat_plume`, `lance_local` (the pike with a two-colour pennon), `pistol_local`, `BROADSWORD`, `_horseman`.
- **lancers**: slouch hat with a plume, buff coat under a steel cuirass, the faction's sleeves, gauntlets, tall boots, a hanger, a 3.5 m lance with the faction's pennon. The lance is
  upright with its butt by the right stirrup at the halt and the walk (`L_ORDER`), sloped forward at the gallop (`L_SLOPE`), couched level and thrust in the attack (`L_COUCH`); `GUARD` 1
  (in a melee the lance stays couched between strikes). 2,023 / 1,084 / 293.
- **pistoleers** (+ `pistoleers_side`): the reiter in the faction's long coat with a crossbelt and sash, holsters at the saddle bow with the second pistol's butt showing. Base set: the
  pistol held muzzle up at the right shoulder (`R_READY`), levelled and fired with a kick in the attack (`R_LEVEL`; one pistol, the bridle hand keeps the reins: the cards showed one in each
  hand). Melee set: the broadsword in the fist (the rig's cut), the pistol back in its holster. 2,108 / 1,188 / 291.
- **dragoons**: round hat with a plume, the faction's coat with turnbacks and a crossbelt, a short musket across the saddle bow under the right hand (`D_ACROSS`); the attack brings it to
  the shoulder with both hands and fires over the horse's near ear (`D_AIM`), the reins dropped on the neck. 2,022 / 1,069 / 297.
- **mounted_arquebusiers**: comb morion, buff coat with a sash, the faction's breeches, a full-length arquebus; the dragoons' drill. 2,054 / 1,105 / 299.
- **The guns (2026-11-20, modelled and packed; the view does not draw an engine's figure yet).** An engine is a figure on its own rig (`cannon_engine`, `mortar_engine`: `frame`, `barrel`,
  `wheel.L`, `wheel.R`); the rig's poses stand (the recoil, the hauling's bob, the wreck with the barrel thrown off and a wheel down) and the muzzle's blast is an own slot shown on the
  attack's frame 1, as the cards' (`pose_gun`). Parts: `beam` (a squared timber), `gun_barrel` (cascabel, base ring, two reinforces, chase, muzzle swell, trunnions, a dark bore),
  `wheel_part` (iron tyre, felloes, spokes, hub), `blast_local`. **cannon**: a bronze barrel on a carriage in the faction's paint (cheeks, a long trail with an iron shoe, a transom, an
  axle, two spoked wheels), 878 / 519 / 162. **mortar**: a short fat bronze piece on a timber bed with the faction's rails and iron bands, 254 / 196 / 98. **naval_gun**: a long iron gun
  on a timber sledge with the faction's cheeks and cross pieces, a rope breeching, shot beside it, 530 / 311 / 194.
- **The Rome pack's foot (2026-11-20; the same pack file).** `_ancient` is the body of a man of the ancient world (a trunk in a tunic, mail or a cuirass, a short skirt `TUNIC`, bare arms
  under a short sleeve or a shoulder plate, bare legs or greaves, sandals). New parts: `helmet` ("roman": skull, neck guard, cheek pieces; "monte": the republic's taller skull;
  "corinthian": the head closed in bronze but the eyes and a slit; crests "fore", "plume", "knob"; a helmet does not take the hat's tilt), `scutum` (a shield curved round the man, a curved
  rectangle or an oval with a spine, a boss, a bare wood back), `spear_local` (the pike's shaft at a length, or the pilum with its iron shank), `leather_cap` (pale leather, a band of the
  facing colour), `belt`. **A spear is an own slot with a drill** (`pose_spear`): grounded upright by the right foot at the halt (`S_ORDER`), carried upright on the march (`S_CARRY`), and
  in the fight it rides the right forearm levelled (the rig's thrust); `GUARD` 1, so a spearman in a melee keeps it levelled between strikes.
  - **heavy_swords**: steel helmet with a fore-and-aft crest, banded steel and plated shoulders over the faction's tunic, the curved rectangular shield, a short sword. 972 / 593 / 174.
  - **legionaries**: bronze Montefortino with a knob, mail, the oval scutum, a pilum, the gladius at the hip. 1,097 / 624 / 202. **triarii**: the same with a tall black plume, greaves
    and a 2.3 m hasta. 1,124 / 626 / 187.
  - **spearmen**: Corinthian helmet with a crest in the accent colour, a linen corselet, the big round shield (the rodela at 1.25), a 2.5 m spear. 1,066 / 622 / 182. **hoplites**: a
    bronze cuirass, a horsehair crest, greaves, the aspis, the dory. 1,050 / 610 / 182.
  - **pikemen** (+ `pikemen_side`): the spearman's helmet and corselet, a smaller shield hung at the left shoulder (on the trunk, its face outward: both hands are on the pike), the
    5.6 m sarissa with the tercio pikeman's drill (`pose_w_pikemen`), a short sword for the melee set. 1,174 / 698 / 182.
  - **archers** (kind 2, the bow's cycle): tunic, a cap in the facing colour, quiver, bow. 892 / 553 / 142. **javelinmen**: leather cap, a small shield, a javelin in the fist and two
    on the back. 980 / 593 / 180. **slingers**: leather cap, a sling, a stone bag. 846 / 503 / 136. **gastraphetes**: the stocked belly-bow on the trunk, both hands brought to it
    (`pose_gastraphetes`). 906 / 567 / 158. **crew**: an undyed working tunic, the belt and the cap's band in the faction's colour, a pouch. 834 / 459 / 124.
  - Open for Rome: the two horse sets (`horse()` serves), the elephant, the camels, the three engines.
  - **shock_cavalry** and **equites** (2026-11-20): `_ancient(..., mount=parts)` builds the ancient body as the horse's rider; `horse(stirrups=False)`. The heavy horseman: a crested
    bronze helmet, a bronze cuirass, greaves, a round shield on the bridle arm, a 3.6 m lance (1,925 / 1,130 / 329). The republic's horseman: Montefortino, mail, a small parma, a
    2.4 m hasta, the sword at the hip (1,985 / 1,160 / 327). Both use the lancers' drill (`pose_lancers`) and `GUARD` 1. Still open for Rome: the elephant, the camels, the three engines.
  - The same day, after the first shots of a battery in the view: the gunner (**w_crew**) wears an open waistcoat and breeches in the faction's colour (in white shirtsleeves he did not
    read as his side's), and the field gun is sturdier for the game's high camera (wheels 13 cm wide with thicker spokes, broader cheeks and trail, a thicker barrel). The pack holds 43 units.
- **The guns in the view (as built, 2026-11-20).** With the models on an artillery unit's engines draw as their figure (`cannon`, `mortar`, `naval_gun`):
  `game/figures3d.gd` collects, for a pack key that no man draws, the ENGINE runs (`first >= sim.n` and `_unit_elook & 63` the key's set), builds the
  key's material and its MultiMesh per detail (same three tiers and rule as the men) and marks it in `engine_keys`; the engine cards pass the same
  `fig_hide` test as the men's (the card shader's `set` is the instance's look, an engine's the engine set) so they are hidden, the ghost's too.
  When engines are left or taken up `SoldierLayer._refresh_engines` calls `Figures3D.engines_changed()` (a plain rebuild of the engine keys' runs,
  instance counts and hide mask; the men's keys are never touched). The frame pick needed no new code: the figure shader already reads the card's
  engine view states from the instance (6 working: idle, or the walk while it moves; 7 wrecked: the death action's last frame; 8 left: idle, darkened;
  9 to 12: attack frame 0 loaded, 1 just fired with the blast and recoil, 2 / 3 winding by the reload), `tests/figures3d_test.gd` proves it against the
  cards in every state. Variety is off on an engine key (`fig_var` 0: no height or build, hair or skin, hat rule or per-man random). Size: the
  model's metres match the card's on screen (a battery's pixel extent as cards 646 x 114, as figures 644 x 116, within 2 %). Shots:
  `tests/figures3d_shot.gd --only=guns`.
- **The miniature look, a prototype (2026-11-20; the owner: "would a toon shader ... give them a thin border and 2 tone the colors? Maybe with some edge highlighting to make them look
  like tabletop minis?"). `--figures-look=mini` / `?figures_look=mini`, off by default** (`Figures3D.look_mini`, test switch `force_mini`). In `figures3d.gdshader` (`fig_mini`): the
  light is cut to two tones, a base coat and a shade with a narrow turn between them (`smoothstep(0.43, 0.57)` of the lamp's term); a highlight on what faces up (`N.y` over 0.5) and a
  light catch where a form turns from the eye while facing up; the dark edge line kept only where a form turns down or aside. **The outline** is a second pass of the same mesh
  (`Figures3D.outline_shader`: this shader's own code with the front faces culled and `FIG_OUTLINE` defined; the key's material's `next_pass`): the hull pushed out along the normals by
  `fig_ol` = `OL_PX` (1.0 px of a 720 px screen, scaling with the screen) and painted a flat dark brown; at the mid and far details only (the hero figure has no line round it). A thin
  piece gets a hairline (a quarter of the push): the kit's `V_THIN` (64 in the variety value: `@thin` part functions (a blade, a bar, a bow, a scabbard) and every own slot at the
  export: weapons, reins, a gun's blast); without it a pike became a black pole. Measured on the desktop (RTX 3070, 1,731 men at 30 px): 4.78 -> 5.48 ms a frame, GPU 1.51 -> 2.75 ms
  (the outline draws every figure twice: 1.16 M -> 2.32 M triangles); the two tones and the highlight cost nothing measurable. Phone and the Intel laptop not measured. Open: the
  owner's look on his devices; a cheaper line from the far mesh (a third of the triangles, but a second buffer upload a tick); the line off on Graphics Low.
- **All 27 sets of the West pack's men and horse are figures** (`west.res`, 2.4 MB). Open: the guns, limbers and carts, the Rome pack (its horse can reuse `horse()`), shadows, and the
  ground mark under a horse (still a man's size).

- **The figures' cost, first pass (as built, 2026-11-20).** The reason: on the owner's phone (Adreno 650, Firefox, Graphics High, about 1,400 men) the cards run about 30 fps at far zoom and 27 at normal zoom, the figures about 25 and 22 (zoomed right in they are equal): about 17 % of the frame rate exactly where most men are on screen and each is small, a vertex cost (the pack's meshes were unindexed triangle soups, every vertex running 6 bone-texture fetches). Built: (1) `tools/sprites/figures3d_res.gd` welds identical vertices (position, normal, colour and CUSTOM0 all equal) and writes an index array per surface (triangle order and winding kept; the pack's "tris" still counts triangles, `west.res` 3.7 to 2.8 MB); (2) `figures3d.gd` `_show_tier` sets `fig_blend` 0 on the unit's material (and its outline's) at the far tier, and at the mid tier on Graphics Low (one material per key: the uniform follows the tier, so a unit with fewer details is right too); the hero and mid figures on High and Medium are unchanged. `verts_drawn()` and a `verts` field in `tests/figures3d_bench.gd` give the vertices the vertex stage runs a frame. Vertices in the pack (43 units, 3 details each): hero 141,657 to 46,980, mid 78,795 to 33,278, far 22,362 to 10,901 (musketeers 3,897 / 1,677 / 372 to 1,355 / 679 / 208). Bench, 2,000 men (1,731 alive) at 1280x720 on an RTX 3070 (frame-capped about 5.5 ms; gpu_ms is the signal, two runs each): far zoom (man 15 px) vertices drawn 736,560 to 411,840, gpu_ms cards 1.16 / 1.15, figures before 1.44 / 1.47, indexed 1.35 / 1.35, no blend 1.34 / 1.36; normal zoom (man 30 px, mid) vertices 3,320,460 to 1,344,420, gpu_ms cards 1.09 / 1.10, before 1.79 / 1.78, indexed 1.50 / 1.55, no blend 1.53 / 1.52 (no change expected at the mid on High). The desktop GPU hides most of it; the phone is the test.
- **The torsion engines (as built, 2026-11-20).** `bolt_thrower`, `scorpion` and `stone_thrower` in `fig3d_kit.py`, on the old rigs (`bolt_engine`, `scorpion_engine`, `onager` in `spec.json`) and their old poses (`build.py` `engine_pose`: the arms thrown forward on the shot, the slide run out to catch the string, the onager's arm up against its buffer, the wreck toppled). The bolt thrower (`_torsion`): a tripod, a stock with a dark slide and an iron claw, the spring frame (two rope skeins between capped beams, bronze washers, the top beam in the faction's paint so it reads from above), two pale arms with iron tips, a winch with handspikes; own slots `bolt` (shown loaded: idle and attack frame 0), `string.L` / `string.R` (a metre of cord each, stretched by `span_m` from the arm's tip to the claw while drawn, to the middle point between the tips once shot; gone on the wreck). The scorpion is the same at three fifths (`_bt` maps the frame's points); its tripod (`tripod`) and carrying poles (`poles`) are own slots: the tripod hidden and the poles shown on the move (the engine rides at shoulder height as on the cards; the crew's figures do not hold the poles yet). The stone thrower: two long beams on four solid wheels, the skein across with bronze washers, braced uprights and a buffer beam with its cushion in the faction's paint, a pale arm with iron bands, a sling and pouch, a winch with handspikes; own slots `stone` (idle, attack frames 0 and 3) and `rope` (winch to arm while it is hauled down). Triangles hero / mid / far: bolt thrower 624 / 516 / 248, scorpion 720 / 612 / 280, stone thrower 684 / 522 / 310. The Rome crewman now wears the faction's colour (a primary tunic, undyed sleeves), as the West's gunner does. `tests/figures3d_shot.gd --only=guns --guns=bolt,stone,scorpions` shoots any batteries by unit key.
- **The camel and its riders (as built, 2026-11-20).** `camel(parts, d)` in `fig3d_kit.py`, on the camel rig (the horse's bone names and poses, `spec.json` rig `camel`): a deep barrel (`C_BARREL`) on long legs with broad dark pads, one hump under a cloth in the faction's colour (its hem in the trim) with a pad saddle and two horns, a neck in two lengths on the one bone (low out of the chest, then up), a small head with a rope halter, a thin tufted tail; own slot `reins` (one rope, from the halter ring `C_BIT` to the rein hand). The riders are `_ancient` bodies on the `r.` bones at `C_SEAT` (the rig's seat, on the hump): `camel` a turban (`turban`), a small round shield and a sword; `camel_archer` a cap, a quiver and the bow (pick kind 2, the bow's cycle). `pose_camel`: `_seat` now takes the seat, the feet and the rein hand's place (the camel rider's feet forward on the camel's shoulders, knees wide); the swordsman's rein hand goes to `C_REINS`, the archer keeps the rig's two arms and his rein lies on the neck. At the far detail the hump is the cloth alone and the neck one length. Triangles hero / mid / far: camel 1,809 / 1,117 / 330, camel archer 1,715 / 1,067 / 296.
- **The war elephant (as built, 2026-11-20).** `elephant_body` and `elephant` in `fig3d_kit.py`, on the elephant rig and its old poses (`build.py` `elephant_pose`: the amble, the trunk swung and the tusk gore, the beast rolled on its side). The beast: a barrel (`E_BARREL`) on four pillars with pale nails, a domed head with a frontlet in the accent colour, the trunk in three lengths on its three bones, two tusks, the ears as thin sheets on their bones, a thin tufted tail; a caparison in the faction's colour over the back and down the flanks (its rings follow the barrel's own rows, hems in the trim); the howdah on it: a timber box with a rim in the trim and two shields hung on each side. The crew are `_ancient` bodies on their own bone prefixes (`_ancient(..., pre=)`; `_mount` / `_dismount` take the prefix and the seat, `E_SEATS`): the driver `d.` astride the neck (his legs solved to `E_KNEES` behind the ears while he rides), a cap and a goad; two javelin men `j0.` / `j1.` standing in the howdah in linen and crested helmets, a javelin in the throwing hand, their poses the rig's. No own slots. Triangles hero / mid / far 3,815 / 2,229 / 785 (a unit has few). The pack is 49 units: every set of the Rome and West packs has its figure.

## 3D figures are the default (as built, 2026-11-22)

The owner played a battle on his phone with `?soldiers=model` and said "3d worked and looked great". The figures (`game/figures3d.gd`) are now the default; the
painted cards are the way back. View only: nothing under `sim/`, `campaign/` or `game/net/`, no hash, golden or pin moved.

- **The rule** (`Figures3D.wanted()`): off for `force_off` (tests) and for `--soldiers=cards` / `?soldiers=cards`; on for `force_on` and for `--soldiers=model` /
  `?soldiers=model`, which wins over the saved setting; otherwise on unless the saved setting is "cards". Everything that kept the cards still does: a device on
  the compatible path (`vtf_ok()` false, `--soldiers=cpu`, the saved Compatible preference), the 2D view, unit sets the pack does not hold, a missing pack.
- **The setting**: Options, row "Figures" beside "Soldiers" (`3D figures` / `Cards`), saved as `[video] figures` in the user settings file (default "model"),
  `Figures3D.load_pref` / `save_pref`; it takes effect at the next battle. The row stays visible on the compatible path (no hiding logic).
- **Telemetry** (view only): the `battle_view` event gains `figures` (the figures are drawing) and `fig_men` (their `men`); every `perf` row gains `fig_tier` (the
  tier showing, -1 with no figures), `fig_tris` (`tris_drawn()`, 0 with none) and `fig_px` (`man_px()` to one decimal, 0 with none).
- **Why the telemetry**: on an Adreno 650 phone with 1,445 men in a town the figures ran at a median of 14 fps fighting, against 36-49 with the cards on earlier
  builds, and about 2.6 million triangles a frame at every zoom; the cause is not yet found. The next phone battle's `fig_tier` / `fig_tris` / `fig_px` say
  whether the tiers switch at all.
- **Tests**: the scripts that check the cards are pinned with `Figures3D.force_off = true` (anim_pilot_test, anim_parade_shot, anim_pilot_shot, anim_charge_shot,
  duel_shot, side_set_shot); webcheck's main run puts `&soldiers=cards` on the 3D-battle URLs that check the card paths, and its `-figures` check also loads a URL
  with no `soldiers=` parameter.

## The figures' ghost (as built, 2026-11-25)

The 3D figures (`game/figures3d.gd`) had no ghost pass: a man drawn as a figure behind a house or a tree vanished, where a card is shown through it as a
see-through silhouette ("The ghost and the map camera"). Now both have it. View only: nothing under `sim/`, `campaign/` or `game/net/`, no hash moved.

- **Technique** (the cards' own): the figures' shader writes stencil 1 in the main pass (`stencil_mode write, compare_always, 1;`; the outline pass's copy of
  the code drops it); the ghost draws only where the stencil is not 1, i.e. where the depth test hid the man. The ghost shader is `figures3d.gdshader` again,
  built in code (`Figures3D.ghost_shader()`, as the outline's) with `FIG_GHOST` defined: unshaded, blended, no depth test, no depth write, `stencil_mode read,
  write, compare_not_equal, 1` (it writes the stencil too, so the parts of one figure and the men on one another do not blend twice; the cards' ghost
  does not). Only the viewer's living men (`own_side`, state under 4), the faction's primary colour lifted 18 % to white, alpha `ghost_k`.
- **Cost**: the ghost draws the FAR figure (about 120 triangles) at every zoom, as a second instance on the far MultiMesh of each key (the same resource: no
  second buffer); when another detail shows, the far MultiMesh gets the rows too (`_fill_ghost`, one more buffer copy a tick). Poses are the far figure's from
  the same rows, so frame and facing match the figure in front; the far figure has no frame blend, so a hero or mid figure between two frames differs a little.
- **Switches** (the cards'): Graphics Low, no viewer side (`sl.viewer_side < 0`) and `--ghost=0` / `?ghost=0` build none; `View3D._drop_ghost()` drops both;
  the strength is the cards' (`GHOST_K` faded by the zoom: `View3D.sync_camera` -> `set_ghost_k`). The cards' compatible-lift gate (the coarse grid) does not
  apply: the figures write the stencil on any lift path. `--demo-ghost=deg` (the placed group) shows both. The probe (`--ghost-probe`) toggles both ghosts and
  hides both men's passes for its positive control.
- **Known**: the far figure is a little wider than the hero or mid one drawn over it: a few edge pixels of ghost tint round men in the open (the probe's worst
  patch 0.014 of its pixels, the test's chest pixels 1 in 12); the ghost of a crowd is lighter than the cards' (a figure is thinner than its card).
- **Measured** (`tests/figures3d_bench.gd`, 1,300 musketeers, 1182 x 450, RTX 3070, GPU times near the timer's noise): z 2 (mid figures) ghost off 344 draws
  801,678 primitives 7.28 ms mean 1.43 ms GPU; on 345 draws 957,918 primitives 6.86 ms 1.19 ms. z 1 (far): off 354 draws 253,598 prims 5.51 ms 0.99 ms; on 355
  draws 409,838 prims 6.76 ms 1.45 ms. One extra draw per key; primitives + 156,240 (1,129 men x 138); a phone is not measured.
- **Tests**: `tests/v3d_test.gd` part 11 runs the ghost checks for the cards (`Figures3D.force_off`) and for the figures (house: ghost pixels in the faction's colour,
  none for the enemy, almost none in the open, none on Low); `tests/figures3d_test.gd` (instances, far MultiMesh, stencil lines, the viewer's side);
  `tests/figures3d_ghost_shot.gd` (cards against figures, house and woods, far and near zoom, and `--scene=probe`); `webcheck -ghost` runs the probe for the cards
  and for the figures.
## The scene's load (as built, 2026-11-25, view only)

The owner's phone (Adreno 650, Firefox, canvas 1182 x 450, High) ran a custom town battle of 1,445 men at a median 14 fps with about 2.6 million
primitives and 1,500-2,100 draw calls a frame at every zoom; the figures were not the bulk. `tests/scene_prof.gd` (windowed: a custom West town like the
phone's, seed 81233, level 2, walls 2, 436 trees; or a West field of 4,218 trees and 896 men at the laptop's 1672 x 812) measures the whole frame (the
colour and the shadow pass apart, the canvas's draws) at each zoom, then with one part hidden at a time. Nothing in `sim/` or `campaign/` changed.

**What it found** (town, every zoom alike, before): 2.87 M primitives, of which the shadow pass 1.70 M (two splits, and every caster drawn whole into
both: every MultiMesh carried a box over the whole field, so nothing was ever culled); the town's houses 1.50 M (500 k a pass), the board 505 k (168 k a
pass: 83,545 vertices, casting into both splits), the trees 401 k (436 full forms: the plants' tiers began at 700 trees), the figures 256 k, the rest
(dressing, props, the fort, the kit cards, camp and fx) about 130 k. Field: 1.42 M, the trees 671 k (the far tier one MultiMesh over the map, drawn
whole at every zoom), the board 477 k. Draw calls: the 3D scene 36-250; the canvas (the HUD 320-530, the overlay's markers 380-615) the rest.

**What was cut** (all view only):
- **The town in tiers by the zoom** (`view3d.gd` `set_town_zoom`, `_town_chunks`, `_town_far_caster`; `town3d.gd` `mesh_lod`): FAR past cam_size 75 m
  (one MultiMesh a kind over the map in the FAR form: the walls' and roofs' swatches whole, the small dressing on them, window frames, trims, rails,
  under 0.3 m^2 a triangle left out; its shadow from a shadow-only twin in the BODY form, the walls and roofs alone); MID 45-75 m and NEAR under 45 m
  (the rows in 64 m squares with tight boxes, so what is off the screen is culled; MID draws the LITE form, NEAR the full one; the shadow from a twin
  in the FAR / LITE form). A piece made of small parts (a cart, a pier, a stall, a stake palisade at LITE) keeps the next form up (`LOD_KEEP`, the share
  of its surface a form must keep). The forms are the same vertices with fewer triangles, cut once at load: LITE about 35 % fewer, FAR about 57 %.
  Found on the way: a caster's box that ends under about 60 m over the board's highest ground loses its shadow in the lamp's map (measured; cause in
  the engine not found): the shadow twins' boxes are raised to it (`TOWN_BOX_TOP`), the drawn ones stay tight.
- **The lamp's splits by the zoom**: one shadow map past cam_size 45 m (`SPLITS_ONE_OVER`), two splits closer, as before (a 4096 map over 200 m holds
  more texels a metre than the screen has pixels). `--v3d-splits=` still holds them.
- **The board** in 48-cell tiles (culled off screen), its far form (every second node) past 50 m and in one mesh past 180 m; its shadow from one coarse
  mesh (every fourth node) 0.6 m under the ground, so it never shades the ground it stands for (the old self-shadow's fine diagonal grain on the
  ground is gone with it). `terrain_mi` keeps the whole mesh, hidden.
- **The trees**: the plants' tiers for every map with trees (`LIGHT_OVER` 0: a town's few trees drew their full forms at every zoom); the far tier in
  160 m squares, and its one MultiMesh over the map past 180 m (where every square is in view anyway).

**After** (primitives, whole frame with the figures; town at zoom 0.2 / 0.6 / 1.0 / 1.7): 834 k / 554 k / 615 k / 547 k (was 2,866 k); without the
figures' 256 k, 577 k / 298 k / 358 k / 290 k. Field: 758 k / 547 k / 470 k / 417 k (was 1,023 k / 1,420 k). Graphics Low town 878 k -> 532 k / 387 k.
The 3D draws stay 36-250; the 600-call goal is out of the scene's reach: the HUD and the overlay draw 620-930 calls of the canvas. The pictures
(`~/.cache/sc_perf/shots/{town,field}_{before,final}_z{0.3,1.0,3.0}.png`) differ only in the men's poses, the ground's lost self-shadow grain and, far
out, the trees' light forms; the house shadows and the near forms are the same. The table: `~/.cache/sc_perf/attribution.md`.

**Telemetry**: every `perf` row gains `town_tris` and `tree_tris` (one pass, the town's and the trees' triangles in the ground in view: the shadow pass
draws about as many again), `town_lod` (0 far, 1 mid, 2 near), `tree_lod` (the same, -1 untiered), `ground_lod` (1 the far form) and `splits` (1 or 2).

**Open**: the figures' far tier (256 k in the town, every zoom) and the canvas's draw calls (HUD, overlay) are now the bulk; a phone battle to read
the new fields.

## Water of its place (as built, 2026-11-26)

The owner (2026-11-26): "Can you take a look at the water in the battle. Can [we] make it look a little more real? Similar to where they are actually fighting if possible." View only: nothing under `sim/` or `campaign/` moved, so the rules hash is unchanged. The target is the water of a very good diorama of that coast (clear resin with painted depth, a glossy moving surface, lace foam), not an ocean simulation.

**Where water is drawn, and what now shares one look.** (1) The 3D sea battle: `game/sea_water3d.gdshader` over `game/sea_water_body.gdshaderinc` (the same body the 2D sea screen's canvas shader uses), the swell grid, the coast's land shader (`sea_land_body.gdshaderinc`), the weather (`game/sea_weather3d.gd`). (2) The land battle: sea at a coast, harbours, the lake of Tayasal and rivers are all one water branch of `game/terrain_body.gdshaderinc` (`terrain_col`), drawn by `terrain3d.gdshader`; there is no moat with water on any map (a ditch is dry ground). Both bodies now take their colours, clarity, foam and wave size from one table, `game/water_look.gd`, and the sky from `Weather.spec`.

**The look.** *Depth is the colour*: the sea body already had a depth (the campaign bathymetry capped by a shelf from the coast distance); the land body had none, so `terrain_layer.gd` bakes the sea's distance from the shore (a chamfer over the 4 m cells, metres / 240 since the second pass (it was / 80) in the seamap's new alpha: no new texture) and a river's depth comes from its bed height as before. Colour = the bottom's own colour with red absorbed first (`exp(-(0.55, 0.14, 0.07) x depth)`), faded into the palette's clear tone, then its mid and deep tones; clarity stretches the bottom's reach (a clear sea shows its bed to twice the depth of a silty one) while the deep tones follow the true depth. The wet band above the water is narrower and darker, with a darker line at the swash's edge (sea) and the board's soft meniscus (land). *Surface*: the land body has three scales of waves as normals (analytic sines with warped phases, no texture read), travelling with a fixed breeze (the land battle has no wind), Fresnel sky in the weather's colour, a restrained glitter; the sea body keeps its three trains and the spatial wrapper adds the Fresnel sky and glitter from the ripples' normal (`sea_water_color_n` returns it). Caustics (netted lines, ridged value noise at two scales) only in clear shallows, off under cloud. *Foam*: a soft lace at the waterline that breathes with the swell, broken by noise, more on windward shores (wind against the shore normal), in a blow and with the palette's amount; shoals keep their foam; wakes and splashes untouched. *Weather*: overcast and storm give a greyer sky reflection (`WaterLook.sky_of`), no glitter or caustics, more foam; the sea's `wx_dark` / `wx_caps` hooks are unchanged. *Cost*: no new pass, no screen or depth read, no new texture read (the seamap read is one `texture()` for its RGBA instead of two); the sea body's `vnoise` count in the shallows is unchanged (caustics reuse the two reads); Low keeps the flat depth colour of its palette (no noise, no caustics, no waves, no sky), High adds roughly 7 `vnoise` / sine evaluations to water pixels only.

**The table** (`WaterLook.PAL`; colours as the shaders grade them; clar = clarity, 1 the reef water; refl = sky reflection):

| Key | Where | Bed | Clear | Mid | Deep | clar | foam | rough | refl |
|---|---|---|---|---|---|---|---|---|---|
| `w_island` | West: Cuba, Hispaniola, Jamaica, Puerto Rico, Trinidad; a land battle on green ground | pale sand | aquamarine (0.15, 0.55, 0.60) | azure (0.05, 0.37, 0.62) | cobalt | 1.35 | 1.0 | 1.0 | 1.0 |
| `w_main` | West: Mexico, Yucatan, Central America, Spanish Main, Gulf Coast, Texas, Florida; a land battle on dry or arid ground | olive sand | green-teal (0.13, 0.45, 0.45) | blue-teal (0.05, 0.31, 0.44) | dark blue | 0.8 | 0.9 | 0.95 | 0.9 |
| `w_silty` | West regions bluefields, tampico, new_orleans, atakapa, belize, karankawa, mompox, tamaulipas (mangrove, river mouths) | silt | olive-green | olive | dark olive | 0.4 | 0.6 | 0.7 | 0.8 |
| `w_river` | West rivers | brown (tea at the margins) | olive (0.40, 0.40, 0.24) | dark bottle green (0.19, 0.29, 0.20) | (0.09, 0.17, 0.13) | 0.3 | 0.45 | 0.45 | 0.9 |
| `w_lake` | Tayasal (the natives' oppidum on a coast) | pale green | jade | green-teal | deep teal | 0.7 | 0.3 | 0.3 | 1.1 |
| `r_med` | Rome: the Mediterranean (default) | pale limestone | blue-green (0.13, 0.46, 0.58) | blue (0.04, 0.26, 0.54) | ultramarine | 0.85 | 0.9 | 0.9 | 1.0 |
| `r_rocky` | Rome: sardinia, corsica, bruttium, epirus, illyria, aetolia, achaea, laconia, attica; a land battle on rocky ground | grey-green | dark teal (0.09, 0.38, 0.47) | deep blue (0.03, 0.24, 0.43) | near black blue | 0.8 | 1.1 | 1.0 | 1.0 |
| `r_north` | Rome: lusitania, gallaecia, baetica, cisalpina, venetia, arverni, allobroges; a land battle on green ground | grey sand | grey-green | cold slate | dark slate | 0.6 | 1.4 | 1.4 | 0.9 |
| `r_river` | Rome rivers | olive-brown | grey-green (0.38, 0.47, 0.34) | green-blue (0.15, 0.32, 0.32) | (0.07, 0.19, 0.21) | 0.35 | 0.5 | 0.5 | 0.9 |
| `steel` | any pack under snow cover | grey | steel grey-green | slate | dark slate | 0.7 | 1.1 | 1.1 | 1.0 |

**Second pass (2026-11-26, view only).** *A river reads as water* (it read as a dirt road): the palettes above are darker and cooler than the banks (colours are linear; the output is sRGB), the channel has a depth profile (the rivmap, now RGBA8, carries in its alpha the metres inside the bank over 8 m, `terrain_layer.RIVER_PROFILE_M`: bed colour at the margins, mid then deep tones in the middle; no new texture and no new read), a broad soft sky term that grows as the eye comes down (`1 - cos` of the view, plus the Fresnel) lifts the far reach, sparse bright streaks drift along the channel (`wl_flow` is now set, the river runs along x; none under cloud), the waterline is a thin dark wet line on the bank and a thin pale edge on the water, and the ford (the rivmap's G channel, a band across the whole width) is the clear tone over a pale grey-green gravel, lighter than the channel, with riffles (short white flecks across the flow). Measured in the far shots (mid-channel / road or bare earth / ground beside): river vs road dE 15.7 -> 44.2 (west bridge), 26.7 -> 60.3 (Rome ford); river vs ground dE 25.6 -> 44.0 and 19.4 -> 54.2; river L / ground L 0.99 -> 0.77 and 0.84 -> 0.64. *The sea beside a town*: the ramp is the distance from the shore in the seamap alpha, now to 240 m (it stopped at 80 m so the open sea never left the pale tones): pale bed over the first 10 to 25 m (depth 0.2 + 0.085 d, the old 0.2 + 0.08 d + 0.0008 d^2 was near the same there), the clear tone out to about 45 m, the mid tone mixed in from 45 to 100 m and the deep tone from 110 to 210 m (distances divided by clarity^0.35; before, the mid tone was half in at about 56 m and never complete inside the 80 m cap, the deep tone unreachable). The clear tones are toned down (table), the Mediterranean's pale band narrower (clarity 0.85), caustics only in the first pale band (to about 30 m), the lamp's light and dark on the wave faces gained (the slopes are a few percent, so the gain is large) so waves show as facets. A quay or a sea wall is counted as 100 m from a beach (land cells that are urban, road or plaza beside water seed the distance at `QUAY_M`), so the ramp starts at the mid tone there; it has no effect on the Havana and Cartagena walls in the shots (their wall foot is not flagged in the vegetation grid; not traced). *Hard-edged patches in the open sea* were not the depth read: they were the ships' wakes, whose bubble texture did not fade at the ribbon's two edges (`sea_wake3d.foam_strip_texture`), found by turning the water terms off one by one (caustics, foam, waves, depth, swell, Fresnel each left them in); the ribbon's sides now fade. Low takes the new colours and the river's profile and waterline, nothing else.

**How the place is chosen** (`WaterLook.choose(pack, ground, kind, region_key, area, snow)`). The sea battle knows its campaign region (key and area) when it comes from the campaign: it picks the Main, the silty coasts, the Atlantic and the rocky shores by region. The land battle's setup carries no region (campaign `city_dict` has the city, its culture and the ground palette only, and `campaign/` is not mine), so it chooses by pack, ground palette (dry / arid is the Main, green the islands; Rome's green is Gaul and Atlantic Iberia, rocky the mountain coasts), the water kind (a river from `sim.riv_on`, the lake from the oppidum plan on a West coast) and snow cover. What the data cannot tell apart: Cartagena from Portobelo by name in a land battle (both by ground), the Tiber (Roma's region is not in a land battle's setup, so Roman rivers are one green-brown), Gulf from Main coasts in a land battle, and a river's flow (the map has no direction, so the ripples travel with the breeze, not downstream; `wl_flow` is the uniform for it).

**Files.** `game/water_look.gd` (table, chooser, uniform setters), `game/sea_water_body.gdshaderinc`, `game/sea_water3d.gdshader`, `game/sea_land_body.gdshaderinc` (the wet band), `game/sea_look.gd` (applies the palette, replaces the Mediterranean overrides), `game/terrain_body.gdshaderinc` (the water branch), `game/terrain3d.gdshader` (`wl_vw`, the eye vector, only in the 3D view; the flat views look straight down), `game/terrain_layer.gd` (distance in the seamap alpha, palette, sky). `game/impacts3d.gd` is untouched: it still reads `sea_col`, which `apply_land` sets to the mid tone lerped toward the clear one. Tests: `tests/water_look_test.gd` (headless: table, chooser, stops, sky), `tests/sea_shot.gd` gained `--pack`, `--region`, `--weather` and prints the palette chosen. Shots and frame times: the scratchpad `sc_water/shots/before`, `after`, `sheet.png`.
## The figures' last tier and the overlay's redraws (as built, 2026-11-26, view only)

Measured with `tests/scene_prof.gd` (phone frame 1182 x 450, High; new flags `--battle --ticks=N` (the battle phase, not the deployment), `--running`, `--every-frame`,
`--cparts`, `--hudshots=DIR --tag=T`, `--only=`). Before: the figures were the far tier (town 260,792 triangles, field 159,264) drawn twice, the colour pass and the ghost
(`vis` primitives 519 k / 318 k); their shadow pass is already only the cards' casters (1.8-5.9 k: figure shadows are off by default, `--figures-shadow=1`).

**Last tier** (`figures3d.gd` `tiny_arrays`, built per key at load from its far mesh, no change to the kit): the far figure cut into legs / body / head at 30 % and 77 % of
its height, each band a crossed pair of cards (12 triangles, 24 vertices a man) of the band's largest surface's look (class, colour, paint; the lower and upper half give
the card's bottom and top vertex colours), carried by its commonest slot (so the animation still moves it), width 1.3 standard deviations of the band's vertices, colours 12 %
darker (`TINY_DARK`), the variety's beards, plumes and thin pieces (weapons) left out. Own material with the faces not culled. The switch is under `TINY_PX` 7.5 px a man
(zoom 0.46 on the phone frame), with the tiers' 8 % band; judged by pictures (`~/.cache/sc_perf2b/shots/cmp_*.png`): at 9 px the legs and spears were visibly missing, at 6.7-7.5
px the unit still reads the same. The ghost draws the same MultiMesh and buffer (cards, no extra copy); the far figure's ghost MultiMesh again above the switch. Graphics Low: the
same (no ghost, mid figure nearest); `?soldiers=cpu` / no vertex texture: the figures are not drawn at all (cards), unchanged. `--figures-tiny=0|1`, `force_tiny` in tests;
telemetry `fig_tier` is 3 at the last tier. Primitives (whole frame, town): zoom 0.2 851 k -> 365 k, 0.4 807 k -> 321 k; field 746 k -> 449 k, 576 k -> 279 k; 0.6 (9 px) and up unchanged.

**The ghost fringe, fixed (2026-11-26, second pass).** The browser check (`checkGhost`, figures) read 0.073 (21 of 338 men pixels) on the live build: tinted fringes on our own men in
the open. Separated natively with `View3D.ghost_probe_measure` (the probe's comparison as numbers, now with `drift`: the pixels that differ between two ghost-hidden frames four frames
apart): drift is 0 at every size tried, so it is not the pose clock (b; the paused sim holds `now`); the changed pixels were the ghost's own: it drew the FAR figure's mesh with both
faces while the men's pass drew a nearer tier, so the back faces and the far mesh's edges stood past the stencil the men write (a). Fix: the ghost's shader now culls back faces like the
men's pass (two-sided only for the last tier's cards, which the men's pass draws two-sided: `ghost_shader(two_sided)`), its frame blend follows the men's, and under a nearer tier its far mesh is drawn
`GHOST_INSET` 2 cm inside along its normals (`ghost_inset`, vertex stage). Chosen over the ghost drawing the men's own mesh at every tier (`GHOST_SAME_MESH`, kept as a switch): that is fringe-free
but doubles the hero / mid mesh, +51 % whole-frame primitives at the near zoom (town 1.53 M -> 2.31 M), over the 15 % allowed; the inset costs nothing (primitives identical to before at every zoom). Native probe
shares before -> after (1560x720, worst share of a patch; hero / mid / far / last): 0.014 / 0.014 / 0.017 / 0.000 -> 0.007 / 0.007 / 0.007 / 0.000 (780x360 last tier 0.017); the native build never reproduced the browser's 0.073, so the
margin, not a before / after at 0.073, is the evidence. `tests/ghost_fringe_test.gd` (window; the probe at the hero, mid, far and last tier, worst share under 0.02, control over 20 pixels).
The ghost still shows the one or two pixel row where a man's foot is under the ground (the depth test the ghost does not have; at the last tier forced at zoom 4, 0.017).

**The last tier's second pass (2026-11-26).** Height: the cards stand over the far figure's whole bounding height (every vertex, the foot at most `TINY_SINK` 6 cm under the ground; a band with no
surface is stood over by its neighbour): the worst key was 0.67 (mortar), now 0.96 or better (`tests/tiny_height_probe.gd`; `figures3d_test` checks every key within 5 %). Head band: the colour
of the upper half's largest surface (hat, helmet, hair; not the face) and as wide as the farthest vertex of that half (a brim). Width: each card is the band's silhouette area (the surface projected on
the front or side plane, `TINY_COVER` 0.8 for overlaps) over its height, not 1.3 sigma. Tone: `tiny_gain` (uniform of the FIG_TINY shader, per key in `TINY_GAINS`, measured by
`tests/tiny_switch_shot.gd` with `--tiny-gain=` so the formed unit's patch has the far figure's mean luminance at 7.5 px; default `TINY_GAIN`). Still 12 triangles a man.


**Every key keeps its side's colour at the last tier (2026-11-26, the rider's coat).** The second pass gave the top band the hat's colour, which for a mounted man left the horse's coat in the middle band
and no owner colour anywhere (lancers: a brown horse under a black block). Mounted keys are those whose unit row has `mount` 1, 2 or 3 (horse, camel, elephant: `Figures3D.tiny_mounted`). For them
`tiny_arrays(src, mounted)` finds the saddle (the height under which 8 % of the owner-coloured surface, colour class over 0, lies: `TINY_SADDLE_SHARE`; the horse is a fixed colour), makes the top band the
rider from there up, and the two lower bands the horse (legs, body) split at half the saddle's height. The rider band takes only the owner-coloured surface: its colour the largest such look, its centre and
width from that surface alone (silhouette over the coat's own height, 5th to 95th percentile, so the pennant and the lance tip do not thin it; not under the spread of its vertices); the hat is dropped, the
card still stands to the figure's full height. For foot keys, bands under the head count an owner-coloured surface `TINY_COAT_BIAS` (2) times against another look (the rodeleros' grey cuirass hid the red coat:
share 0.49 -> 1.58 of the far figure's). The measure: `tests/tiny_switch_shot.gd` prints `SHARE key mount share_far share_tiny ratio` (the fraction of the unit patch within 25 degrees of the owner's hue and
over 0.35 saturation, last tier over far; floor 0.6 to 1.7 for keys over 0.08); `figures3d_test` checks every mounted key's top band is a faction class and the musketeers (the control) are built as before.
Tone re-measured for the changed keys (`TINY_GAINS`: lancers 0.7 -> 0.8, camel 0.83 -> 0.66, camel_archer 0.85 -> 0.68, equites 0.78 -> 0.79, elephant 0.37 -> 0.373, mounted_arquebusiers 0.72 -> 1.0,
rodeleros 0.65 -> 1.0; every key's luminance ratio within 5 %). Camel keys: the owner's primary there is cream (saturation 0.08), so the share measures the camel's tan, not the coat (before 1.59,
now 0.64 and 0.60). Still 12 triangles a man; no instance buffer change.

| key (mount, far share) | share ratio last tier / far, before -> after | luminance ratio, before -> after |
|---|---|---|
| atlatl (0, 0.242) | 0.91 -> 0.91 | 0.997 -> 0.998 |
| boarding_grenadiers (0, 0.380) | 0.76 -> 0.76 | 0.995 -> 0.997 |
| buccaneers (0, 0.150) | 0.81 -> 0.81 | 0.999 -> 0.999 |
| camel (2, 0.211) | 1.59 -> 0.64 | 1.002 -> 1.002 |
| camel_archer (2, 0.230) | 1.43 -> 0.60 | 1.003 -> 1.003 |
| canoe_raiders (0, 0.241) | 0.89 -> 0.89 | 0.997 -> 0.997 |
| colonial_militia (0, 0.183) | 0.70 -> 0.70 | 1.001 -> 1.001 |
| coureurs (0, 0.107) | 1.13 -> 1.14 | 0.999 -> 0.999 |
| cutlass (0, 0.395) | 0.73 -> 0.73 | 0.998 -> 0.998 |
| dragoons (1, 0.294) | 0.63 -> 0.83 | 0.998 -> 1.002 |
| elephant (3, 0.100) | 0.64 -> 1.19 | 0.999 -> 0.991 |
| equites (1, 0.234) | 0.87 -> 1.27 | 0.999 -> 0.991 |
| gastraphetes (0, 0.377) | 0.88 -> 0.88 | 1.000 -> 1.000 |
| grenadiers (0, 0.429) | 1.05 -> 1.05 | 0.994 -> 0.994 |
| holcan (0, 0.339) | 1.31 -> 1.31 | 1.002 -> 1.002 |
| hoplites (0, 0.405) | 1.56 -> 1.57 | 0.992 -> 0.993 |
| lancers (1, 0.248) | 0.81 -> 1.15 | 0.998 -> 0.983 |
| marines (0, 0.458) | 0.90 -> 0.90 | 0.996 -> 0.996 |
| maroons (0, 0.224) | 0.72 -> 0.72 | 0.998 -> 0.997 |
| mortar (0, 0.077) | 1.19 -> 1.19 | 0.978 -> 0.978 |
| mounted_arquebusiers (1, 0.224) | 0.76 -> 1.35 | 1.000 -> 0.997 |
| musketeers (0, 0.461) | 1.01 -> 1.01 | 0.996 -> 0.996 |
| native_bowmen (0, 0.242) | 0.91 -> 0.91 | 0.997 -> 0.997 |
| native_warriors (0, 0.489) | 0.76 -> 0.76 | 0.993 -> 0.993 |
| naval_gun (0, 0.076) | 1.18 -> 1.18 | 0.977 -> 0.977 |
| pistoleers (1, 0.297) | 0.61 -> 0.82 | 0.999 -> 0.994 |
| rodeleros (0, 0.302) | 0.49 -> 1.58 | 0.996 -> 0.981 |
| torch_raiders (0, 0.437) | 1.01 -> 1.01 | 0.999 -> 0.998 |
| triarii (0, 0.429) | 1.34 -> 1.34 | 0.995 -> 0.995 |
| w_pikemen (0, 0.249) | 1.57 -> 1.57 | 0.996 -> 0.996 |
| w_slingers (0, 0.217) | 0.84 -> 0.84 | 0.999 -> 0.999 |

**Overlay** (`overlay.gd`): `frame_redraw()` (called by `Battle._process` in place of `queue_redraw()`) redraws when the signature (sim tick, zoom, canvas transform, viewport, phase,
selection, pending orders count, match / hover / plate state, bake generation) changed or while something animates (previews, placing, box, occupy, hover, deployment, fires,
effects, free engines without 3D impacts, flashes and timers, a "lose!" glow, textures baking). The explicit `queue_redraw()` calls stay. Script time in `_draw`
(mean ms a frame, loaded machine, battle phase, running): town 1.15 / 0.93 / 0.92 every frame (zoom 0.2 / 0.6 / 1.7) -> 0.23 / 0 / 1.38; field 0.53 / 0.65 / 0.47 -> 0 / 0 / 0; paused 0 (before,
deployment phase paused: town 5.0 / 4.6 / 3.9, field 2.2 / 1.9 / 1.4 with the vector markers). `_process` 0.02-0.04 ms.
Draw calls: the markers (disc, rim, glyph, tier: about 10 primitives each) are baked textures (`UnitIcons.marker_tex`, 96 px, mipmapped; the overlay and the cards filter with
mipmaps) drawn grouped by texture: markers 304 -> 35 (town), 93 -> 8 (field); the cards use them and baked icons (`CardFace._icon`). Canvas calls at zoom 0.6: town 700 -> 449, field
(battle phase) 711 -> 375. Pictures (`~/.cache/sc_perf2b/hs/`): markers a little softer, standards and cards filtered with mipmaps, men's poses move with the clock.
**Left**: measured on 2026-11-27, see the next section, "The battle HUD's draw calls, measured (2026-11-27, view only)": the bar's "fixed ~190 calls" are the stale vector icons of seven buttons (182), and the unit cards are 124 calls in the town, not 270-310.

## The battle HUD's draw calls, measured (2026-11-27, view only)

Godot 4.7.2.stable, Compatibility renderer, window 1182 x 450 (phone layout), `tests/scene_prof.gd --battle --zooms=0.6 --quality=high`, canvas draw calls = `VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME` of the canvas type. Nothing in the look changed; the only code is probe flags and `CardFace.dbg_skip`.

**Totals** (calls; whole frame, HUD hidden, only the cards hidden):

| case | whole frame (as built) | whole, icon buttons redrawn once (`--fixicons`) | HUD hidden | cards hidden (redrawn state) | cards |
|---|---|---|---|---|---|
| town, 13 cards | 449 | 267 | 49 | 143 | 124 (139 with 3 selected: whole 353, cards hidden 214) |
| field, 8 cards | 366 | 184 | 18 | 108 | 76 |

**Frame time** (viewport CPU / GPU ms, mean of 300 frames, battle paused, two runs a cell, this desktop with other jobs running; noise between two runs at most 0.06 ms cpu and 0.07 ms gpu, so every difference below is beyond it):

| case | whole, as built | icons redrawn | HUD hidden |
|---|---|---|---|
| town | 1.62 / 0.96 and 1.56 / 0.89 | 1.08 / 0.52 and 1.10 / 0.53 | 0.60 / 0.46 and 0.61 / 0.47 |
| field | 1.02 / 0.73 and 0.99 / 0.71 | 0.65 / 0.44 and 0.64 / 0.44 | 0.28 / 0.40 and 0.28 / 0.40 |

Hiding the whole HUD saves about 1.0 ms cpu and 0.45 ms gpu in the town (0.7 / 0.3 in the field); redrawing seven buttons saves 0.5 / 0.4 of that (town), more than half the HUD's cost. These are desktop floors for the phone, not phone figures (a running battle, 600 frames after the start: 448 calls, 1.37 / 0.79 ms, the stale icons persist).

**Each part, hidden alone and shown alone** (`--calone=2 --fixicons`, town; shown alone = calls with every other HUD part hidden minus the 49 of the frame without the HUD; the field is the same shape: root 166, bar_band 5, stats button 4, top buttons 36, rule 1, chips row 40, cards panel 80). In the redrawn state hidden alone equals shown alone for every part and the parts add up (5 + 4 + 40 + 1 + 168 + 0 = 218): there is no cost from how parts sit between each other.

| part (town) | hidden alone | shown alone |
|---|---|---|
| HUD root (all) | 218 | 218 |
| bar_band (wood RuleBox panel) | 5 | 5 |
| top_left (stats button) | 4 | 4 |
| top-right bar, 9 buttons | 40 (4 to 5 each: Withdraw army, Units, Keys, Orders 5; Paths, map, Play, 1x, menu 4) | 40 |
| bar_rule | 1 | 1 |
| bottom VBox (chips row + cards panel) | 168 | 168 |
| ... chips row (group capsule 35 for 7 buttons, "Add" 5) | 40 | 40 |
| ... cards panel (13 card buttons) | 128 (cards 124 + panel 4) | 128 |
| @Control (drag reorder) | 0 | 0 |

**The stale icons** (the answer to "any hide of a HUD child removes ~190 calls"). In the as-built state every hide-and-show of a node that contains the seven icon buttons made the frame 182 calls cheaper for good: the HUD root (449 -> 267), the top bar HBox (449 -> 276), a single button (map: -72) all do it; a node that holds none (bar_band, overlay, the chips panel's other parts) changes nothing and gives its calls back (449 -> 444 -> 449). Per button, one `queue_redraw` each: Withdraw army -23, Units -26, Keys -20, Orders -18, map -72, menu -14, group Add -9 (sum 182; field the same, plus the deployment's Start battle -19 in the run that showed it). Cause: `Kit.set_icon` gives the button a `IconRaster.RasterIcon`; its `_draw` calls `IconRaster.draw_rid`, which until the atlas frame has rendered draws the vector icon (`UiIcons.draw_rid`: dozens of strokes, the "map" icon about 70 calls). The button is built and first drawn in one frame, the atlas renders at that frame's end, and nothing tells the button to redraw: the Control keeps its recorded commands. `queue_redraw()` on just those seven buttons gives 449 -> 267 (all 615 HUD nodes: the same 267; Labels, cards, other buttons: nothing).
Experiment `tests/hud_calls_stale_probe.gd` (five buttons with `Kit.set_icon`): frames 1 to 6 all 215 calls with the atlas ready from the first, three frames later still 215, then `queue_redraw` of the buttons one by one 161, 147, 121, 67, 13; five new buttons built after the atlas holds the icons: 13 calls the row of five. Not tested: whether a phone's touches, the hover of a desktop or a resize redraw them in play (any redraw of one fixes that button; the probe's running battle, 600 frames, did not).

**A card's calls by element** (13 town cards, none selected, 124 calls = 9.5 a card; `CardFace.dbg_skip` by key and its inverse `--cardonly`). A skip alone is not additive, because a primitive kind alone batches across cards: shown alone, each of these adds: bg +15 (13 rects, 2 more at the edges), marker +11, name +1 (one font size batches across all cards), role band +1, bars +1, ammo +1, count +1, role badge +59 (4.5 a card); their sum 90, together 124 (the alternation between kinds adds 34). Skipped one at a time (calls of the frame, 267 base): bg -13, marker +1, name +1, badge -58, role band +14, bars 0, ammo 0, count -12; all of them 143 (= cards hidden). Selected cards: the gold trim (`Kit.draw_trim`) 5 calls a card (three selected: -15); selecting three units adds 86 calls in all (15 trim, 71 ability chips and the overlay's own). Field (8 cards, 185 base): bg -9, marker -9, badge -22, name +5, ammo +7, count +3; 14 calls of the field cards are outside these keys.
Why (minimal scenes, `tests/hud_calls_batch_probe.gd`, N = 20 of the command in one Control, calls): rects of any colour 1; strings of one font and size 1; strings alternating two sizes 20; rect, string, rect, string 40 (all rects then all strings 2); texture rects of one texture, any modulate, 1; two textures alternating 20; rect and texture alternating 40; `draw_rect(filled=false)` 20 (one each); antialiased `draw_line` 1 (it batches); antialiased polyline 60 (3 each); non-AA polyline 20; antialiased arc 60; circle 20; colored polygon 20; StyleBoxFlat plain 20, rounded and bordered 20 (one each); one Control per rect 1, with `clip_contents` 20, with its own CanvasItemMaterial 20, with a different `modulate` or `self_modulate` 20, with a ColorRect child 1. A card is rect, texture, string, badge rect, badge rim (a rect outline: one call), badge glyph (`RoleBadge.draw_glyph`: AA arcs 3 each, circles 1 each, lines 1), band and bars (rects), two strings of 11 px between the 13 px name and the rects: a kind change nearly every command. `tests/hud_calls_cardseq_probe.gd` redraws that sequence for 13 cards with town-like roles: one Control per card 123 (the real 124), all 13 in one Control in the same order 123, one Control grouped by kind (rects, textures, rims, badge shapes, strings) 55, one card alone 11; with only line badges and one marker texture: 104 / 104 / 18 / 8. So the cards' cost is the command order and the primitives of the badge, not the number of cards or of Controls.

**The bar's other calls** (94 non-card calls in the town HUD). A plate is a `RuleBox` (game/rule_box.gd): its `_draw` adds a `StyleBoxFlat` fill, then two ring polylines (the inked double rule), then corner ticks on panels. `tests/hud_calls_plate_probe.gd`, N = 9: default-theme Button with text 18 (2 each), `BTheme.plate` Button with text 36 (4 each), without text 27 (3), Panel with RuleBox 27, with marks 36, wood band_box (bar_band) 5 for one, a StyleBoxFlat rounded and bordered 9 (1 each): the rule costs two calls over the plain box, and plate and text never merge.

**The three largest groups in the town (449 calls as built) and the most a cut could save**
1. The stale vector icons of seven bar buttons, 182 calls (41 %; the field the same 182 of 366): the cause above; a cut is one redraw of those buttons when the atlas is ready (`IconRaster` already counts `_ready`; a `RasterIcon` could `emit_changed`) and costs nothing in the look; at most 182 calls, about 0.5 ms cpu and 0.4 ms gpu on this desktop.
2. The unit cards, 124 calls (139 with three selected): each card makes ~9.5 calls because every kind change breaks the batch and the badge's outline, arcs and circles are one call each; drawing all cards in one item grouped by kind reaches 55 for the town's badges (18 with line badges only) in the probe scene: at most about 70 to 105 calls; a cheaper badge (a baked glyph) takes most of the rest.
3. The bar's plates and panels, 94 calls: each RuleBox plate is 3 calls where a StyleBoxFlat is 1; the rings as one baked or `StyleBoxFlat` border would take a plate to 2 with its text (18 buttons, the band and the card panel): about 40 to 45 calls, inferred from the plate probe (not built).
Not in the HUD: the overlay's 49 calls (markers 35, standards 12) are the rest of the 267.

**Open**: whether the stale icons persist on the phone (inferred from the probe's running battle only); the field's first reading was 399 once (a deployment Start battle button showing) against 366 in six runs; the probe's older `--cparts` still hides the HUD root first and so reports the as-built state's 182 once: run it with `--fixicons`. The stale icons are mended: the next section.


## The stale vector icons mended (as built, 2026-11-27)

The fault: IconRaster draws an icon as vectors (UiIcons.draw_rid) in the frame it is first asked for, because the atlas frame holding it has not rendered. A button built in that frame keeps those recorded commands in its canvas item until it redraws, and nothing redraws it, so seven bar buttons kept 182 draw calls of strokes for the whole battle.

The rule as built (game/campaign/icon_raster.gd): `draw_rid(rid, icon, rect, col, who = null)`. In the branch that draws vectors only because the key is not ready, when the key has a slot (a full atlas gives none) and `who` is not null, `who` is remembered in `_stale` (key -> instance id -> WeakRef), once per object and key. RasterIcon._draw, _draw_rect and _draw_rect_region pass `self`; `draw_icon(ci, ...)` passes `ci`. `_rendered()` marks the keys ready, then for each remembered object still alive: a Resource gets `emit_changed()` (a Button and a TextureRect redraw on their texture's `changed`), a CanvasItem gets `queue_redraw()`; the key's list is erased. `_forget()` clears the list. No loop: after the key is ready a draw comes from the atlas and remembers nothing, each object is told once, freed objects are skipped, and the list holds only keys whose atlas frame is in flight. `enabled` false, a size out of range or an empty icon: vectors, nothing remembered. The texture's `changed` was enough in Godot 4.7.2 (no fall-back design needed).

Measured (tests/scene_prof.gd --battle, 1182x450, zoom 0.6, high; frame times noisy on a shared machine):

| case | cv_draws before | before, --fixicons | after | after, --fixicons |
|---|---|---|---|---|
| town | 449 | 277 | 267 | 267 |
| field | 394 | 184 | 198 | 184 |

cpu_ms / gpu_ms: town 1.34/0.78, 1.14/0.66, 1.04/0.56, 1.29/0.64; field 1.01/0.77, 0.60/0.47, 0.73/0.52, 0.62/0.47. The field's 198 against 184 is not a stale icon: a one-off 14-call element of the field HUD (not identified for certain; by two listings it is the deployment's Start battle button, whose text shows in a listing taken at 198 and is empty in one taken after the drop) vanishes at a time-dependent frame with no redraw at all (idle runs: 198 for 2 to 9 measures, then 184; the same 14 'removed' by whichever button was redrawn at that moment, Units, menu or none). Logging every fallback, flush, rendered and notify showed all eight keys remembered and notified in frame 7, the menu icon drawn from the atlas afterwards, no _forget before frame 136. tests/hud_calls_stale_probe.gd: five buttons 215 calls on every frame before; 215 in frame 1 and 13 from frame 2 after.

Test: tests/icon_stale_test.gd (headless, drives the atlas frame by hand with _flush() and _rendered()): changed once, nothing remembered after ready, one redraw through draw_icon, nothing remembered for an icon first drawn ready, a freed object skipped, enabled false, _forget. With the notify commented out it fails three checks.

Two passes: the main session's per-button experiment on the merged tree (`--case=field --hudexp --hudexp7 --each`) showed the menu button's redraw removing 14 calls and sent the piece back; the idle runs above showed the drop comes without any redraw, and the patch stayed as it was. The same cache draws the campaign screen's icons, so the mend holds there too (multiselect_test, touch_view_test, army_pin_test, mini_map_test pass; no call count taken there).

Open: what exactly the 14 calls are that drop by themselves in the field HUD (not icons; the next HUD piece's first step); a direct draw_rid caller that holds only a RID cannot be told (none exists now); the next groups of the measure: the unit cards 124 calls, the bar's plates and panels 94.

## The unit cards' draw calls cut (as built, 2026-11-27)

The measure of the battle HUD (section above) found the unit cards the largest group left: 124 calls for the town's 13 cards, because every change of primitive kind breaks the renderer's batch and the role badge (a rect, a rect outline, then lines, arcs, circles) was 59 of them. View only; nothing under `sim/`, `campaign/` or `server/`.

**The rule as built.** (1) `IconRaster.draw_baked(ci, name, rect, col) -> bool` (game/campaign/icon_raster.gd). Names `"role:<glyph>"` are `RoleBadge.draw_glyph`'s glyphs, baked in a badge rect of the key's pixel size (centre the rect's centre, radius min(w, h) x 0.42, white) and drawn tinted. The pixel size and key follow `draw_rid` (`ceili(side x screen_scale() - 0.01)`, key `name@px`). Ready: one `canvas_item_add_texture_rect_region`, true. Not ready: the key is requested (the same slot and flush path), `ci` is remembered in `_stale` once exactly as `draw_icon` does and told by `_rendered()` (queue_redraw), false: the caller draws vectors this once. `enabled` false, a size under 4 or over `MAX_PX`: false, nothing asked or remembered. The bake is `IconRaster._bake(node, name, reg)`: a `role:` name calls `RoleBadge.draw_glyph` on the bake node; the script is `load()`ed lazily at the first bake (role_badge.gd preloads icon_raster.gd, so no cyclic preload). (2) game/role_badge.gd: `draw_badge` = `draw_tile` (fill and rim) + `draw_badge_glyph` (the atlas quad, else `draw_glyph`); `draw_glyph` stays (the fall-back, the bake). game/role_tile.gd and the other badge callers go through `draw_badge` and inherit it, as does the group row's role chips. (3) The rim: four filled rects, half a pixel either side of the edge (top and bottom over the full width with the corners, left and right between them): pixel-equal to `draw_rect(rect, col, false, 1.0)` (largest channel difference 1 in the card row's picture), and they batch with the fill.

**The card's draw order** (`CardFace._draw`; kind: R rect, O rect outline, T textured quad, S string, V vector shapes). Before: bg R; foreign frame O + tab R; owner band R; edge R; poison R; state glyphs T (or V) with a strike line; marker T; name S13 (narrow: number S13); adjective S10; badge fill R, rim O, glyph V (lines, arcs, circles); colour band R; bars R R; building bars R R R R; ammo S11; kind icon T (+ R or line); marks V; count S11 (or the suppression strings and plate); narrow strip R and car S; veteran badge; character and general marks T; group plate R R S10; trim or fight rim. After, on a wide card: bg R and the other rects as before; badge tile R x5 (fill and rim), colour band R, bars R R (`_line2_rects`); then state glyphs T; marker T; badge glyph T; name S13; adjective S10; the rest as before. So an ordinary card is R, T, T, S13, S11, S11 (about 5 batches) against about 9 calls. Why each move is safe: the tile, band and bars move in front of the state glyphs (y 3 to 14), the marker (a disc ending at x 24 against the tile's rim at x 25.5 on a wide card, the texture's edge pixels transparent), the name and the adjective (text above y 18 against y 18.5 and below), because no pair can overlap in any state; the badge glyph moves in front of the name for the same reason (glyph y 19 and below). Left where they were because they can overlap what they follow: the building bars (y 16 to 19, under the name's descenders), the character and general marks (the name's width is cut only by the state strip), the vet badge, the group plate, the trim. A narrow card's marker (13, 13, radius 10) does overlap the tile (y 19 to 23), so a narrow card keeps the old order (tile, glyph, band, bars after the name).

**Measured** (tests/scene_prof.gd --battle --zooms=0.6 --quality=high, 1182x450; canvas draw calls of a frame; cards = whole minus the frame with `--cardsoff`, whose remainder also drops a few calls because the group row's chips use role badges):

| case | as built whole / cards hidden / cards | after A (glyph, rim) | after A and B (grouping) |
|---|---|---|---|
| town, 13 cards | 267 / 143 / 124 | 224 / 134 / 90 | 192 / 127 / 65 (twice; with the snap 206 / 139 / 67; the third pass 193 and 127; the merged tree 200 and 127) |
| field, 8 cards | 189 / 117 / 72 | 148 / 92 / 56 | 132 / 92 / 40 (a second run 136 / 106) |

**Pictures** (`--hudshots`, the three selected units, zooms 0.3 and 1.0, card rows y 355 to 450 of the 1182x450 shot; pixels with a channel difference over 16): two shots before the change are identical in that band (0 pixels; the 3D view above it flickers, and at zoom 3.0 the band too). Before against after: 719 pixels in 37 clusters in the town, 712 in the field, largest difference 193, every cluster inside a badge glyph (at most 14 px across; the group row's chips' glyphs are bigger: two clusters 22 px wide); the rim: zero. Between the A-only and the A-and-B shots: 0 pixels at zoom 1.0 (a gold-orange under-fire edge that lit at zoom 0.3 in one shot is the scene's timing, not the cut). Crossing strokes of a dim glyph blend once in the baked form; the baked glyph is a little softer at the strokes' edges. Sheet: /home/ggiordano/.cache/sc_hudcards/cards_sheet.png (a selected, an ordinary and a second-row card, 6x, before above after). No routed or gone card is in the profiler's scene, no UI size L picture (scene_prof does not apply `--ui-size`).

**The field's 198 against 184** (step 0b, the stale icons' open note): by reading, not by a trace: the profiler's scene ends the deployment at its next step (`b.sim.dep_need = 0`, scene_prof.gd) and `HUD.set_deploy(text, btn, on)` then hides the panel and the button (text "" and btn ""); until then the deployment panel with its Start battle button is visible, afterwards `deploy_panel.visible` and `ready_button.visible` are false, so the 14 calls leave when the battle's first update after the deployment ends runs, at a frame that depends on timing; nothing redraws. In play the same happens when the last player is ready: the panel hides, nothing is lost that a player sees. Not a fault.

**Test**: tests/role_badge_bake_test.gd (headless, drives the atlas by hand): every glyph of `UT.ROLES` gets a slot and turns ready and draws one quad; a badge drawn before ready is remembered once, redrawn exactly once, nothing after; disabled asks nothing; a badge past `MAX_PX` or under 4 px asks nothing. With the key never requested, the slot, ready and quad checks of every glyph and the remembered-once checks fail.

**The snap (second pass).** The first baked quad was drawn where the badge rect happened to lie: a town card's badge at device top-left x 39.4, y 382.5, 15.76 px wide against the baked 16 (UI scale 1.125), so the linear filter spread each thin bar over two rows and the glyph was dimmer than the vector form (the main session's look at the first sheet: the three bars of Pike and Musket grey and thin; largest channel difference 193). `IconRaster.draw_baked` now places the quad at `round(device centre - px / 2)` with a size of exactly px device pixels (`IconRaster.snap_dst(ci, rect, px)`; the role source only, `draw_rid` is untouched; a Transform2D is a value, nothing is allocated). The glyph may sit up to half a device pixel off the tile's centre. Measured on the town shot, the tile's inside, after against vector: box mean 1.018 (Pike 4), 1.007 (Lancers 1), 1.007 (Musket 8), against 0.929, 0.977, 0.964 unsnapped; Pike's bars peak 246 and 222 against the vector's 246 and 246 (the least bar 90 percent), 215 and 222 unsnapped; pixels over 16 against the vector form 667 (719 unsnapped), all inside badge glyphs. Sheet: /home/ggiordano/.cache/sc_hudcards/cards_sheet2.png (the bars bright and crisp again).

**A moved card (third pass).** The snap is computed when an item draws, and a canvas item is not redrawn when only its transform changes (a card re-flowed by the HFlowContainer, a card dropped elsewhere by the drag reorder, a scrolled list of tiles), so the glyph could go soft again until the item next redrew. `CardFace` (game/hud.gd) and `RoleTile` (game/role_tile.gd: the unit book, the unit entry, the controls legend, the HUD's group row) call `set_notify_transform(true)` when built and `queue_redraw()` on `NOTIFICATION_TRANSFORM_CHANGED`. A probe (Godot 4.7.2, headless): the notification arrives once per change for a parent's position change and for a flow container's re-sort, but only while the item's global transform has been read since the last change; `draw_baked` reads it on every draw, so an item with a baked badge always qualifies and an item without one (a card with no role, a badge still in vectors) is never redrawn by this. The root's content scale factor does not send it; a UI size change rebuilds the HUD anyway. An item that a container itself moves redraws once from its own position change and once more a frame later from the notification: bounded, not a storm; an item that does not move never redraws because of this (10 idle frames, no draw).

**The run-to-run wobble.** After the change the count with the cards hidden read 127 to 143 from run to run. Not a badge left as vectors: a tally of each badge-drawing object's last draw over three runs gave 18 of 18 from the atlas every time. A step of 7 to 14 calls moves the whole frame and the cards-hidden frame together (206 / 139, 192 / 127; the merged tree 200 and 127 in two separate runs), and it was there before this piece (277 against 267 in the stale icons' table). Not identified.

**Open**: one painter for all cards (cross-card batching), the ability chips (71 calls with three selected), the selected trim (5 a card), the bar's plates (94); a narrow card still draws in the old order; the bake's 1 px minimum stroke is a physical pixel (at a screen scale above 1 a badge under 12 px has a thinner stroke than the vector form); no phone measure; the 7 to 14 call wobble of the town's HUD from run to run; a window resize and the canvas stretch do not send the transform notification (not looked at beyond the UI size rebuild); no picture of a moved card on screen (the test checks the redraw and the snapped rect).

## Stage C: the flat views are gone (2026-11-26)

The owner: "delete them". The Top and Oblique battle views, which stage B (2026-11-09) left behind a hidden developer switch, are deleted; view and tests only, nothing under `sim/` or `campaign/`, the rules hash does not move.

- **The switch.** `BoardView.oblique` and `BoardView.v3d` no longer exist (both were true in the 3D view); `force`, `pref`, `web_top` and the flat half of every transform (`to_board`, `to_world`, `dir_board`, `board_field`, `world_rect`, `near_px`, `lift_node`) are removed, so the board transform is the 3D one. `--battle-view=top|oblique` and the web's `?battle-view=top|oblique` are ignored with one log line (`BoardView._flat_asked`); a saved `[video] battle_view` was already ignored.
- **Deleted code.** The branches that ran only when the view was flat or oblique-in-2D in `game/overlay.gd` (the wagon sprites, the flat siege gear), `battle.gd` (the occluder, the depth of field, the flat marker pick, the wall fade), `battlekit.gd` (the flat instance draw path, the Low path `_LowDraw`, the kit shadow layer, the fence draw), `soldier_layer.gd`, `weather_layer.gd` (the fog's flat distance), `city_draw.gd`, `terrain_layer.gd`, `tree_layer.gd` and others, plus the helpers that only they called.
- **Deleted files.** `game/battlekit_shadow.gd`, `kit_shadow_ob.gdshader`, `kit_occluder.gd`, `ground_depth.gdshader`, `battle_dof.gd`, `battlekit_strip.gdshader`, `board_ground_mul.gdshader`, `fx_add_lift.gdshader`, `board_lift.gdshader`; the tests `oblique_pack_test`, `oblique_sheets_test`, `city_read_test`, `soldier_facing_test`, `oblique_sets_shot`, `oblique_siege_shot`, `rome_audit_shot`; webcheck's `-oblique` check. `battle_screen_test` is the 3D pass alone (the `--all-views` passes and the flat-only checks are gone), `hud_fit_test` and `equip_pick_test` likewise.
- **Kept, though it looks flat.** The 2D overlay and HUD over the 3D view (the board transform), the baked maps the 3D terrain reads (`terrain_layer.gd`), the kit sheets the 3D cards and meshes read (`assets/sprites_ob`, `assets/battlekit_ob`: the 3D men's cards and the kit rows come from them), the soldier layer as the data feeder of the 3D view (its CPU-fed buffer, `?soldiers=cpu`), the last-seen ghosts, `game/oblique_pack.gd` (the probe whether the sheets are present).
- **Left for a later pass** (not proved dead, or intertwined with the feeder): the soldier layer's 2D MultiMesh layers and the flat soldier, base and projectile shaders it still builds (hidden in 3D), the 2D precipitation rect of `weather_layer.gd` (`precip_on` is always false), `tools/sprites` and `tools/battlekit` build scripts for the flat sheets.


## A land battle's water takes the palette of its region (as built, 2026-11-27)

Under "How the place is chosen" above: a land battle gets its region the same way as a sea battle's palette. `CBattle.build` writes the pending battle's region index into the scenario as the int key `"region"`, `Battle` gives it to `TerrainLayer.region`, and `TerrainLayer.water_for` passes the region's key and area to `WaterLook.choose`. A battle without the key (a custom battle, the tutorial, a test scenario) uses the ground-palette fallback as before. The sim ignores the key.

## The ground canvas redraw (as built, 2026-11-27, view only)

The ground canvas (a SubViewport of about 2,800 x 2,800 px, up to 4,096 x 4,096, holding roads, yards and rubble) is redrawn when the sim's rubble count changes. `View3D._ground_canvas_refresh` throttles it: the first change after a quiet time redraws at once, later changes are held until `GC_HOLD_MS` = 2000 ms of wall-clock time after the last redraw (`Time.get_ticks_msec()`, view code), and one redraw then shows all of them. A rebind to the co-op session's sim redraws at once. What is drawn does not change.

## The animation set on a flat field (as built, 2026-11-27)

The fault. `BoardView.begin` builds the fine lift field (`_build_fine`) only when `sim.ter_on != 0`. A scenario with no terrain, or terrain kind flat, has `ter_on == 0` (`_setup_terrain`: "none or kind flat: ter_on stays 0"), so `BoardView.fine` stays false: right for the lift, a flat field needs no height field. But `View3D._build_men` took `var grid := not BoardView.fine` and asked `SpriteOb.want_anim(not grid, Quality.is_low())`, so on a flat field the set was not wanted (`SpriteOb.disable_anim()`, `ANIM_SET off pages=0`) and the men showed none of its poses; `_anim_fetched` (the web's second download) had the same test in another form (the men's shader in `[MEN_SHADER, MEN_SHADER_ANIM]`). Measured 2026-11-27 with tests/spot_probe.gd's field `fwall30` (terrain kind `K_FLAT`) under `--soldiers=gpu --quality=high`: `Quality.is_low()` false, `SoldierLayer.forced_path()` "gpu", `BoardView.vtf_off` false, `sim.ter_on` 0, `BoardView.fine` false, `ANIM_SET off pages=0`, `V3D_PROBE ... path=v3d-cpu`; the window tests on rolling fields with the same flags gave `path=v3d-gpu`, `ANIM_SET on pages=2`. In play, the telemetry's `battle_view` rows hold 2 campaign battles (2026-11-23; 1048 and 718 men, figures on, quality high) drawn with `v3d_path` "cpu": flat campaign fields at High without the set.

The rule as built. The set is wanted where the device's texture path is allowed, not where the fine field happens to be in use: `SpriteOb.want_anim(not BoardView.vtf_off, Quality.is_low())` in `_build_men` and in `_anim_fetched`. A flat field still draws its men with the grid shaders (`MEN_SHADER_CPU_ANIM` when the set is on); the set is off at Low and on the compatible path (forced with `--soldiers=cpu`, saved as the preference, or fallen back at run time: `_use_compatible` still calls `_anim_drop`); `--anim-pilot=` forces either. `want_anim`'s behaviour did not change, only the comments near it.

The test. tests/anim_pilot_test.gd (window) gains three configurations on a field of terrain kind flat: "flat" (texture path asked at High), "flat_cpu" (compatible path forced) and "flat_cpu_on" (compatible path, set forced on). Checks: the premise (`sim.ter_on` 0, `BoardView.fine` false); the set on and the men's shader `MEN_SHADER_CPU_ANIM` (`path_name()` "cpu"); the flat field's picks equal those of the same field with the set forced on, state by state; the compatible path keeps the set off (today's frames); at Low `want_anim` says no. With `not grid` put back the new checks fail (the flat "the set off" line and every `_expect_on` check of the flat field). The Low check asks the rule directly: the test's launch fixes the setting at High.

Every other reader of the fine / grid distinction (report, not changed): game/view3d.gd 266 (the board mesh from the fine field or the coarse grid), 501 (the men's shader), 509 (the base shader), 535 (the props' shader), 615 (the kits' shader) and game/board_view.gd 430 (`draped and fine and steps`): lift sources, left. game/view3d.gd 518: `if not grid and not Quality.is_low() and sl.viewer_side >= 0 ...` builds the viewer's ghost pass (own units seen through cover): a feature gate, so on a flat field at High the ghost pass is not built although the texture path is allowed (it reads no height in a way that needs the fine field). Decided 2026-11-27: a flat field is to take the texture path too (a flat fine field), so the ghost pass and anything else that needs the fine field work there: briefed as the next piece.

Open: the ghost gate above; the figures' poses at Graphics Low and on the compatible path.

## A flat field takes the texture path (as built, 2026-11-27)
Step 0, printed (headless, `--soldiers=gpu --quality=high`, the probe's flat field fwall30 against the same scenario with terrain kind rolling): flat, before the change: `ter_on=0 ter_nx=76 ter_ny=76 ter_h.size=5776 fine=false fine_nx=2 fine_ny=2 vtf_off=false field=300x300`; rolling: `ter_on=1 ter_nx=76 ter_ny=76 ter_h.size=5776 fine=true fine_nx=151 fine_ny=151 vtf_off=false`. Case A: the sim gives a flat field its height grid (all zero) too, so `_build_fine` works as it is. The rule as built: in `BoardView.begin`, an `elif` after `if sim.ter_on != 0:` calls `_build_fine(sim, k_lift)` when the grid is there (nx, ny > 1 and ter_h.size() == nx * ny); every early return of `_build_fine` (--lift-grid, Graphics Low, the compatible path forced or saved) still applies. The lift is 0 everywhere (base_m 0, heights 0), and `steps` is false for a field with ter_on 0 (all-zero heights would otherwise be pushed onto a band's ramp: a fraction of a band of lift). Result on the flat field after: `fine=true fine_nx=151 fine_ny=151`.
Who reads the fine field: View3D (the board mesh sampling fine_l / fine_nx / fine_cell_px, `grid := not BoardView.fine` for the men's shader pick, the ghost gate, the kit shader pick), the terrain shaders of the 3D layers via BoardView's materials; TerrainNodes is read by BoardView._build_fine and terrain_layer (which exists only with terrain). No change was needed in either.
Tests: tests/anim_pilot_test.gd (window): "flat" now states ter_on 0, fine true, the men on MEN_SHADER_ANIM, set on, picks equal the forced-on set's; "flat_cpu" fine false (after _use_compatible), set off; "flat_cpu_on" as before; PASS. tests/ghost_fringe_test.gd gains `_flat_field`: on a flat field the view has ghost_mmi with one of the two ghost shaders, with `_use_compatible()` none (a node check; the picture check needs the skirmish's cover); PASS. With the change broken on purpose (the elif disabled): ghost_fringe_test fails "flat field: ter_on 0, the fine field built (fine false)" and "the view has a ghost pass on the texture path"; anim_pilot_test fails the flat premise line and "gpu: path cpu" (the set's configurations on the compatible shader).
Pictures: tests/kneel_shots.gd (flat fwall30, --soldiers=gpu --quality=high) now prints `ANIM_SET on pages=2`, `V3D_PROBE drawn=71 men=30 path=v3d-gpu`; ground, rocks and bases look as on the grid path, nothing sunk or floating, the kneel in the right column's rows 2 and 3. The script now creates its --out directory.
Side question and the script's exact ticks: the dark ovals at the muzzles are the 3D view's missiles (the musket balls just after leaving, projectiles3d.gdshader on View3D.pr_mmi), not the flash or the smoke: in a RUNNING battle (tests/kneel_shots.gd --live=1, no pause, no hand-stepping, a picture 3 frames after the centre man's second shot, tick 390) two black ovals with a pale rim stand above the men who have just fired, beside the flash's yellow glow (`KSHOT muzzle flash 4: 0.5 m from the man, fa 0.972`); with `--nomissiles=1` (pr_mmi hidden for one more frame of the same scene) they are gone and the glow and the smoke remain. The flash (fx_flash3d, blend_add) cannot darken and the smoke tiles' centre colours are light (0.91 to 1.0), so neither can be the dark disc. It is a fault a player sees: the ball is drawn as a large dark ellipse at the muzzle. The pictures are at zoom 7, closer than play allows (ZOOM_MAX 4.0 in game/battle.gd): at the closest play zoom the disc is four sevenths of that size, still about half a head tall. Not fixed here. kneel_shots.gd now steps to the next multiple of 20 ticks after the unit stops and releases fire there; two runs print equal KSHOT lines (stop at 203, shots at 289 and 469), and the texture path (--soldiers=gpu) and the compatible path with the set forced (--soldiers=cpu --anim-pilot=1) print equal counts row by row (fired within 8 ticks 0, 6, 0, 9, 13; flashes_made 7, 7, 7, 16, 16; live flashes 0 in every hand-stepped row; smoke sprites 21, 21, 21, 48, 48). Row 5_after_volley (3 ticks after the second shot) shows smoke on both paths and no flash (the overlay ages flashes by wall time, so a hand-stepped scene has none left: the earlier difference between two sheets was the shot ticks shifting by one with frame timing, and ovals appearing when a ball was in flight at the captured tick).
Open: a picture check of the ghost on a flat field. The missile discs drawn dark and large at the muzzle are mended: the next section.

## A musket ball stays a fleck at close zoom (as built, 2026-11-27)

The fault (found beside the flat field's ghost pass, the section above): in `game/projectiles3d.gdshaderinc` (the 3D missiles' shader body, shared by `projectiles3d.gdshader` and `projectiles3d_cpu.gdshader`) missile kind 5 (muskets, pistols, arquebuses) is a card of 3.0 m by 0.3 m along the flight, a pale streak with a dark ball at its head (0.6 by 0.3 m). The exaggeration is wanted from afar (a fleck at zoom 1) but it grows with the zoom. Measured in `tests/kneel_shots.gd --live=1` (1280x720, `--soldiers=gpu --quality=high`, the dark core under 60 in every channel): 10 x 21 px at zoom 4 (the closest play zoom, `ZOOM_MAX`), 5 x 10 at zoom 2, 2 to 3 x 5 at zoom 1: at the closest zoom a black oval about half a man's head wide above the muskets of men who have just fired. View only; nothing under `sim/`, `campaign/` or `server/`.

**The rule as built.** The missiles' material has a uniform `m_per_px`: metres of the camera's plane per logical screen pixel. `View3D._ball_scale()` sets it to `cam_size / get_viewport().get_visible_rect().size.y` when `pr_mat` is built and in `sync_camera()` after the camera's size is set; the height is the viewport's logical one, not the 3D target's (the render scale is `Viewport.scaling_3d_scale`, which does not change the visible rect): the cap is about what the player sees. In the vertex stage kind 5 takes `w = min(0.3, BALL_CAP_PX * m_per_px)` as the card's width (`BALL_CAP_PX = 4.0`) and passes `3.0 / w` to the fragment stage in a new varying `v_ball` (10.0 at the uncapped width, the constant it replaces there), so the ball keeps its 2 : 1 shape and the streak its 3.0 m. Under the cap (about zoom 1.3 and farther out) nothing changes. No other kind's code path changed; the 2D missile shaders are untouched. One more varying; `shader_budget_test` passes.

**Sizes after** (the dark core; the card itself is 4 px wide and about 8 long, its edge is soft): zoom 4: 4 x 6 (a second ball 3 x 6); zoom 2: 3 x 7; zoom 1: 2 to 3 x 5 as before; the compatible path at zoom 4 (`projectiles3d_cpu`, the same include): 3 x 6. The muzzle flash's glow and the smoke are untouched. Sheet, looked at by the main session: /home/ggiordano/.cache/sc_missile/ball_sheet.png (zoom 4 above, zoom 1 below, before left, after right, enlarged four times: the oval is a small dark fleck with a thin pale streak; at zoom 1 the two sides are alike).

**The other kinds at the closest zoom** (zoom 4, about 40 logical px a metre; by arithmetic from the shader's size table, the kinds from `SoldierLayer._pr_flag_of`; none changed, for the owner to judge):

| kind | weapons | card (m) | at zoom 4 (px) |
|---|---|---|---|
| 0 | arcing missiles: arrows | 0.9 x 0.12 | 36 x 5 |
| 1 | flat missiles: javelins, darts | 1.6 x 0.16 | 64 x 6 |
| 2 | bolt engines (ballistae) | 2.0 x 0.24 | 80 x 10 |
| 3 | stone and shot engines | 0.9 x 0.9, a disc | 36 x 36 |
| 4 | sling stones and bullets | 0.45 x 0.3 | 18 x 12 |

**Test**: `tests/v3d_test.gd` (headless) checks, at zooms 0.3, 1 and 3, that `pr_mat`'s `m_per_px` is not the default and equals the camera's size over the viewport's height (0.333, 0.1, 0.0333 at 1024 px).

**Open**: the 4 px is a taste value. The sling bullet and the engines' shot have been pictured since: the next paragraph.

**Sling bullets and the engines' shot from close (pictures, 2026-11-27).** tests/missile_shots.gd (usage: `godot --path . --resolution 1280x720 -s tests/missile_shots.gd -- --out=DIR --shooter=<unit key> --zoom=Z --f=0.05,0.10 [--lead=] [--nomissiles via the second file] --soldiers=gpu --quality=high`) puts one unit of the shooter and an enemy unit 120 m off on a flat field, steps the sim by hand until one of the shooter's missiles is in the flight fraction asked for (a lobbed shot's arc is a fifth of the range, so --f=0.03,0.07 for it, or it is off the top of the frame), puts the camera on the missile's ground point and saves DIR/m_<shooter>_z<zoom>.png and the same frame with View3D.pr_mmi hidden (`..._nomissiles.png`); it prints `MSHOT <shooter> zoom=<z> missiles_in_air=<n> kind=<k>`. The size is the largest connected set of pixels that differ by more than 40 between the two files, along and across its main axis. Measured (width x length, px): slinger (kind 4) zoom 4 14 x 21 before, 5 x 7 after the cap, zoom 1 3 x 5 and 4 x 5 (under the cap, unchanged); stone throwers (onager, kind 3) zoom 4 41 x 41, zoom 1 10 x 11; mortars (West, kind 3) 41 x 42 and 10 x 10; culverins (direct fire, m_kind 1, drawn as kind 2, the bolt card) zoom 1 3 x 25, zoom 4 not framed. The kind follows _pr_flag_of: m_kind 2 (lobbed) is kind 3, m_kind 1 (direct) kind 2. Capped: kind 4 only, by the ball's rule (w = min(0.3, BALL_CAP_PX * m_per_px), the card vec2(1.5 * w, w); its fragment stage has no constant that depends on the card's size, so no varying was added); the compatible path (projectiles3d_cpu, same include) shows 5 x 7 at zoom 4 too. Sheets, looked at by the main session (/home/ggiordano/.cache/sc_missile2/missile_sheet_before.png and missile_sheet_after.png, enlarged four times): the sling bullet was a grey egg with a dark rim and is a small grey fleck now; the engines' shot is a flat grey disc with a dark rim, a boulder about 0.6 of a man's height from close and a dot of 10 px at zoom 1; the culverin's shot is a thin grey pin with a dark head. Left for the owner: the size of the engines' disc from close. Found, a piece of its own: the direct guns of the West (class artillery, `m_kind` 1) draw the ballista's bolt, not a ball.

**A gun's shot is a ball (as built, 2026-11-27).** _pr_flag_of gave every direct-fire artillery piece the bolt (kind 2), written for Rome's engines, so the West's culverin shot a ballista's bolt (3 x 25 px at zoom 1). Now an artillery piece with m_kind 1 and m_speed >= 10240 (200 m/s) is kind 6; the data splits cleanly: bolt, tower_bolt 5632, scorpions 5120 (kind 2); stone, tower_stone 2867, mortar 3072 (kind 3, lobbed); light_gun 25600, field_gun 30720, fort_gun 28672, heavy_gun 32768, naval_gun 30720, ship_guns 30720 (kind 6). Kind 6 in game/projectiles3d.gdshaderinc: card vec2(4.0, w6), w6 = min(0.5, SHOT_CAP_PX * m_per_px), SHOT_CAP_PX = 8; v_ball = 8 / w6 (the fragment stage's ball is length(vec2((0.9 - uv.x) * v_ball, dy)), so twice the length over the width makes the head round, where kind 5's 3 / w is a 2 : 1 oval); the tint is kind 5's pale streak and dark ball; hk, the arc's height as a fraction of the range, is 0.01 as for kind 5 (a flat flight). The flag's bit 4 (fire) cannot come with it: the guns have m_ak -1 and the fire ammunition belongs to bows and engines; were it set, the orange tint of kinds 3 and up would apply as it does to kind 5. The 2D missile shaders (game/projectiles.gdshaderinc, used by SoldierLayer's PR_SHADER_OB) draw kind 6 as kind 5 (one line at the top of place()). Measured, tests/missile_shots.gd at 1280x720, --soldiers=gpu --quality=high, culverin 120 m off: before the bolt, head 19 x 12 px at zoom 4 and 5 x 3 at zoom 1; after the solid ball 7 x 7 at zoom 4 (the streak 140 px) and 5 x 4 at zoom 1 (the streak 36 px), the same on the compatible path; the bolt engine unchanged (19 x 13 and 4 x 3). tests/missile_kind_test.gd (headless, 10 units): field_gun, light_gun, heavy_gun 6, mortar and stone 3, bolt and scorpions 2, musketeers 5, slinger 4, archer 0; with the new line disabled the three guns fail. tests/missile_shots.gd frames a fast shot: the first tick with the shot at the fraction fmin or more is taken, and --lead=-0.8 puts the camera where the view draws it. The four 2D missile shaders were compiled in a window by the main session after the change (no error line, their uniforms listed); no picture of the 2D layer was taken. Open: the bolt engines' bolt is a grey bar about 10 px thick at zoom 4 (not capped); the 8 px is a taste value.
