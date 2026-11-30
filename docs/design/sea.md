# Sea (the Caribbean pack, sea battles)

Moved verbatim from `docs/DESIGN.md` on 2026-10-22 (the docs split; index in `docs/DESIGN.md` and `docs/design/README.md`). Design sections first, then the "as built" sections in date order.

### The Caribbean pack: ships, pirates, cover, asymmetry (agreed 2026-10-14)

The West pack's first setting is the Caribbean and Gulf, 1650 (slice 1 as
built: STATUS "The West pack, slice 1"). The user's decisions on
2026-10-14: sea battles are **real time with the wind**; pirates are
**raiders with havens**; armies cross the sea by **embarking on fleets**.
Battle balance waits until ships, cover and asymmetry are in.

**Fleets (campaign, West pack only; Rome keeps its sea lanes).** Ship
rows are data (pack "west"): sloop (fast, few guns, carries 1 unit),
brigantine, frigate (carries 3), galleon (slow, heavy, a treasure hold,
carries 6), ship of the line (England / Dutch top tier), and piraguas /
war canoes (Miskito, Itza: coastal water only, fast; carry 3, 4 and 6 since
2026-11-02, see "Native vessels carry more"). A fleet is
a campaign piece on sea cells with the overworld's continuous movement.
Its reach per turn depends on the heading against the map's baked wind
(`relief_west` WIND: the trade winds from the east), so running west is
quick and beating east is slow; integers only, from the grid's sea cells.
An army boards a fleet in port or on a coast cell beside it, up to the
fleet's capacity, moves at the fleet's pace and lands on any coast cell
(a landing takes the rest of the turn). Enemy fleets in reach intercept;
transports in a lost sea battle are sunk or captured with the men on
board. Ports build and repair ships (a shipyard chain); a long time at sea
costs a little crew (scurvy).

**Trade and the treasure fleet.** Each port's trade income travels by
sea: an enemy fleet blockading a port (on its approach cells) cuts it and
takes a share as plunder. Every few turns Spain's flota gathers galleons
at Veracruz and Portobelo, meets at Havana and sails off the map east;
whatever arrives pays a large sum, and whatever is intercepted is the
richest prize on the map.

**Pirates (the Brethren of the Coast).** Income is mostly plunder:
intercepted trade, blockade shares, the flota, and **sacking** coastal
towns (a landing and a battle; a won sack takes gold and wrecks buildings
without occupying). They hold a few **havens** (Port-de-Paix for Tortuga)
where crews recruit cheaply. A pirate faction is not eliminated while it
has a ship. **Infamy** rises with every sack and prize: more recruits
flock in, and the nations hunt them harder. **Letters of marque**: a
nation can hire them by treaty (privateering), so they leave that nation
alone and plunder its enemies at a bonus. AI pirates prefer weak, rich
targets.

**Sea battles (real time).** Ships are sim pieces with fixed-point
positions and headings that sail by the battle's wind (from the campaign
wind at the spot), with points of sail, tacking and stays. They fire
broadsides from their sides at range (round shot for the hull, chain for
the rigging, grape for the crew), take hull / rig / crew damage, and
grapple to board; a boarding becomes a deck melee in the existing soldier
sim. Forts and shore batteries fire on ships; ships can bombard shore
units in coastal land battles. Auto-resolve stays available and is fitted
to the real-time results.

**Cover (battle, slice 2b).** A unit trait `cover` (natives, buccaneers,
frontier militia, skirmishers): in woods, rocks, walls, fields and
buildings those men go to ground behind what is there and take far fewer
hits (missiles and guns), and they fire from cover. Line infantry (Spain's
tercios, English and Dutch foot) do not take cover: they stand in
formation, and their strengths are volley discipline, morale and pike
protection. Since 2026-11-28 musketeers take cover in a town firefight and form a line across the street when charged, and archers and atlatl men take cover and fall back in a town (battle_sim.md "Shot takes cover in a town firefight", "Shot forms across the street when charged", "Loose shot in a town"; the open field and woods are as written here) (corrected 2026-11-30 to match the data). Line of sight: woods, rocks and buildings block sight and
shots, so ambush works.

**Asymmetry (to design per faction).** Spain: rich, forts, tercios, the
flota, slow galleons. England and the Dutch: navies, trade, ships of the
line, strong guns. France: buccaneers, privateers, a letter of marque with the
Brethren and a war with New Spain from turn 1. The Brethren: the pirate loop above. Itza: jungle, cover,
ambush, a lake fortress, war canoes, piraguas, fire canoes and the Great canoe. Miskito: canoe raids, English
muskets by trade, allied to England from turn 1, friends of pirates. (corrected 2026-11-30 to match the data).

### Sea battles (as built, N3a, 2026-10-14)

The "Sea battles (real time)" paragraph above, first playable version
(campaign hand-off: CAMPAIGN.md "Sea battles fought (N3a)"). Rule of cool on
real seamanship: ships sail by the wind, beat to windward in tacks, fight
with broadsides and boarders, strike their colours; speeds are about twice
a real ship's and ranges compressed so a frigate duel decides in a few
minutes.

- **A sibling sim, not a mode of BattleSim** (`sim/sea_sim.gd`, types
  `sim/sea_types.gd`): a sea battle has a handful of ships and no soldiers,
  so it shares none of BattleSim's per-man arrays, maps, engines or AI;
  apart, every land battle stays byte-identical (Rome goldens untouched).
  It keeps the same discipline and the interface the lockstep layer uses
  (`sim/lockstep.gd` picks it for a scenario with `"sea": 1`): integers and
  `FixedMath` (1 m = 1024, angles 0..1023), its own xorshift RNG, ship-index
  order, orders queued by (tick, player, seq), `state_hash()` over every
  state array, `snapshot()` / `restore()` of every script variable (the land
  grid rebuilt by `setup`), `result()`; a tick is 0.1 s.
- **Ships** (rows by the campaign keys: sloop, brigantine, frigate,
  galleon, ship of the line, war canoe): length and beam, top speed (sloop
  9.5 m/s ... galleon 6.0; canoes 9.8 rowed), rate of turn (sloop 9 deg/s
  ... galleon 3.4, slower without way), the no-go angle off the wind (sloop
  42 deg, brigantine 50, frigate 62, ship of the line 66, galleon 70; canoes
  none), the speed % needed to tack, guns a broadside (4 / 7 / 15 / 20 / 35
  / 1), shot weight, range (220-300 m; chain 80 %, grape 40 %), hull, crew,
  rigging, reload (10-17 s with a full gun crew), draught (deep ships run
  aground on shoals), boarding quality. State per ship: position, heading
  (x16), speed, sail (stop / battle 75 % / full), hull, crew, rig, troops
  aboard, gunnery and boarding quality, morale, mode (hold course, sail to a
  point, engage, board, flee, hold a heading), each broadside's loaded shot
  and reload, grapple, fire, captor.
- **Wind** from the scenario's bearing and strength; every 30 s it shifts a
  few degrees (seeded, within 35 deg of the start). **Points of sail**: no
  drive in the no-go zone, 45-80 % close-hauled, best (100 %) from the beam
  to the broad reach, 82 % dead before it; leeway pushes everything
  downwind. **Navigator** (every ship, any mode): straight to the goal when
  it can lie the course, else close-hauled on its tack to the layline then
  the other tack (the view draws exactly these legs); it turns through the
  wind when it has the way (tacking), else wears round; caught in irons
  without way the bow falls off; probes ahead turn it from land, shoals (deep
  ships) and the field's edge.
- **Broadsides**: a side (port / starboard, a 42 deg arc either side of the
  beam) fires all its working guns (fewer as the hull goes) when loaded and
  an enemy bears in range of its shot, the ordered target first, else (fire
  at will) the nearest, never through a friend. Each gun hits at 88 % x
  target size x (1 - 0.7 x range / max range) x gunnery quality. Round shot:
  hull, splinters among the crew, a little rigging, 0.5 % a hit to start a
  fire; chain: rigging (speed); grape: crew. Raking (from within 32 deg of
  her bow or stern) kills 2.5 x. Reload slows with too few men at the guns
  (4 a gun, both sides). A fire burns the hull until the crew puts it out (14
  % a second at full crew); each second 1.5 % (3 % after 30 s) the magazine
  goes: she blows up, her neighbours within 70 m are holed, lose men and
  catch fire. Hull 0: she sinks.
- **Boarding**: ordered (or the AI) to board, a ship sails alongside,
  matching speed; within (lengths x 0.4 + 8) m at under 3.5 m/s relative
  speed she grapples, both stop and drift together; each second the
  boarders (crew x boarding quality + troops x 1.2) and defenders (the same,
  x 125 % on their own deck) lose 5-8 % of the other's strength; the
  defenders are taken under 40 % of the boarders, the boarders thrown back
  under 50 % of the defenders or after 60 s. The prize gets a prize crew
  (an eighth of the captor's, at most 40). A struck ship laid alongside is
  taken at once. **N3b hook**: scenario `"deck": 1` stops the sim resolving
  a grapple; `deck_request()` lists the grappled pairs (ships, sides, crews,
  troops, qualities: the data a deck melee in BattleSim needs) and the
  order `O_DECK` (boarder, target, won, crews left) applies the melee's
  result, through the lockstep like any order.
- **Morale and the end**: hits lower morale by the share of hull and men
  lost (raking more), a ship struck, sunk or taken nearby by 8-12; quiet time
  restores it. A ship strikes at 0, or with under 18 % of her crew (or 12 %
  hull and a wrecked rig) with an enemy within 400 m; struck, she stops and
  is out of the fight. A side with no ship fighting has lost (fled ships
  escaped); at the time limit the fighting power left decides (ties: the
  defenders). The loser's struck ships are taken; the winner's hoist their
  colours again.
- **Battle AI** (each ship every second, staggered): run for the edge away
  from the enemy (preferring a fast point of sail) when beaten (hull < 28 %,
  crew < 32 % or morale < 22 and the enemy stronger); else the nearest
  weakest enemy (kept unless another is much better); board when its
  boarding strength (with friends already boarding her) is 1.6 x hers (1.3
  x since sea pass 4, below) and
  she is close or crippled (not a ship outrunning it); else engage: beyond
  ~600 m beat up to a point 220 m to windward of her (the weather gauge),
  then hold the broadside on at the loaded shot's range, presenting the
  loaded side, opening when too close (raking comes from the geometry);
  grape inside grape range on a manned ship, chain when it means to board
  her and she is in chain range, else round; battle sail inside 320 m.
- **Water**: a land grid of 20 m cells (sea, shoal, land) from the scenario's
  `land`: open sea, an island (a ragged blob with a shoal ring), or a coast
  along the sides given (the campaign cell's land neighbours), ragged by
  integer sine noise, with shoals off it; ships start clear of it.
- **Orders** (types inside the lockstep's sim-order range): `O_SAIL` x, y;
  `O_TARGET` target; `O_HOLD`; `O_SAILS` 0-2; `O_FIRE` on; `O_SHOT` kind;
  `O_FLEE` (what the lockstep's army withdrawal sends); `O_BOARD` target;
  `O_HEAD` facing; `O_DECK` (N3b).
- **View** (`game/sea_battle.gd`, touch first): tap a ship of yours (double
  tap: the fleet; long-press drag: a box; Shift / Ctrl click or a long press on a ship adds ships, see "Multi-select and formations in the sea
  battle"), tap the sea to sail (several ships in the chosen formation, line abreast by default; the planned course drawn with its tack),
  tap an enemy to engage, Board armed then an enemy to board; one finger
  pans, two pinch, the wheel zooms; the bottom bar: Full sail / Battle sail
  / Heave to, Round / Chain / Grape, Fire at will, Board, Hold course, Flee;
  the left column your ships (hull, crew, rig bars, both broadsides'
  reload); the wind rose; speed II / 1x / 2x / 4x; Leave (a defeat). Drawn:
  waves running before the wind, land and shoals (the grid smoothed),
  top-down hulls 1.5 x their size (to read on a phone) with gunports, a
  rail in the faction colour, masts and square sails braced round with the
  wind and bellied by the drive (a sloop's boom swings to leeward), torn
  and shot away with the rigging, furled when hove to or struck; the
  ensign (white when struck, the captor's when taken); wakes; broadside
  smoke and muzzle flashes along the firing side drifting with this battle's
  wind (the land battle's gun-smoke look), shot streaks, splashes for
  misses and splinters for hits; fires with smoke columns; the magazine
  blast (fireball, shock ring, pall, wreckage); sinking; grapples; the
  selected ship's broadside arcs and reach. Messages: grapples, prizes,
  strikes, sinkings, fires, groundings, escapes.
- **Custom battle**: the West setting's "Sea battle" (solo): ships per side
  (up to 8), wind direction and strength, water (open / island / a coast),
  start (across the wind, your fleet upwind or downwind).
- **Measured** (`determinism_test --only=sea`): STATUS "N3a".
- **Later**: smoke blocking aim, shore batteries and forts firing on
  ships, ships bombarding shore units, the formula fitted to these results,
  sea battle art (the miniatures at headings), sounds of the sea. (Live
  co-op at sea, N3b deck melees and N3c fire ships: built, below.)

### Sea battles: live co-op, deck melee, fire ships (as built, N3b / N3c, 2026-10-16)

The three follow-ons to N3a (campaign hand-off: CAMPAIGN.md "Sea battles
fought", the co-op, deck melee and fire ship bullets).

- **Live co-op at sea** (milestone 5 rules unchanged: everything shared
  lives in the sim or the lockstep, changes only by lockstep inputs): the
  lockstep already ran a SeaSim; what was missing is the room and the view.
  `CSeaBattle.build` gives `controller` / `battle` / `sim_side` as
  `CBattle.build` does, so `CoopSession` takes a sea battle unchanged
  (`live_ai_sides` keeps a sea scenario's per-side AI flags, its telemetry
  no longer reads a soldier count from a SeaSim). `CampaignScreen.fight_live`
  opens a sea battle's room like a land battle's (`_fight_sea_live`), and
  `game/sea_battle.gd` runs in co-op the way `game/battle.gd` does: it
  follows the lockstep's sim (rebinding on start and on a snapshot restore,
  events not replayed), interpolates by the session's frame clock, sends
  orders through `coop.issue()` for the ships this player commands only (a
  tap or a card of a team-mate's ship says whose it is; double tap and box
  take only your own), II and the speeds are votes (II asks to pause or
  resume; a speed while paused also asks to resume; choosing the speed in
  force withdraws your proposal), Gift in the orders bar hands the selected
  ships to a team-mate (the picker with several), the card column carries
  each ship's commander colour once a team-mate takes part, the co-op HUD
  (`game/coop_hud.gd`: roster strip, lobby, waiting / catching up / resync,
  vote chips with Accept / Decline, Continue without a disconnected player)
  sits over it through a small shim of the land HUD's names, Leave says who
  gets your ships, Continue at the end waits for the final frame, and
  `coop_exit_result()` is what the campaign screen uploads (the host once;
  the last player's forfeit of their own side). Testing aids:
  `--coop-start-alone`, `--coop-auto-exit`. Not reachable from the Online
  battles list until `online_ui.gd` stops gating "Fight together" off for
  sea battles (CAMPAIGN.md).
- **Deck melee (N3b): an integer crew-against-crew melee inside the sea
  sim**, not the land sim. Reusing BattleSim for a deck would have meant a
  second simulation nested in every sea battle (its own map, snapshot and
  hash, its result fed back by an O_DECK input that some peer would have to
  issue), for a fight of a few dozen groups on a 2 m grid; inside the sea
  sim it is a few hundred integer operations a deck step, hashed, in
  snapshots and in lockstep by construction. The N3b hook stays: scenario
  `"deck": 1` still parks a grapple for an outside melee (`deck_request()`,
  `O_DECK`, now refused unless a boarding is waiting for one).
  - **The deck**: both ships side by side as a grid of `DECK_CELL_M` 2 m
    cells, each ship her length by her beam (5-28 by 2-7 cells), the
    boarder's rows above the rail, the defender's below, masts in the way.
  - **The men** as figures of a few men each, at most `DECK_FIG` 24 a side:
    the boarding party (`DECK_BOARD_PCT` 75 % of the crew and every soldier
    aboard) against every defender; the soldiers at the rail, the crew
    behind, the captain and two mates at the stern. Arms: the crew kit by
    faction (`ST.DECK_CREWS`: the Brethren cutlass, axe and a brace of
    pistols 34 / 22 and two volleys; Spain sword and buckler 28 / 28;
    France boarding axes 30 / 22; England and the Dutch cutlass, pistol and
    pike 27 / 24; Miskito and Itza clubs and bows with three volleys) times
    the ship's boarding quality; soldiers by their unit rows (attack;
    defence + armour + shield / 2) and their line's volley
    (`ST.DECK_LINE_SHOT`: muskets 26 % at 7 cells, buccaneers 34 % at 8,
    pistols, bows); soldiers without a kit musket and bayonet; the captain
    at `DECK_CAPTAIN_ATK` 250 % (x the campaign captain's `cq`).
  - **A deck step** every `DECK_EVERY` 2 ticks, figures in index order
    (reversed every other step): strike the nearest enemy figure next to
    it (each man kills at `DECK_KILL_PM` 14 per mille x 2 atk / (atk +
    def); a figure on its own deck defends at `DECK_BONUS_PCT` 125 %;
    shaken men strike weaker), else fire a loaded volley in reach (shot %
    x `DECK_SHOT_PM` 5 per mille a man), else step a cell toward it (every
    `DECK_MOVE` 3 steps). Losses come off the ship's crew or troops at once.
  - **Heart**: each side's morale starts from its ship's (boarders +10),
    falls by the share of its men lost (`DECK_MOR_LOSS` 100 for all of
    them; a quarter less while its captain stands), `DECK_CAPT_LOSS` 30
    when he falls, a little each step when outnumbered. **The end**: the
    defenders strike (the deck is lost: the existing capture, a prize crew
    across) when their heart is gone or they are under `DECK_BREAK_DEF` 30
    % of the boarders; the boarders are thrown back (their ship's morale
    -25) when theirs is gone or they are under `DECK_BREAK_ATT` 45 % (after
    2 s); both at once, or `DECK_MAX_TICKS` 45 s: both crews are spent, the
    grapnels are cut and the ships part (-15 each). Ships in a deck fight
    do not strike by the ordinary rule (the deck decides).
  - Measured (probe runs, two ships laid alongside at the start): strong pirates take a
    weakened brigantine in 4-6 s, an even pair fights 15-28 s before the
    boarders are thrown back, a sloop boarding a frigate is thrown back in
    2 s, an English frigate with musketeers boarding a galleon with
    rodeleros is thrown back in 6-9 s.
  - **View**: an inset at the top right (a tap centres the pair) draws both
    decks in the diorama look (planking with seams, a grating, rails in the
    ships' colours, masts, grapnel lines across the gap), each figure as a
    little crowd of up to five men in its ship's colour (soldiers with a
    crossbelt, the captain ringed in gold), easing from cell to cell, cold
    steel sparks where it struck, powder smoke from volleys, each side's
    men and heart and "captain down"; the outcome stays 2.5 s. Sounds:
    `melee` while it lasts, `musket` per volley, `unit_break` / a horn at
    the end. Events `EV_DECK_SHOT`, `EV_CAPTAIN`, `EV_DECK_END`.
- **Fire (N3c)**: a fire has an intensity (`s_burn` 1..`FIRE_MAX` 1000):
  a hit's fire starts at 60, grows 25-45 a second and the crew beat it down
  by `FIRE_FIGHT` 45 x their share of a full crew (a full crew puts a small
  fire out in a few seconds, a thin one cannot); it eats the hull by its
  intensity (`FIRE_HULL`). **Magazines**: past `MAG_LV` 500 each second
  rolls (the sim RNG) (intensity - 500) / 4 per mille: she blows up, holes,
  kills and fires (at 250, half the time) her neighbours within `BLAST_M`
  70 m (N3a rolled 1.5-3 % a second from the first spark).
- **Fire ships (N3c)**: a ship row (`fire_ship`: 22 m, 9.5 m/s, no guns,
  hull 420, a crew of 14, `fire` 1). Ordered at an enemy (a tap with her
  selected; `O_TARGET` / `O_BOARD` become `M_FIRE`) she sails at the mark's
  place a little ahead, is lit inside `FS_LIGHT_M` 200 m when she can lie
  the course, her crew lash the helm and take to the boat inside
  `FS_ABANDON_M` 80 m (or `FS_ABANDON_TICKS` 30 s after); "Light her"
  (`O_LIGHT`) fires her at once; a fire ship that would strike, or that a
  shot sets alight (4 x a ship's chance), fires instead. Lit, she burns at
  `FIRE_MAX` (2 % of her hull a second, no hull penalty to her speed),
  takes no orders, does not count as fighting, is everyone's first target
  within 300 m; whatever she touches (either side) she grapples for
  `FS_STICK_TICKS` 25 s and sets alight at `FS_FIRE` 400, feeding its fire
  `FS_FEED` 80 a second; sparks catch ships within `FS_SPREAD_M` 25 m at 25
  % a second. **Battle AI**: a fire ship goes for the biggest enemy (guns
  and hull) when the wind serves (the mark lies at least `FS_SERVES` ~105
  deg off the wind, within 1.2 km), else waits 420 m up to windward of it.
  Measured (`determinism_test --only=sea`, the fireship set piece over 8
  seeds): lit in 8, reached and fired her mark in 6, magazines blown in 5;
  a Spanish line ahead to leeward: 2 contacts in 6 seeds (the line's
  broadsides sink the rest first). **View**: a tarred hull with brushwood
  and barrels; lit, flame tongues lean downwind along her length (by the
  fire's intensity on any burning ship), embers blow off, a black column;
  her crew's boat pulls away; orders drawn in orange with her lighting
  ring; messages; `burst` on lighting and contact. Custom battle: the fire
  ship is in the ship list.
- **Help on the sea screen**: every order has a one-line tooltip and a
  long-press card, sail and shot changes show a hint, and the Ship book
  (top bar) explains points of sail, sails (speed only), shot kinds,
  boarding, striking, fire and every ship row, all from the sim's own
  numbers (view only, `game/sea_book.gd`).
- **Determinism and cost**: all the new state (fire ship, crew kit, troop
  kit, melee slot and figure arrays) is in `state_hash()` (so in
  `Lockstep.state_hash()`) and in snapshots (script variables); `f_hit`
  (when a figure last struck, for the sparks) is view data, not hashed.
  Desktop: 60-70 us a tick, 160 us during a deck melee (worst 300 us);
  `state_hash` 26-30 us; a snapshot 1.6-1.9 KB.

### Sea battles: the leeward fleet (sea pass 4, as built 2026-10-17)

(Superseded 2026-11-12 by "Sailing without tacking": no tacking, no lee-shore rule, no gauge approach; the deployment
rules below still hold.)

The owner's tablet report: tacking is fun but too extreme; the downwind
ships keep running aground and never really engage. Measured first
(`tests/sea_probe.gd`, STATUS "Sea pass 4"), then these rules (they
replace the N3a "beyond ~600 m beat up to a point 220 m to windward" and
"probes ahead" above). Points of sail table unchanged (a gentler
close-hauled margin measured no gain).

- **Tacking carries her way**: a ship turning through the wind loses her
  speed slowly (`TACK_WAY`, a 30 s time constant) instead of in about a
  second; head to wind and not turning she still stops fast. A frigate
  tacks in about 30 s and comes out at about 30 % speed (before, every
  frigate or galleon tack ended in irons and a wear).
- **The engagement rule** (`_closing`, any ship sent to engage, beyond her
  range + 220 m): the weather gauge is for the ship that has it (to
  windward of her target: she bears down to her range on its windward
  side) or can fetch the gauge point (220 m to windward of the target) on
  one board. A leeward ship makes for the target's lee bow (her range off
  its lee side, a little ahead of it): on a reach when she can lie it,
  else beating that far, never past the target. The battle AI's leeward
  ship whose target lies to windward beyond its fleet's two boards' reach
  (`BOARD_M` 400 m x 2 close-hauled, for the fleet's worst sailer to
  windward) stops beating and holds its line: hove to, close-hauled
  toward the enemy, broadside to its approach (under sail near a lee
  shore). It holds at most `HOLD_TICKS` (3 min), then beats up after all:
  a player who keeps the gauge and never comes down must not win on the
  clock (ties go to the defender).
- **Sea room** (every ship, any mode): the navigator's probes look down a
  lane her beam wide plus 12 m either side, not a line; a new board is
  the one with `SEA_ROOM_M` 400 m of clear water ahead (the board she is
  on when both or neither have it, else the longer); she tacks `LAYLINE_M`
  200 m short of land or the edge when the other board has more room;
  within `LEE_SHORE_M` 250 m of land to leeward (within 60 deg of dead
  downwind) she never steers in toward it but sails along it, the shore
  abeam, on the side nearer her course and her heading, until clear;
  turning away from land she tries the side she is already turning to
  first (no swinging either side of an island). A ship aground amidships
  works off at a tenth of her speed, without leeway, once her bow points
  at open water within 60 m (before, she could lie there all battle).
- **Deployment**: each fleet's line (no scenario positions) is shifted
  toward the middle and / or along the line, the smallest move first (up
  to 800 m in and 300 m along, the sideways sign by the seed, the fleets
  kept 600 m apart), so that no shoal or land lies within `START_CLEAR_M`
  300 m of a ship and the leeward fleet (200 m or more farther downwind;
  placed first) has `LEE_ROOM_M` 500 m of clear water to leeward and on
  both beams; failing that, the shift with the least land in the way.
  Shoals still within 300 m of a ship are cleared to open water (setup
  rebuilds the grid the same way on every peer; `ter_hash` covers it).
- **Boarding**: the battle AI boards at `BOARD_PCT` 130 % of the target's
  boarding strength (was 160 %); three quarters of its boardings take the
  prize in the probe.
- **Ship book**: the Points of sail page says how a tack carries her way,
  the sea-room rules and the engagement rule; the Engaging paragraph
  points to it (`game/sea_book.gd`).
- **Determinism**: no new state; the rules read the hashed state (tick,
  positions, the wind, `ai_sides`) and the land grid. Cost: see STATUS.

### Sea battles: the flight rule (sea balance, as built 2026-10-21)

The battle AI judges its fleet every 10 s (docs/AI.md 32): below its
skill's share of the enemy's fighting strength (Easy 70, Average 50,
Skilled 40 %) and losing the exchange of the last two minutes, or half
its ships crippled and nearly as weak, the fleet breaks off: every ship
that can still sail runs for the edge by her fastest way out before the
enemy can cut her off (a Skilled fleet with the weather gauge keeps it),
firing at pursuers as she bears; a dismasted ship fights on. Ships off
the edge escape (in the campaign they survive), and the fleet that holds
the sea wins; let go for a minute it rallies and holds, and comes back
only to a fight it is not losing; four minutes out of reach and it has
withdrawn; at the time limit a fleet in flight never wins on the clock.
Measured first, the AI's real losses were its fighting: it now keeps full
sail in the fight (battle sail only close in by land), never loads grape
(a broadside loaded with grape cannot fire beyond its short range;
players still choose it) and boards at 160 % of her strength (sea pass
4's 130 % boarded too eagerly). Against a player who never flees it now
wins 43-47 % of equal fights instead of 31-36 % and loses a fifth fewer
ships.

### Sea battles: Douse (as built 2026-10-22)

A burning ship can douse (the orders row shows Douse only while she
burns): all hands to the buckets, her guns silent (they neither fire nor
reload; a loaded broadside keeps its load) and the fire fought twice as
fast, so a crew thinned to two fifths still wins against a fire that a
full crew only just holds; boarded meanwhile, her men fight at half
strength. It turns off by itself when the fire is out. The battle AI
douses when a fire is outgrowing its crew and nobody is coming to board
her (Easy on any fire; Skilled only with nothing in its arc, unless the
fire nears the magazine). Before, most fires in AI-against-AI battles
ended with the ship lost (47 of 67 in the probe); now about one in five
(12 of 55; docs/AI.md 32.1). The Ship
book's Fire page explains how fires start, the crew's fight, the magazine
and Douse, and warns against lying alongside a burning ship. The fire's
smoke column already scales with its strength, so it thins as she is
doused.

### Sea battles: the look (as built 2026-10-22)

View only (`game/sea_look.gd`, `sea_water.gdshader`, `sea_land.gdshader`,
`sea_shore.gdshaderinc`; nothing in the sim changed). Per battle the sim's
20 m land grid is baked to 10 m fields: the signed distance to the sim's
coast, a depth (the campaign's bathymetry sampled over the battle's cell,
capped by a shelf from the distance to land; custom battles use open-water
depth plus the shelf), the coast's steepness (the relief of the land cells it
faces) and the woods. Water: sandy turquoise shallows to the dark deep, two
wave trains running before the sim's wind (direction eased, strength from
`w_str`) with crests lit from the north-west like the battle kit, whitecaps
in a hard wind, a small sun glitter, breaker lines and a swash band of foam
fading with depth along the shore, and the ships' wakes as foam on the water
(not a line); the diorama's saturation and rim as on the land maps. Land:
the land layer's ground palette, a sand beach band, a cliff bevel and drop
shadow where the coast is steep, sparse kit trees and palms (600, 200 on
Graphics Low) and the harbour forts of the campaign's town (Havana's two)
at the coast. Shoreline: the sim's cell edge is refined for drawing with the
land maps' two-scale shore noise (seeded by the battle seed), always 5 to 14
m INTO the sim's land: the water is drawn over sim land, never land over sim
water, so no ship ever lies over drawn land (`SeaLook.shore_ok`, tested).
Graphics Low: the depth colouring and a still shore wash, no animation, no
time uniform. Tests: `tests/sea_look_test.gd`; frame times in STATUS.

## Rome's navy (plan, 2026-10-23; goal 5)

The Rome pack gets fleets on the Caribbean machinery. Three steps, in order;
the first two can run side by side once the galley rows exist.

**R1, galleys in the sea sim (`sim/sea_types.gd`, `sim/sea_sim.gd`).**
Three oared rows, keyed as the campaign will key them: `lembos` (the light
Illyrian galley: 20 m, fast, a handful of marines, no ram worth the name),
`trireme` (37 m, 200 crew, a bronze ram, 20 marines), `quinquereme` (45 m,
300 crew, the ram, 120 marines; Rome's carry the corvus). No guns: the
exchange before contact is the deck lines' missiles (`DECK_LINE_SHOT`
archers / javelins / slings) at short range, each reload. New row fields:
`ram` (hull damage quality at full dash, 0 none), `corvus` (1: a boarding
bridge), `marines` (built-in deck fighters, added to the unit's troops at
build), `dash` (seconds of ramming speed before the rowers tire). Oars
already exist (`oars` 1, the wind ignored, `drive` 100 on every heading).
Oared pace: the sail-setting order (`O_SAILS`) becomes the stroke for a
rowed ship, 0 rest, 1 cruise (65 % of `vmax`), 2 dash (`vmax`, draining the
dash meter, which refills at cruise at a third of the rate; at an empty
meter she drops to cruise). Ramming, in `_contacts`: when a ram ship's bow
cone (30 degrees either side of her heading) meets another hull closing at
RAM_MIN or more, the struck ship takes `ram` x closing-speed factor hull
damage, doubled on her beam (the strike angle within 45 degrees of
perpendicular to her heading), halved bow to bow (both take it), and the
rammer backs water: speed zero for RAM_BACK seconds, then free; the ram has
a cool-down so a push is not a ram. A ship at hull 0 sinks as now. The
corvus: a `corvus` ship within grapple range of an enemy at any relative
speed drops it and boards at once with `DECK_BONUS_PCT` for her side (the
grapple rule today wants a low relative speed); Rome only. Oared-ship AI:
a ram ship steers for the target's beam at a right angle and dashes for the
last 60 m (the diekplous: when faster than the target, she passes through
and turns for the stern), a corvus ship closes and boards, a lembos keeps
clear of heavier ships and hunts crippled ones, galleys flee straight away
from the enemy rather than downwind, and a tired crew (empty meter) does
not start a ram run. State: the dash meter and the ram cool-down are ints
in the hashed state and in the snapshot. Pins: every existing sea pin is
unchanged (no sail-ship rule moves); new `sea_checks` cases for a ram, a
corvus boarding and a dash; `sea_probe` learns a `--ships=` list so the
galleys can be measured mirrored.

**R2, Rome fleets on the campaign (`campaign/data/rome_ships.gd`, the view).**
`SHIPS` for the Rome pack: the three galleys and a `corbita` (a sailing
merchantman: carry 2, no fight, the transport), costs and upkeep scaled from
the West rows, `yard` levels, `factions` (the corvus quinquereme Rome's; the
Punic and Greek yards build the plain one and better crews via
`SEA_CREWS`), `START_YARDS` at Ostia / Carthage / Syracuse / Pella /
Alexandria, `START_FLEETS` modest (Carthage the largest), Mediterranean
wind constants (a north-westerly, lighter than the trades), no flota, no
pirates, no storms (Illyrian pirates later, as a lane-raid option).
`DECK_CREWS` Rome keys (legionaries / Punic marines / Greek epibatai). The
custom sea setup's ship list per pack, the Ship book's galley page (the
stroke, ramming, the corvus), the rig drawing for oars (banks of oars, one
mast with the sail furled), the sea look's Mediterranean palette (no palms;
the tropic flag is per pack). `CFleet.init` for Rome bumps the Rome pins
(`ROME_20`, the format-8 campaign_sim pins) and `CState.VERSION`; the
West pins stay.

**R3, Rome sea maps.** The coast and island rules are pack-agnostic; R3 is
the look (shore colours, props) and a check of each lane's cells for a
sensible coast mask. Done when a Rome campaign fights a sea battle from a
lane raid with the corvus deciding it.

### Rome's navy R1: galleys in the sea sim (as built 2026-10-23)

Built as planned in `sim/sea_types.gd` and `sim/sea_sim.gd` (header
paragraph "Galleys"), with these differences and fixed numbers. **Rows**:
`lembos` (20 x 4 m, vmax 100, turn 110, hull 120, crew 50, board 100, no
ram, marines 50, dash 45 s), `trireme` (37 x 6, 92, 80, 260, 200, board 100,
ram 100, marines 20, dash 40), `quinquereme` (45 x 7, 84, 60, 420, 300,
board 110, ram 140, corvus 1, marines 120, dash 35, deep draught) and a
second row `quinquereme_p` "Punic quinquereme" (hull 440, board 105, no
corvus, marines 40) so R2 can give the corvus to Rome by row; all reload 8,
no guns, no rigging; the four new fields are 0 on every sail row and the
war canoe (`ST.is_galley`: oars and no guns, so the canoe keeps today's
rules exactly). **Stroke**: as planned (cruise `CRUISE_PCT` 65, the meter
in tenths of a second, refill `DASH_FILL` 3 a second); a galley starts at
cruise. **Speeds** are the sim's (1/1024 m a tick, about 100 = 1 m/s):
`RAM_MIN` 300, `CORVUS_REL` 500. **Ramming** (`_rams`, first in
`_contacts`): the rammer's bow point inside the other hull's box (2 m
margin) with her keel inside the 30 degree bow cone; closing speed = the
rammer's speed less the struck ship's along the rammer's heading; damage
ram x closing / `RAM_DIV` 600, x2 within 45 degrees of her beam; bow to bow
(her heading within 45 degrees of the reverse and the rammer in her bow
cone) one blow, half of the heavier ram's, to both, both back water;
`RAM_BACK` 4 s, `RAM_COOL` 6 s; added: the blow halves the struck ship's
way, and the blows of a tick are found first and struck after (two ships
ramming each other both strike: no edge to the lower index). Only enemies
are rammed. **Corvus**: as planned (any grapple a corvus ship makes is a
corvus boarding, logged as `EV_GRAPPLE` with b 1), firing at will or on her
ordered target; in a corvus melee the deck bonus (`DECK_BONUS_PCT`) is the
boarders' and the defenders lose their home bonus (the plan's "for her
side"); after her boarders are thrown back the bridge is hauled up for
`CORVUS_COOL` 30 s (the AI does not reboard meanwhile; without it a corvus
ship reboarded every second and lost every melee). **Marines** join the
scenario's troops; with no kit given they fight as `ST.DECK_MARINES`
(atk 30, def 30, the javelin line). **Missiles**: a galley's troops (not
the rowers) throw every `reload` seconds at the nearest enemy within
`MSL_M` 60 m, troops x shot % x `DECK_SHOT_PM` / 1000 crew killed, morale
as for grape; events `EV_RAM` 16, `EV_MISSILE` 17. **AI**: a ram ship sets
up `SETUP_M` 120 m off the target's beam (the lead point; her stern
quarter when the galley is faster: the diekplous) and runs in at a right
angle when fresh (meter over a third, the ram ready), dashing the last
`RUN_M` 60 m; a corvus ship with a ram comes in the same way and boards
(the ram stops her alongside, then the bridge drops); a light galley (no
ram, no corvus) passes over ships of more than twice her hull unless
crippled (hull under 40 %) or her side outnumbers theirs two to one, flees
when nothing is left for her, and engages at `MSL_STAND` 40 m, opening
inside 25 m; galleys flee straight away from the nearest enemy. Engage and
board set the stroke for a player's galley too (as the board order already
set the sails). Power and the flight rule count a galley's ram, marines and
boarders in place of guns (`_guns_eq`). **State**: `s_dash`, `s_ram_t`,
`s_msl`, `s_cv_t`, `k_cv` (`GAL_ARRAYS`), in snapshots, hashed only when the
battle has a galley (`gal_on`), so every existing sea hash and pin is
unchanged. **Measured** (`tests/sea_probe.gd --ships0= --ships1= --mirror`,
8 seeds x layouts ns and gauge0, each seed with the fleets both ways, AI
both sides): 4 v 4 triremes decided in 5:39 / 6:28 mean (ns 16-0 to side 0:
the mirrored ns start is one geometry and the first mover wins it; gauge0
8-8); 2 corvus v 3 Punic quinqueremes 14 of 32 to the corvus (6:22 / 5:24);
6 lembos v 2 triremes 6 of 32 to the lembos (6:02 / 8:19); no battle went
to the time limit. Moved from the plan's numbers to get there: lembos
marines 10 -> 50 and board 90 -> 100 (with 10 she never won), the Punic
quinquereme's marines 40 (the plan gave none; at 120 the corvus side won
1 of 32). Not done (R2): the view (rig, oars, the stroke buttons and
help, the Ship book's galley page; the book lists the new rows as text),
the campaign rows.

### Rome's navy R2: Rome fleets on the campaign (as built 2026-10-23)

Built as planned (`campaign/data/rome_ships.gd`, `SHIPS` of `rome.gd`; the view),
with these differences. **Rows**: `lembos` (cost 250, upkeep 15, hull 12, crew 50, speed 370, no
yard, coastal), `trireme` (500 / 30, hull 26, crew 200, speed 340, yard 1, carries 1), `quinquereme`
(900 / 50, hull 42, crew 300, speed 320, yard 2, carries 1, Rome's only), `quinquereme_p` (hull 44,
every faction but Rome), `corbita` (300 / 10, hull 30, crew 30, speed 260, carries 2, any port; a new
sim row `corbita` at the end of `sea_types.gd`: a sail row with no guns, nothing in any hash). Hull is the
sim row / 10 as the West's. A galley has no guns, so her worth in `CFleet.ship_power` is the row's `power`
(110 / 240 / 440 / 420; the corbita has none: hull and crew only). **Start**: yards Rome, Carthage, Macedon
and Syracuse at 2, Epirus, the Greeks (Athens), the Iberians (Saguntum) and the Gauls (Narbo) at 1
in the capital if it has a *harbour* (`CFleet.harbour`, which Athens and Pella have, not only the
regions on a sea lane) else the nearest own harbour; fleets: Carthage 2 Punic quinqueremes and 3
triremes, Rome a corvus quinquereme and 2 triremes (no corbita: a transport at turn 1 made the early
landings), Syracuse (yard 2, the great naval power) 2 triremes and a lembos (a Punic quinquereme too until the
data follow-up of 2026-10-23: it started Syracuse in debt), Macedon
2 triremes, every other faction a trireme and a lembos; Bruttium's start army has one more spear. **Off in this pack** (declared at their off value, the rules read them with
defaults): flota (`FLOTA_PARTS` empty), pirates (`PIRATE_*` 100 %), hurricanes (`STORM_BOX` empty),
captains (`CAPTAIN_NAMES` empty). **Conditional on data, not the pack**: `CData.SHIPS`, `CHAINS` and
`_ship_c` default to Rome's (the static defaults were the West-less ones), `CGrid` keeps the sea lanes
as army links when the ships script says `LANES_FOR_ARMIES` 1 (Rome; the West's islands are crossed on
fleets only), the Realm panel's flota line is shown only with `FLOTA_PARTS`, `CSea.blockader` tolerates a
state of another pack, `CState.as_format(st, v < 6)` strips fleets and Shipyards. **Wind** a
north-westerly 315 degrees, 55, `WIND_PCT` the West's; `SEA_ISLAND_PCT` 20; `SEA_CREWS` Carthage
[112, 100], the Greek cities [110, 105], Macedon / Epirus [100, 100], Rome [92, 105], the hill peoples
[85-88, 112]. `DECK_CREWS` Rome keys (rome legionaries 30 / 29, carthage 27 / 25 with javelins and
slings, macedon / epirus / greeks / syracuse epibatai 28-29 / 30 with shots; the Iberians and Gauls keep
`navy`). **View**: the custom sea battle is offered in every setting (`CS.sea_ships(pack)`,
`sea_default(pack)`: Rome 3 triremes and a quinquereme a side, wind 315 / 55; switching the setting
resets the fleets); `_draw_galley` (banks of oars that sweep with the stroke, a bronze ram, the corvus
bridge, one mast with the sail furled); a galley's sail buttons read Dash / Cruise / Rest, the shot kinds
are hidden for her and Fire at will reads At will / Hold (the corvus); the Ship book has a Galleys page
(stroke and meter, ramming, the corvus, missiles, orders) and the Ships page writes the galley rows and
the merchantman without gun text; the sea look takes `TROPIC` from the pack (0: a deeper blue, a pale
limestone shore, pines and scrub, no palms; the kit has no cypress or olive pieces). **Not done**: the
campaign map draws the galleys with the sprites of the sail ships of about their size (`SHIP_LOOK` in
`minis_layer.gd`: no oared map sprites yet); `CState.VERSION` is not bumped (the state's hash includes
the version, so a bump would have moved the West pins; a Rome save without `fleets` plays as before, a
new one carries them, and the online rules hash separates the builds); Syracuse still falls in 6 of 6
pin seeds (5 before turn 30; turns 11-44; it fell in 5 of 6 at HEAD): its AI sends its armies abroad
and Carthage lands in the empty cities; see the history row. (2026-10-23: the AI's garrisons against landings,
docs/AI.md 12.2: 1 of 6, at turn 27; with the data follow-up, Syracuse's start fleet trimmed and Rome
`SEA_TRADE_PCT` 50, `BLOCKADE_CUT_PCT` 75 as the West: 4 of 6, at turns 16, 33, 47, 56.)

### Rome's navy R3: the Mediterranean maps, galley sprites, lane check (as built 2026-10-24)

View and data only; no sim rule, no hash moved (the Rome pins `7df61f83 8e12363b 07354ffa 3656ce6d a27c02da 2640b4c5`,
`ROME_20`, the West pins and the sea goldens are as before).

**The look.** R2 already took `TROPIC` from the pack (deeper blue water, a pale limestone shore, pines and scrub, no
palms). R3 adds the rest of the plan's props to the non-tropic kit in `SeaLook._props`: rocks (`rock_a`, `rock_b`) among
the scrub, more scrub, and one ruined watch-tower (`tower_round`, at most one a map, inland of the beach) in place of the
palms and the harbour forts. Open water has no props. The Caribbean list and the tropic palette are untouched (Havana's
test and the West looks byte-identical). `tests/sea_look_test.gd` asserts rocks, at most one tower, no palms.

**The lane check** (`tests/sea_lanes_test.gd`, `-- --pack=west` runs the West's). For every sea cell of every lane
(`CLanes.cells_of`, the port cell is land and is skipped) and four seeds with the wind 30 degrees either side of the pack's
north-westerly, the map is built as `cseabattle.build` does (`land_of`, the layout "we" for a coast with a west or north
side, 3 triremes a side) and checked: no ship starts on land or shoal or off the field, the fleets' centres start at least
250 m apart, no map more than 50 % land, and on a coast map there is a line of open water between the two fleets (an
island between them is the map's feature and is only counted: column isleLOS). Result: no lane needed a data change.
One finding: **Gades - Tingis has no sea cell** (the Strait of Gibraltar is land in the grid; the lane is an army link
only, `LANES_FOR_ARMIES`), so it can never be raided or fought on; the test lists it as known (`NO_SEA`). Changing the
grid or dropping the lane would move the Rome pins, so it is left for a map pass. The test also plays the plan's "done
when": a Punic fleet at war raids the Latium - Sardinia lane (`CLanes.raiders`), Rome's corvus quinquereme and a trireme
sail onto it (`fmove` with `tgt`), the pending sea battle builds with `CBattle.build`, the sim fights it AI against AI and
`CTurn.apply_battle` writes it back: 12 campaigns, 12 battles, 30 corvus boardings in the log, Rome won 4 (against two Punic
quinqueremes and a trireme), every Rome win with corvus boardings.

**Oared sprites on the overworld.** The map's ships are atlas sprites (`tools/structures`, Blender, style D), so the
galleys went through that pipeline: `galley_parts` in `gen_spec.py` (a long narrow hull, a bronze ram at the waterline,
banks of oars dipping into the water, one mast with the sail furled on its yard, a raised stern post; the quinquereme
carries a second bank and the corvus on a post by the bow, `quinquereme_p` the same hull without it) gives
`ship_lembos`, `ship_trireme`, `ship_quinquereme`, `ship_quinquereme_p` at the 8 headings in both atlases (big 128 px,
small 64 px; frames rendered with `--structs` of these only into a copy of `_frames`, then `pack.py`: the 1852 older sprite
rectangles compared pixel-identical in the repacked atlases, the atlas grows to 2048 x 1216 / 384). `minis_layer.gd`
`SHIP_LOOK` now only maps the `corbita` to the galleon (open: a merchantman sprite). Faction colour and selection are the
same path as the sail ships (the mask's primary / secondary). Rome's moored ships in a harbour (`TownPlan._moored`) are a
trireme and a lembos instead of the West's brigantine and frigate.

**The ns layout's first-mover edge: not geometry, a sim rule.** `tests/sea_probe.gd --layouts=ns --modes=ai --ships=trireme:4`,
24 seeds: side 0 won 18 of 24; with `--swap` (side 1's ships listed first, same geometry) side 1 won 16 of 24 and side 0 8.
The side whose ships have the lower unit indices wins about two in three whichever end of the map it starts at (the 48-battle
mirrored run: ns 36 / 12 and gauge0 32 / 16 to side 0 with the fleets A and B at 24 / 24). The starting lines are
mirrored (`_layout`, `_place_line`: the same offsets and stagger, facing each other), so there is nothing to fix in the
layout data; the edge is in index-order resolution in the sim (the AI's orders and target picks run in unit order, ties go to
the lower index). Left for a sim pass (it moves every sea hash); open.

## Docking (plan, 2026-10-23)

The owner, 2026-10-23: a fleet should be able to **dock with a city**, not only lie off it; armies keep
boarding and landing from the shore as they do now. Today "in port" means within `PORT_CELLS` (2) of an
own harbour: repairs, storm shelter, boarding from the settlement. Docking makes the port a place a fleet
is *in*, as Rome 2's: sheltered behind the mole, refitted by the yard, lost with the city.

**State.** A fleet lying in port carries `"in": r` (the region; absent otherwise, so old saves and the
West pins read as before: no `CState.VERSION` bump) and sits on `CFleet.dock(r)`. `CFleet.docked(fl)`
is `r` or -1. New fleets (the start fleets of `init`, a ship launched where no fleet of ours lies at the
dock) start docked; a ship launched at a port joins the fleet docked there first, else one beside the
dock as now.

**Orders.** `fdock {fleet, r}`: a station order like `fblockade` (`CSea.station_plan`, kind 3): the
fleet sails to `dock(r)` (a stored voyage, kept till it arrives, carried as `"dk": r` on the fleet) and
docks the turn it gets there; at the dock already, it docks at once. `r` must have a dock and be ours,
an ally's, or (a pirate) a marque patron's; the fleet not `busy`, `sto` or `flota`. `fundock {fleet}`:
casts off (the fleet stays on the dock cell, undocked). Any voyage order (`fmove`, `fraid`,
`fblockade`, a join, a landing anywhere but the city) casts off as it is planned, even for zero steps.
At the end of a turn a docked fleet whose port is no longer ours or friendly (captured by land,
diplomacy) is cast off.

**Docked, a fleet** has no zone and fights nothing: it is left out of `block_mask`, `zone_owner`,
`sea_battle`'s gathering, `execute_moves`' foes and the end-of-turn zone fights (an enemy fleet may lie
on the dock cell: that is a blockade, and the fleet casting off into its zone fights it on the way out,
with `PORT_DEF_PCT` as any defender in its own port). It counts for `CSea._blockade_sides` as now (the
rule's "stronger than its own fleets there" stands for the sortie it would make). Storms skip it
(`cstorm`: `STORM_PORT_PCT` is for fleets lying off the port); no scurvy. **Repair**: docked, `REPAIR` +
`REPAIR_YARD` x the Shipyard level (+ the haven bonus); lying off an own harbour within `PORT_CELLS`
undocked, `REPAIR` alone (the crews put in at the beach; the yard works on ships at its quay). Boarding
is unchanged (`near_fleet`: beside the fleet, or in the settlement whose harbour it lies beside); a
docked fleet's troops may also `land` straight into the settlement cell (`CGrid.site(r)`) whatever its
distance from the dock. Upkeep, sight, trade and the lanes are unchanged.

**The city falls** (`CRules._capture`): the fleets docked there that are not friendly to the captor are
taken as prizes: their ships join (or form) a fleet of the captor's docked at `r` at `TAKEN_PCT` hull and
crew (event `fleet_taken {f, from, r, ships}`), the troops aboard are destroyed (event `destroyed`). A
pack without ships, or a captor whose people build none, still takes them (a prize is a prize). A sack
leaves docked fleets alone (behind the chain).

**AI** (`cai_fleet`): docked is in port for every rule; a free fleet lying at an own dock with no job
docks (an at-once `fdock`), a home voyage (7.) docks on arrival (`dk`), and a fleet given a voyage
casts off by it. No new knob.

**View.** The fleet card reads "In port at Carthage" with **Cast off**; an undocked fleet of ours has
**Dock**: at an own dock it docks there, else tapping one of our (or an ally's) port cities with the
fleet selected orders `fdock` (the voyage drawn to the dock, status "Sailing to dock at ..."), and
tapping the same city again cancels as the station orders do. A docked fleet is drawn at the town
plan's water spot with the sails furled (oars shipped) and no wake ring; the settlement card lists the
fleets in port ("In port: Carthaginian fleet, 5 ships"). The Ship book's campaign page gets a Docking
paragraph. Tests: `campaign_test._docking` (order, arrival, shelter, repair, launches, landing into the
city, the prize, cast off by a voyage and by capture, the storm) and a campaign input case for the
buttons and the city tap.

### Docking (as built, 2026-10-23)

Built as planned; what the build settled or changed:

- **State and API** (`campaign/cfleet.gd`): `"in": r` on the fleet (absent otherwise, no `CState.VERSION` bump), `CFleet.docked(fl)`
  (`r` or -1), `can_dock(st, f, r)` (a dock, and an owner who is `f`, friendly to `f`, or `f`'s marque patron when `f` is a
  pirate), `dock_region(st, f, cell)`, `dock_at`, `docked_in(st, r, f)`, `take_docked` (the prize rule). `"dk": r` rides a
  stored voyage. `fdock` / `fundock` are in `CFleet.apply_order` and `CRules.apply_order`'s dispatch, `CSea.station_plan`
  (kind 3) and the three places of `cturn` that list the station orders (preview, the skip list of the order pass, the fleet
  phase). `fdock` at the dock docks inside `apply_order` (so the planning preview shows it docked at once); from afar it is
  a stored voyage planned with the fleets' moves.
- **Cast off is in `execute_moves`**, not in the orders: any voyage that is planned (a player's `fmove` / `fraid` /
  `fblockade` / `fdock`, a stored one, or any AI move tuple) erases `in` before the fleet sails, even for zero steps; a failed
  plan leaves the fleet docked. A landing anywhere but the city (`_land_order`) casts off. A station order that holds the
  fleet where it lies (`fraid` / `fblockade` at the station) erases `in` in `cturn`.
- **Docked fleets** are left out of `block_mask`, `zone_owner`, `sea_battle`'s gathering (the mover itself excepted),
  `execute_moves`' foe list, the end-of-turn zone fights (as fighter and as foe) and `cstorm.strike`. `plan` refuses a
  chase after a docked enemy fleet ("docked in port"), and the AI's `_prey` skips them. `CSea._blockade_sides` is unchanged.
- **Repair**: docked, `REPAIR` + `REPAIR_YARD` x the Shipyard level of the dock's region (an ally's yard for an ally's
  port) + the pirate haven bonus; undocked within `PORT_CELLS` of an own harbour (or a patron's), `REPAIR` alone; at sea,
  scurvy as before. At the end of a turn a docked fleet whose port is not ours / friendly / a patron's any more is cast
  off before the repair.
- **Launches** join the fleet docked at the dock first, else a fleet within a cell of it as before, else a new fleet that
  starts docked; `init`'s start fleets start docked (story fleets, the flota's galleons and `_new_fleet` itself do not: only
  `init` and the launch dock them). `fmerge` into a docked fleet keeps the berth when the two share the cell.
- **Capture** (`CRules._capture` -> `CFleet.take_docked`): docked fleets of factions not friendly to the captor are prizes
  at `TAKEN_PCT` (names, treasure and the capitana flag kept), joining a fleet of the captor docked there or a new docked
  one; the troops aboard are destroyed (event `destroyed`), the captain meets his fate as for a lost fleet
  (`CCaptain.fleet_lost`, one RNG draw), event `fleet_taken {f, from, r, ships, fleet}` (in `CHRONICLE_KINDS`, the
  chronicle text "took the N ships docked at X"). A docked fleet friendly to the captor stays (cast off if it may not dock
  there any more).
- **AI** (`cai_fleet`, header item 9; docs/AI.md 12.3): a free fleet with no job and nothing aboard lying on a dock it may
  use gets an at-once `fdock` after all other planning; home voyages carry the dock region (sixth tuple element). The
  fleets already moving are not docked that turn.
- **View**: the fleet card ("In port at X", "Docking at X", "Sailing to dock at X", "Casting off"), buttons Dock / Cast off /
  Stay (`act_dock`, `act_cast_off`); `CampaignScreen.start_dock`, `toggle_cast_off`, `dock_order`, `dock_mode` and
  `set_station(id, lane, r, dock)`; with a fleet of ours selected a tap on one of our (or an ally's) port cities orders
  `fdock` when nothing is aboard (before: an error), or after the Dock button for a loaded fleet; the same city again
  cancels. Docked ships are drawn by `MinisLayer` at the quay without wake or bob, with a shadow and a mooring line to the
  town (no furled-sail sprite exists; the cue is the missing wake and the line). The settlement card has an "In port"
  section (our fleets, the enemy's we see) with a button per fleet; the map key has a docked-fleet row. The Ship book has
  no campaign page (it is the sea battle's): the Docking paragraph is on its Ships page.
- **Knobs**: none new. `PORT_CELLS`, `REPAIR`, `REPAIR_YARD`, `TAKEN_PCT` as before.
- **Effect**: the pins moved because the AI docks and the repair rule split (fleets lying off a port get the beach repair only): see docs/STATUS.md for the six hashes per pack and the goldens. The `_chars` hero check (seed 77) raised
  no hero after the move, an emergent change of the sequence; the check uses seed 79 now.
- **Tests**: `campaign_test._docking` (25 checks: start fleets docked, JSON round trip, fdock at the dock, fundock, an
  enemy port refused, the preview of fdock from afar, the stored voyage with `dk` docking on arriving, an enemy fleet
  sailing onto the dock cell fights nothing and the same fleet undocked is fought, the end-of-turn zone fight skipped and
  undocked not, the repair split, a launch joining the docked fleet and a new fleet starting docked, landing into the city,
  `fmove` and a zero-step `fmove` casting off, the prize with its event and the troops destroyed, the prizes joining a docked
  fleet, a port lost without a capture, the storm, the AI docking, determinism) and `campaign_input_test._j_dock` (12
  checks: Dock at sea and the city tap, the same city cancels, Cast off / Stay, Dock at a dock, the settlement card's list).

### Sorties (as built, 2026-10-23)

The fleet AI's answer to a fleet lying off its port (docs/AI.md 12.4; `CAIFleet._sorties`, no rules change): each turn, at
each port where fleets of the AI lie docked, the strongest of them, empty and in repair (`BLOCKADE_HULL`), casts off and
attacks an enemy fleet at war within `BLOCKADE_CELLS` of the harbour (the blockader first) when it has `SORTIE_ODDS_PCT` of
the enemy's power at the spot (the enemy fleets in the battle's zone, times the target's own port guns when it lies in its
own port), and at Skilled one merely passing within `SORTIE_REACH` cells more at `SORTIE_HUNT_PCT`. Knobs Easy / Average /
Skilled: `SORTIE_ODDS_PCT` 0 / 110 / 100, `SORTIE_REACH` 0 / 1 / 2, `SORTIE_HUNT_PCT` 0 / 0 / 130. Next turn the fleet follows
the ordinary rules and docks again when it comes home. Measured (6 x 60, Average): 0.3 sorties a campaign in Rome, 0.8 in the
West; sea battles Rome 10.8 -> 10.0, the West 27.5 unchanged. A fleet lies off a port only when it outguns the port's
fleets (blockade stations need `SAFE_PCT` 130 over the guard, a blockade needs more power than the owner's fleets there), so
a sortie with the odds is rare; the sea battles Docking removed were attacks on the docked fleets, which this rule does not
restore.

### Port rule (2026-10-23)

Owner, phone playtest: "what are the anchor markers? They are on every city now." With `HARBOUR_MAX` 4 (Chebyshev, site to the
nearest coast cell) 29 of Rome's 36 regions and 43 of the West's 49 were ports, inland towns among them (Arretium and
Beneventum at 3; Tayasal, Chickasawhay, Barquisimeto at 4). Now `CFleet.ensure` reads `HARBOUR_MAX` from the pack's ships
script (`CData.ship_const("HARBOUR_MAX", 2)`; default 2, so the West needs no line, `rome_ships.gd` states it) and an
optional Dictionary `HARBOUR_FAR {region key: max distance}` for a real port whose site sits back from the water, read by
key only (`.get(key, HARBOUR_MAX)`, never iterated): Rome's is `{"baetica": 3}` (Gades, Carthage's Atlantic port). A town
plan's own port cell (`CGrid.port`) still wins when it exists. Result: Rome 27 ports (Arretium and Beneventum gone), the West
37 (Tayasal, Chickasawhay, Barquisimeto, Villahermosa, Valladolid, Atakapa Bayou gone); every start yard, start fleet and
lane port of both packs is still a port. Yards, docking, boarding from the settlement, the AI's home ports and blockade
targets follow the rule; sea trade is a share of income at risk under blockade, so no economy change. Pins moved in both
packs (STATUS). A fleet can no longer dock, be built or be boarded at the dropped towns.

### Lanes at war and legible raids (2026-10-23)

Owner, phone playtest: "The raiding looks great on the supply lines, but right now I cannot tell who is raiding what, so there
isn't really a clear distinction on how I can stop the raid. Countries at war should not trade, so their routes should have a
different color for 'At War' state."

Rule: no trade with the enemy. `CLanes.lane_state` pays neither end of a port lane whose two owners are at war
(`CLanes.at_war(st, id)`, false for an exit, an unowned end or one owner holding both); it pays again at peace. Lane exits are
unaffected. A raid on a lane that pays nothing cuts nothing (no `cuta` / `cutb`, no badge, no chronicle row); the AI's
`_lane_gold` already reads `lane_state`, so it never raids a lane that pays nothing (docs/AI.md unchanged). A war now costs
both sides the trade between them: West pacing moved (STATUS pins); Rome has few such lanes.

View (both map styles): a trading lane keeps the pale dashes; a lane at war is redrawn by `MapOverlay._draw_lanes` over them
in a dull dark red-brown (`COL_LANE_WAR`, about twice as wide, the same dash cut so it covers the pale ones; the overlay holds
the state, the cached coast layer does not); a raided lane stays bold red with a badge "raided by <adjective>" in the raider's
colour on a dark plate ("raided" when the raider is out of sight), and the raiding fleet's pennant carries a small red "raider"
tag under its ship count. A tap with nothing selected on a raided lane or its badge says "The <lane> lane is raided by the <adj>
fleet (<n> ships) at <nearest city>: attack it with a stronger fleet, blockade its port, or make peace."; on a lane at war,
"No trade on the <lane> lane: <A> and <B> are at war."; with a fleet selected the raid order tap is as before. Key rows: Sea
lane (a trade route, its gold paid to both ports), Sea lane at war, Raided lane. The Realm panel adds "Stop a raid: attack the
raiding fleet, blockade its home port, or make peace." while a lane paying us is cut. The chronicle row was left as it is
(naming the raider's fleet size would put it in the event, hence in the hashed state).

### Launches per turn and boarding on arrival (as built, 2026-10-26)

Owner, phone playtest of the Miskito: a port could order one ship a turn, too little for war canoes (tiny, one unit each, a war
party needs one per unit), and getting an army beside a fleet took turns of guessing.

Launches: a ship row may carry `"launch"` (ships of this kind one port launches in a turn, default 1); the war canoe has 4.
`regions[r]["sq"]` is now a list that grows: `CFleet.ship_check` refuses an order when the queue already holds as many ships as
the smallest `launch` among the queued keys and the key ordered, with "launching a ship already" (limit 1: a sloop behind canoes
or a canoe behind a sloop) or "the yard launches N of these a turn". So a queue is one ship of any kind, or up to `launch` of a
multi-launch kind. `end_of_turn` already launched every queued key. The AI's `_build` repeats its one ship order for a
multi-launch kind when it wants transport, while the check passes, the cost fits what is left of its budget and fewer than
`launch` were ordered.

Boarding: `CFleet.boarding_cells(st, fl)` (the passable cells beside the fleet plus the site of every region whose harbour is
beside it) and `CFleet.pickup_cells(st, a)` (the open-sea cells beside the army, or beside the harbour of the settlement it
holds) are pure helpers for the view; both agree with `near_fleet` (tested). The version 6 move order takes an optional
`"fleet"` (id of the faction's own fleet; the view sends x, y of a boarding cell and persist 1): refused up front when the fleet
is not ours, the army is in a battle or a siege, or the fleet could never carry it ("not enough room aboard"). The march rows
carry the fleet as an eighth element and a stored march keeps it as the army's `dest_fleet`. Right after the players' moves
`CFleet.board_on_arrival` (in index order) boards every army with `dest_fleet` that passes `embark_check` (event `embarked`);
one whose march has ended without that forgets the plan (event `board_missed {f, army, fleet}`); the rest march on. A fleet
that sails away meanwhile is not chased: the army walks to the old cell and reports the miss. Optional keys only, no
`CState.VERSION` change. Tests: `campaign_test` `_launches`, `_board_march`.

(2026-10-30) A fleet waits for an army marching to board it. The owner: loading the army took one turn more than it allowed, so the ship sailed to Tortuga empty (the fleets sail first, the armies march after, and `board_on_arrival` came last). Rule: in `cturn.resolve_turn`, `_defer_boarding_fleets` drops from the fleets' moves every fleet that is the `dest_fleet` of an army of the same faction marching this turn (a `move` with `fleet` among the submissions, or a stored march with `dest_fleet`); the voyage is written to the fleet as a stored one (`dest_x`, `dest_y`, `tgt`, `dk`; one already stored to the same cell is kept), so the fleet sails the turn after the army went aboard, with it. Event `fleet_waits {f, fleet, army}` (chronicle: "A fleet of ours waits for an army marching to board it, then sails."). The fleet panel says "Waits this turn for the army to board, then sails." in front of the planned voyage. A direct `embark` order is applied before the moves and is unchanged. The AI never uses `dest_fleet` (it boards with `embark` beside the fleet, `cai.gd`), so its fleets are untouched. No new state field, no `CState.VERSION` bump; the rules hash moves (online players reload between turns). Tests: `campaign_test` "boarding wait".

### Native vessels (as built, 2026-11-01)

The natives' heavier dugouts (campaign side, the ally condition and the measure: `docs/design/campaign_rules.md` "Native
vessels (as built, 2026-11-01)"). Sea sim rows, appended to `sim/sea_types.gd` ROWS after the corbita (index 12-14), so every
older row keeps its `s_type` and every older battle hashes as before:

| Row | len / beam | vmax | turn | guns x gun, range | hull | crew | board | other |
|---|---|---|---|---|---|---|---|---|
| piragua | 18 / 3 | 100 | 110 | 1 x 3, 120 m | 180 | 60 | 160 | rowed, rig 1, reload 8 |
| great_canoe | 24 / 3 | 92 | 100 | none | 260 | 80 | 150 | rowed |
| fire_canoe | 13 / 3 | 95 | 70 | none | 60 | 10 | 60 | rowed, `fire` 1, reload 10 |

All three, and the war canoe, carry `"canoe": 1`: `ST.is_galley` (oars and no guns) excludes them, so the great canoe and the
fire canoe are not Rome's war galleys (no stroke meter, no galley AI or orders bar, no galley drawing): they paddle as the war
canoe does. The fire canoe is a fire ship by her flag (`ST.is_fire`): an O_TARGET / O_BOARD sends her at the mark (M_FIRE),
a rowed fire ship is lit inside `FS_LIGHT_OARS_M` (80 m, where a sailing one lights at `FS_LIGHT_M` 200) and her paddlers
leave her inside `FS_ABANDON_OARS_M` (25 m; `FS_ABANDON_M` 80 for sail): abandoned, a rowed hull slows to 30 % (the crew term
of a rowed ship's pace) and cannot outrun a ship under sail for long. With the sailing distances she was lit too far off and
drifted: over 16 seeds of the "canoes" battle 2 enemy contacts and 2 on her own side; with the rowed distances 5 and 0 (the
European fire ship's numbers do not move; only a row with both `fire` and `oars`). Measured against a sloop hove to 400 m
off: lit at tick 356, alongside at 423. The deck melee's mast cells (`_masts`) and the view's rig read the row's optional `"masts"`
(`ST.masts`: the sloop 1, the brigantine and the fire ship 2, default 3, rowed 0) where they compared the keys "sloop",
"brigantine" and "fire_ship": the compare meant the rig, not a class of hull. The view draws the dugouts as the war canoe
(paddles along both sides, by `len` and `beam`); the overworld miniature is the war canoe's (`MinisLayer.SHIP_LOOK`), the
great canoe 1.35 times larger (`SHIP_SCALE`); `SHIP_RANK` puts the great canoe after the sloop, then the piragua, the war
canoe, the fire canoe. The custom battle's West ship list gains the three. Test: `tests/sea_checks.gd` `canoes()` (in the
sea determinism run): the rows, a fire canoe lit and alongside a sloop, a piragua grappling a sloop, the "canoes" battle
(two piraguas, a great canoe and a fire canoe against a sloop and a brigantine, both sides AI) twice identical with
snapshots restored at 300 and 1200, over 8 seeds the fire canoe lit and the canoes boarding; at equal gold the dugouts board
more than once a battle. The test scenarios set the boarding quality as the campaign does (`cseabattle`: the row's `board` x
the crews' boarding %, `SeaChecks._cu`); the first build's scenario gave every ship a flat 115, which undervalued the dugouts.

**The dugouts close and board (2026-11-01, the sea AI).** The battle AI's think for a ship with `canoe`:
- *Target:* the enemy ship with the fewest defenders (distance + 6 x her boarding strength), not the weakest hull.
- *Board:* when her boarding strength is `CANOE_BOARD_PCT` (100) % of the target's with the defenders' deck bonus (the others
  need `BOARD_PCT` 160), at any range (rowed, as before); otherwise she engages as before.
- *Strength:* `_guns_eq` (the fleet's power for the flight rule and the call on the clock) counts a dugout as a galley (her
  boarders), so a canoe fleet is not "outgunned" by one brigantine and does not flee.
A "swarm" count (every free dugout of the side added to her strength) was tried and dropped: a grapple is one ship to one ship
in this sim, so the swarm sent canoes alone against a brigantine.

Equal gold, `SeaChecks` "canoes_eq": two Itza piraguas and a great canoe (940 gold; gunnery 80, the Itza crews' boarding 115 %)
against a Spanish sloop, brigantine and war canoe (920; gunnery 95, boarding 115 %), layout gauge0, both sides AI, canoe wins:

| Step | 8 seeds | 16 seeds | boardings (8) |
|---|---|---|---|
| The first build's AI | 0 | 0 | 6 |
| + the swarm count | 0 | 1 | 20 |
| + the target by defenders | 1 | 3 | 22 |
| the swarm dropped, boarding at 100 % (as built) | 1 | 3 | 33 |
| + piragua board 160 -> 180 | 1 | 3 | 30 |
| + piragua board 200 | 1 | 3 | 31 |
| + piragua hull 180 -> 200 | 1 | 3 | 32 |
| + piragua hull 220 | 1 | 3 | 27 |
| + great canoe board 150 -> 170 | 1 | 2 | 24 |
| + great canoe board 190 | 1 | 2 | 16 |
| (a reading, not kept: a dugout sends 95 % of her crew across, not `DECK_BOARD_PCT` 75) | 2 | 3 | 22 |

No step reaches the 40-50 % band, so the rows keep their numbers (piragua board 160, hull 180; great canoe board 150) and only
the AI change is kept. Why the stats do not move it: the boarding quality is clamped at 200 in the sim (`s_bq`; a piragua's 160
x 115 % is already 184), hull does not enter a deck melee, and a melee is one ship against one: a piragua sends 45 of her 60 men
across against a sloop's 60 fighting at 125 % on their own deck, and the brigantine's 90. The canoes take the war canoe and
often the sloop, then lose their boarders to the brigantine. The levers left are outside the brief: more than one boarder on a
ship, the 200 clamp, a dugout's share across, or crews.

### Joint boarding by dugouts (as built, 2026-11-01)

The owner's levers for the equal-gold canoe fight (the previous section's open item): two or more dugouts boarding one ship
together, and a larger share of a dugout's crew sent across. Code: `sim/sea_sim.gd` `_join_of`, `_join`, `_join_settle`,
`_charge_men`, `_deck_pct`; the gates in `_contacts` and `_steer` (M_BOARD); `_ungrapple`, `_deck_close`, `_hold_alongside`.

- **Who joins.** A dugout (a row with `canoe`) whose board target is already grappled by a boarder of her own side (dugout or
  not), that boarder's deck melee on (`k_on`), grapples her too when she comes within the grapple reach at the same relative
  speed gate as a first grapple. She is a *joiner* of that melee (`s_join` = the first boarder, hashed in `SHIP_ARRAYS`,
  carried by snapshots): `s_grap` the target, `s_boarder` 1, no melee of her own (`k_on` 0); `EV_GRAPPLE` with `d` 1 ("joins
  the boarding" in the view's log), `stats["boardings"]` and `stats["joins"]` + 1. A player's O_BOARD at such a ship joins the
  same way. A non-dugout never joins (it still cannot grapple a grappled ship). The target and the melee stay the first
  boarder's: one melee per first boarder, the prize is hers.
- **Her men.** `crew x CANOE_DECK_PCT / 100 + troops` enter side 0 of the first boarder's melee: new figures at the free cells
  of the first boarder's deck (rail back, amidships out) while side 0 has free figure slots (`DECK_FIG`), her soldiers with her
  first troop kit, her crew with her own kit and boarding quality (`s_ck_*` x `s_bq`; no captain of her own); with no free cell
  or slot her men are spread over side 0's figures in index order (the remainder to the first). Side 0's morale becomes the
  men-weighted mean of its morale and hers + `DECK_RUSH`; `k2_men0` grows by her men. She lies on the target's other side from
  the first boarder; a second joiner on the first boarder's side a third of the target's length forward, and so on.
- **Losses.** From the first join side 0's losses are pooled (`k_jl`) instead of being taken off the first boarder at once; when
  the melee ends in any way (taken, thrown back, both spent, the first boarder sinking, striking, burning, the battle's end)
  `_join_settle` charges them to the first boarder and each joiner by the men each had in it (the first boarder: her men on
  deck at the first join, `s_jw`), integer shares, the remainder to the first boarder, troops first then crew, and casts the
  joiners off (`s_grap`, `s_boarder`, `s_join` cleared, M_FREE). Losses before the first join were already the first
  boarder's. A joiner that sinks or burns mid-melee is dropped (`k_dw` keeps her men's weight): her men already across fight
  on and her share of the losses is charged to nobody.
- **The dugout share.** `CANOE_DECK_PCT` 95: a dugout's boarding party (first boarder or joiner) is 95 % of her crew (no sails
  to work; `DECK_BOARD_PCT` 75 for every other ship). The AI's strength estimate (`my_b`) counts the whole crew and is
  unchanged; the boarding quality clamp at 200 is unchanged.
- **The pack's target.** A dugout of the battle AI scores each enemy ship by her broadside weight (`guns` x `gun`: the
  brigantine 35, the sloop 16, the war canoe 3) and admits her when the side's free dugout pack (every dugout of the side
  sailing, not grappled, not a fire row or lit, plus its dugouts already grappled to her) has a boarding strength of
  `CANOE_PACK_PCT` (100) % of her defenders with the deck bonus; among the admitted ships the heaviest broadside, ties by
  distance; none admitted: the fewest defenders, as before. So every dugout of a side converges on the same gunned ship and
  the later ones join the first's melee.
- **Limits.** With the scenario's `"deck"` 1 (the outside melee, O_DECK) nobody joins: a dugout waits as before. A joiner
  cannot herself be boarded or joined (she is grappled). No morale hit for a joiner when the melee is thrown back (the first
  boarder's `_repelled` only).

Measured (`SeaChecks`, 8 seeds, both sides AI, canoe wins; `docs/AI.md` 53):

| Step | canoes_eq | canoes |
|---|---|---|
| Before (the fewest-defenders target, one boarder a ship, 75 % across) | 1 | 5 |
| Joining alone (share 75) | 1 | 8 |
| Joining + `CANOE_DECK_PCT` 95 | 2 | 8 |
| ... `CANOE_BOARD_PCT` 60 / 80 / 130 | 2 / 2 / 1 | 8 |
| + the pack's target (as built) | 3 | 5 |

Test: `SeaChecks._joint_boarding` (in `canoes()`).

### Native vessels carry more (2026-11-02)

The owner, as the Miskito: "Requiring a full stack of 12 for the canoes to move a stack of 12 seems unreasonable. The Miskito
not being able to jump to the southern island without 36 canoes if I have 3 armies doesn't work." Every native hull carried one
unit and a port launches a few ships a turn, so a 12-unit army needed 12 canoes. Data only (`campaign/data/west_ships.gd`
`cap`): war canoe 1 -> 3, piragua 1 -> 4, great canoe 2 -> 6 (a 12-unit army boards four war canoes, three piraguas or two
great canoes); the fire canoe 0, the sloop 1, frigate 3, galleon 6, ship of the line 4 unchanged; price, upkeep, build time and
launches a turn unchanged. Nothing else read the old numbers: boarding (`CFleet.embark_check`, `csea.gd`), the fleet card
("men 3/12"), the Board chip ("n of m places taken") and the ship rows' "carries n" all read `CFleet.capacity`. Units aboard a
sunk or taken ship: the existing rule (`CFleet._sink_extra`): when the fleet's remaining ships carry fewer places than the units
aboard, the last-boarded armies are lost whole (event `army_sunk`), so a loaded canoe lost in a fight takes its army with it
(the pre-battle share of the men is the same either way).

In a sea battle the carried men fight: `CSeaBattle.build` gives each hull a share of the men aboard by its places (`troops`),
and the troops defend the deck and join a boarding (`sea_sim.gd` `s_troops`; sea.md "Joint boarding by dugouts"). A piragua
with four units aboard carries about 400 men on top of her 60 crew; before, the same four units needed four hulls. Probe
(`canoe_probe.gd` in the session scratchpad, piragua + 2 war canoes vs a TF frigate with no troops, 24 seeds;
natives' deck troops 0 / 100 each / 400 + 300 + 300): AI-ordered natives win 0 / 0 / 10 of 24, ordered to board 0 / 13 / 20 of
24 (median 90 s / 132 s / 108 s). A full-loaded trio is a real threat to a lone frigate, which is the point of a troop
transport; an escort frigate with troops of its own (the AI's) is not in the probe.

### The sea battle in 3D, stage D1 (as built, 2026-11-09)

Stage D of the owner's decision ("sea battle screen should move into the 3d view as well", 2026-11-09; plan option (b): the sea screen
keeps its scene, sim binding, HUD, controls and co-op, and gains a 3D world). D1 is the playable skeleton behind a flag; the 2D screen
stays the default and every 2D path is as it was. View only: nothing under `sim/`, `campaign/` or `game/net/` changed, no hash moves.

**The flag.** `--sea-view=3d` on the command line (`=2d` forced the flat one until stage D5 removed it) or the web page's `?sea-view=3d`; a test or a shot sets
`SeaBattle.view_3d = true` before adding the screen. `SeaBattle._ready` then builds `game/sea_view3d.gd` (`v3`, a Node3D) instead of its
five Node2D layers and the Camera2D (`camera` is null; `world_to_screen()`, `_world()`, `_pan_px()`, `_zoom_at()` and `_cam_center()`
answer for either view). Everything else on the screen is the 2D screen's: the HUD, the cards, the bar, the book, the Key, the deck
inset, co-op. The sea view never reads or writes `BoardView`'s statics.

**The room.** `game/table3d.gd` (art_pipeline.md "The room's builders") holds the environment, the lamp, the wooden table and the cut slab
as static functions that View3D calls too (v3d_test unchanged). The sea board is the field plus a 300 m margin on the table, its cut
edge the slab shader's resin option (`resin_k`: a cast-resin edge in the depth colour with a lighter meniscus over the MDF foot). The lamp
stands at the opening yaw as in the land battle; no shadows in D1 (S15).

**Water and land.** `sea_water.gdshader` and `sea_land.gdshader` keep their canvas wrappers; their fragments are now functions in
`sea_water_body.gdshaderinc` / `sea_land_body.gdshaderinc` (`sea_water_color(p)`, `sea_land_color(p)`, p the sea point in metres), which
the spatial wrappers `sea_water3d.gdshader` and `sea_land3d.gdshader` call: one flat quad over the board for the water (unshaded, the
display values straight to ALBEDO as the land board does), one a hair above it for the land (alpha where the sim has land). The baked
`fld` / `fld2` / `cells` textures are the same objects: `SeaLook.materials3d()` copies every uniform of the 2D materials into the twins
and `tick()` moves their time, wind direction and strength. Graphics Low is the 2D Low (`hi` 0: the depth colour and a still wash, no
time). `shore_ok()` still holds (water drawn over sim land, never the reverse; tests/sea_look_test.gd, sea3d_test). No swell, no wakes,
no coast mesh or props (D2).

**Ships.** One node set per ship, keyed by her index (`ships[s]`): `game/sea_ship3d.gd` builds the hull once (the 2D screen's seven-point
outline, a galley's six, 1.5 x her length as `VIS`: keel under the water, waterline, hull side, the rail stripe in the faction's colour,
the deck, gunports along both sides, a stern castle for the big sailers with a treasure galleon's gilded, the bowsprit, a galley's bronze
ram, a fire ship's brushwood) and the rig as she changes (`SeaShip.rig`: masts, yards, square sails of 6 x 3 cells per sail braced with the
relative wind and bellied by the drive, the topsail gone under 55 % rig, cells dropped as holes as the rigging goes, a stump from the
second mast on under 30 %, furled on the yards hove to or struck, the sloop's fore-and-aft sail with its boom to leeward) and the flags
every frame (the ensign at the stern and a pennant at the masthead streaming downwind in her colour, white struck, the captor's taken).
The sails are rebuilt when her state changes enough (brace, drive, rig, furled, state) and at most every 50 ms; the transform every frame
from the interpolated place and heading (`_draw_pos`, `_head`: a boarder lies clear of her prize as in 2D), a heel from the drive and
the wind (leeward side down, eased), a sinking hull lowering and rolling over the 6 s until the water plane hides her. `sea_ship3d.gdshader`
is the land's solid shader with a half-Lambert and a tint (a struck prize, a fire ship alight). Galleys have a furled sail and the ram;
the oars, the corvus, wakes, effects, weather, the deck figures and the coast are D2 / D3.

**The camera** (the land's, copied in behaviour; ui.md "The sea camera"). An orthographic Camera3D of its own: the target (a sea point),
yaw, tilt (25-60) and the height of the view in metres, 60 m (one frigate fills a phone) to the field plus the margin (3,000 m at the
default field); the target clamps to the field plus 300 m. `world_at(screen)` is a ray against the sea plane y 0 (the projection
round-trips at 0.0003 px for 4 yaws x 3 tilts and agrees with Camera3D.unproject_position), `project(point, height)` its inverse,
`ship_at(screen)` picks by projected screen distance (22 px or her hull, projected at 3 m), `ships_in_rect()` the box. The opening: the
table turned in quarter turns so the player's fleet is nearest the viewer, the lamp at that yaw, both fleets fitted into the free part of
the screen (`safe_rect()`: not under the top bar, the cards or the orders bar: `SeaBattle.hud_insets()`). Zoom by wheel and pinch, one
finger pans, two-finger twist past 8 degrees turns, three fingers with nothing selected turn and tilt, right drag turns and tilts, Q / E
and Home / End, no inertia (2026-11-11: the camera stays where a drag or twist is let go); the map camera (N, a compass chit: yaw 0, tilt 85, the field; again restores exactly; a turn or a tilt
down leaves it), follow (a chit; a double tap on a ship's card; a drag lets go).

**Orders and HUD on a turned camera.** One ImmediateMesh of ribbons on the water, 0.4 m over it, depth-tested so a ship's hull and sails
stand over them (they lie under the sails), constant screen width (2-3 px, from the metres a pixel): courses with their tacks
(`course_points`), waypoint rings, attack / board / fire-ship / flee lines and rings, the selected ring, both broadsides' arcs and reach
(`broadside_arcs()`: the keel +-256 and `ARC`, range `shot_range`, bright loaded and dim reloading), the grapple lines and ring, in
`SeaKey.col`'s colours. The health and crew bars over the ships and the selection box are drawn on the HUD from projected points
(`sea_marks`). The wind rose turns with the camera's yaw (north where north is); a faint wind arrow lies on the water when the rose is
not on the screen. At 844 x 390 the two chits fit the bar and nothing of the opening fit lies under the cards or the bar.

**The read-only contract** (S13). The view reads `host.sim` every frame and caches no sim; per-ship nodes are keyed by index (`n_units`
never changes); `_rebind` calls `v3.rebind()` (the sails stale, the heel and the follow reset; past events not replayed as before); the
view only calls the pure `drive`, `heading` and `shot_range`. tests/sea3d_test.gd checks that a frame leaves `state_hash()` unchanged,
that a sim run under the 3D view equals one run without any view, and that a rebind rebuilds the sails.

**Tests and shots.** `tests/sea3d_test.gd` (headless): the projection, taps at yaws 0 / 120 / 240, picking, the box, the arcs against
`shot_range`, the order mesh, the map camera, follow, the clamp, the opening fit, the rig (20 % rigging, hove to), a sinking hull, a
struck ensign, the rebind, the hash, the 2D default (D5: the flat screen asked for is ignored), Graphics Low, shore_ok, the layout. `sea_screen_test` and
`sea_galley_view_test` (3D only since D5). `tests/sea_shot.gd` (a window) takes the shots (`--sc=frigates|coast|line|havana|fireship|galleys`,
`--size=`, `--yaw= --tilt= --size-m= --map --follow --select=`) and the frame cost (`--bench=8`).

**Cost on this desktop** (RTX 3070, 1280 x 720, `tests/sea_shot.gd --bench=8`, the battle running at 1 x, mean frame ms / GPU ms / draw calls):

| scene | 3D view | 2D screen |
|---|---|---|
| duel (2 frigates) | 1.34 ms mean (p95 1.59), GPU 0.62, 330 draws | 1.56 (1.82), GPU 0.29, 241 draws |
| line battle by a coast (8 ships) | 2.05 (2.44), GPU 0.65, 357 draws | 3.91 (4.50), GPU 0.45, 506 draws |
| the same, Graphics Low | 2.34 (2.71), GPU 0.70, 385 draws | 4.10 (4.78), GPU 0.47, 540 draws |

The 3D view is cheaper on the CPU than the 2D screen's per-frame `_draw` of hulls and sails (the sails are rebuilt on change, 20 Hz at
most), dearer on the GPU (a 3D scene with the water fragment at full screen: 0.6-0.7 ms), well inside the budget; the Low run is not
cheaper than High here (the water's time-free branch saves little at this size on a desktop GPU; the Tab S7 and the phone are the owner's
device pass, D4).

**Open, what D2-D5 still owe.** D2 the look: the coast mesh and the trees and forts as kit meshes (the land is a flat quad here), ship
models from the Blender specs, the oars, ram blows and the corvus, the water's bob and the wakes, the tabletop pass (S3, S4, S6, S14); D3
effects and weather: the flash and smoke through Fx3D, shot streaks, splashes, hits, fires, the magazine blast, dismasting as a falling
mast, sinking's foam and debris, the grapples as 3D, Weather3D at sea (S7, S8, S12); D4 the default: Quality Auto's measurement in the
sea view, shadows on High, the webcheck, the device pass (the phone and the Tab S7, High and Low), the co-op two-client run with the view
built (`live_e2e` with windowed clients); D5 delete the 2D layers. Known in D1: the gun smoke, flashes, splashes and hits are not drawn
(the audio and the messages still play); the deck inset stays 2D HUD; no wakes; the order lines have no dashes' phase animation; the
follow camera eases at 6 / s with no zoom change; the opening fit makes a 1,400 m duel small (zoom in to read it: the plan's scale risk).


### The sea battle in 3D, stage D2 (as built, 2026-11-09)

Stage D2 is the look, view only, behind the same flag (`--sea-view=3d` / `?sea-view=3d`; nothing under `sim/`, `campaign/` or
`game/net/` changed, no hash moves). The owner's answers of 2026-11-09 fixed two values: **toy scale, 2 x** (`SeaView3D.VIS3 := 2.0`;
the 2D screen keeps its `VIS` 1.5) with oversize flags and masts a miniature's height, and **a live 3D swell** with a resin finish
("moving but still has a resin feel, not so much a realistic one"). Parts 2 and 3 were rebuilt after that message (part 2's gentle bob
became the swell's CPU twin; part 3's models were exported at 1.5 x and re-exported at 2 x).

1. **The coast (S3).** `game/sea_coast3d.gd` builds the land from `SeaLook`'s baked fields (the signed distance, the steepness, the woods'
   noise): a relief mesh on a 10 m grid (20 m on Low) over the field and the board's 300 m margin, cells that touch no land left out,
   the beach rising from the drawn shore (4 m), a cliff where steep (14 m), hills inland (9 m), a skirt with strata down to the slab's
   foot where land meets the cut edge. `game/sea_coast3d.gdshader` paints the 2D screen's own land fragment on it, lit by the painted key
   only and alpha-cut at the drawn shore (so `shore_ok` holds: the water shows wherever the sim has no land, the land never covers sim
   sea; the test checks the relief rises only inland of the drawn shore and no triangle stands over open sea). Trees as cards
   (`sea_trees3d.gdshader`, 600 / 200 on Low, the oblique sheet's palms in the tropics, pines, broadleaf and scrub, 1.8 x oversize like
   the flags); the rocks, Rome's ruined tower and the harbour forts (Havana's Morro and Fuerza, 2 of them in the Havana scenario) as
   `kit3d.res` meshes in one MultiMesh a piece (`kit_mesh3d.gdshader`). Vertex budget 40,000 (the test); measured: the coast
   scenario 10,488 vertices / 18,116 triangles + 123 rocks (32,160 triangles), Havana 9,883 / 17,038 + 2 forts (758). Trees and forts
   cast no shadows (shadows are D4's, High only).
2. **The swell, the ride, the foam and the wakes (S2).** `game/sea_swell3d.gd` is the one place for the balance between resin and motion:
   `TRAINS` (two long trains before the wind: 64 m at 5.8 m/s, 0.85 m high, and 36 m at 4.4 m/s, 0.45 m), `CREST_LEAN`, `GLOSS`,
   `SHININESS`, `SHADE`, `CELL` (the grid's 12 m cell), `TILT_MAX`, and the dev switch `--sea-swell=<0..2>` (web `?sea-swell=`), a
   scale on every height (0 a still resin board, 1 default, 2 lively). The same formula runs in `sea_water3d.gdshader`'s vertex stage
   (a displaced grid of 46,000 vertices on High; no vertex texture reads: the coast damping rides in the grid's COLOR.r, the board edge
   taper in COLOR.g) and on the CPU (`Swell.ride`: a ship's lift, pitch and roll; the foam ring's and the wakes' height), so hull and
   water agree. The fragment is the 2D screen's painted water (depth colours, painted crests, the shelf's turquoise) with the swell's
   slope lighting it and one glossy highlight from the lamp (no sky reflection, no Fresnel, no simulated foam). Foam is geometry (no
   depth texture in the compatibility renderer): a ring per hull at the waterline (`SeaWake.ring_mesh`) and fading ribbon strips from
   28 wake points a ship (every 0.3 s, a wake about 8 s long) plus the bow wave's two moustaches, one ImmediateMesh for all ships,
   rebuilt at 20 Hz, a bubbly tileable strip texture painted in code. Low: the flat quad, no swell, no bob, no rings, no wakes.
   Quality Auto's first-3-s measurement now runs in the sea view (`SeaBattle._quality_measure`, after a 0.5 s warm-up; under 40 fps
   it sets the session Low and `SeaView3D.apply_quality` drops the swell, bob, rings and wakes live).
3. **Ship models (S4).** `tools/battlekit/export_ships.py` (Blender, `-b -P`) builds ten models, the rows whose plans gen_spec.py's
   `ship_parts` / `galley_parts` draw for the overworld (sloop, brigantine, frigate, galleon, ship of the line, war canoe, lembos,
   trireme, quinquereme, Punic quinquereme) as lofted hulls with real sections and sheer (26 stations), deck, bulwark, rail strake in the
   faction's mask class, gunports with muzzles (one, two or three rows), stern castles with windows and gilt, the beakhead and bowsprit;
   the galleys' outrigger rail with oar ports, stern post, bronze ram (and eyes) and cabin; the canoe's dugout with thwarts and a high
   prow. 870-2,470 triangles each (14,438 in all). The models are at the sea screen's size at VIS 2 (dims as `SeaShip.dims`); masts,
   yards and sails are NOT in them (the rig is dynamic), nor are the galleys' oars and corvus. The albedo is a 256 px atlas of
   painted swatches (planks, deck, pale wood, gold, bronze, dark, window) painted in the script with numpy, with a baked ambient
   occlusion in UV2.y (mathutils BVH rays against the model) and the mask class in UV2.x (1.0 none, 0.7 the faction's colour, 0.4 the
   castle a treasure galleon gilds). `tools/battlekit/ships3d_res.gd` packs them into `assets/battlekit_ob/ships3d.res` and
   `ships3d_albedo.png`. Rows without a model (fire ship, piragua, great canoe, corbita, fire canoe) keep `SeaShip.hull`'s procedural
   solid. The land battle's shore ships (`ShipLayer._ship3d`) use the same models as flat triangles (one colour a triangle from the
   swatch under it, the faction's stripe, the key's shade), so there is one ship look; their masts stay the ship layer's. Palette and
   proportions follow the owner's reference photos (OcCre kits in `strategic_command_reference/Ships`, read-only, not copied):
   the Endeavour (profile, stern, bow) for the frigate class and the line (mahogany below a black wale, yellow-ochre topsides, a blue
   top strake as the faction stripe, brass fittings), the Santa Maria (profile, side) for the galleon / nao (the high stern castle,
   the dark wales and ribs, the bulging hull), the schooners (Polaris, Albatros) for the sloop's low hull, the Black Swan and
   the Buccaneer for the brigantine and the pirate hulls (the stern gallery, the gun deck). The look pass that makes them read as
   hand-painted resin miniatures is a separate pass; the material setup (swatch albedo + faction mask + AO) is ready for it.
   Rebuild: `~/.local/bin/blender -b --factory-startup -P tools/battlekit/export_ships.py -- --out DIR`, then
   `godot --headless --path . --script res://tools/battlekit/ships3d_res.gd -- --frames=DIR`, then `godot --headless --import`.
4. **Rome's galleys (S6).** `game/sea_oars3d.gd`: the oar banks as one MultiMesh of a shaft and a blade a galley (5, 8 or 9 a side), each
   sweeping with the 2D screen's rule (rate 5.0 at ramming speed, 2.8 under way above 50 speed, a phase step of 0.55 an oar; the blade
   bites on the pull and lifts on the recovery), held out level and still when resting or struck; the bronze ram and eyes are in the model;
   the corvus (post and plank at the bow) stowed upright and swung down onto the grappled ship's rail (the target's bearing in the ship's
   frame) when `s_grap >= 0`, the ship is the boarder and `tick - s_cv_t >= CORVUS_COOL`, rising again after; a ram blow
   (`SeaSim.EV_RAM`, forwarded by `SeaBattle._events` to `SeaView3D.on_ram`) throws 20 splinters at the rammer's bow (the view's own RNG, a
   pool of 60) and swells both hulls' foam rings for 1.2 s.
5. **The tabletop pass and the budget (S14, S15).** The resin edge over the painted bed is D1's slab; the shelf's turquoise against the
   deep and the painted crests are the baked fragment; the swell adds the resin's gloss; the brass compass for the wind rose is not
   built (the rose is the HUD's 2D control). Order ribbons ride 1.9 m over the water (clear of the swell). Cost (1280 x 720, `tests/sea_shot.gd
   --bench=8`, this machine, a loaded one; frame ms mean / GPU ms): duel High 1.71 / 0.75, Low 1.67 / 0.75, 2D 1.84 / 0.41; line of eight
   High 2.87 / 0.88, Low 2.40 / 0.78, 2D 4.41 / 0.49; D1 (its summary, an unloaded run) duel 1.34 / 0.62, line 2.05 / 0.65, line Low 2.34.
   The first line-battle build cost 5.9 ms CPU (per-vertex swell samples in the wake builder, 20 Hz and a sample a point cut it to
   2.87). Triangles: the water grid about 92,000 on High (2 on Low), the coast 17-18 k, ships 0.9-2.5 k each plus sails; the grid is the
   cost to watch on a phone (a 16 m cell would halve it; CELL is one constant). Shots in `~/.cache/sc_sea2/shots/set_*` (duel, line,
   Havana, galleys, fire ship, coast at both sizes).

Owed: D3 (smoke, flashes, splashes, hits, fires, sinking effects, weather at sea), D4 (the default, shadows on High, the device pass on the
phone and the Tab S7: the swell grid, the 35 MB download), D5 (delete the 2D drawing); the hand-painted resin pass on the models; the
fire ship, piragua, great canoe, corbita and fire canoe models; the brass compass; a shot with the Havana forts at the harbour's mouth; the
swell's painted crests do not follow the displaced crests (the fragment's own trains are separate; a live-eye check at the owner's
desk with `--sea-swell=`).

### The 3D sea view, stage D3: effects and weather (as built, 2026-11-13)

Stage D3 of the 3D sea view (plan items S7, S8 and S12; view only, behind the same flag; nothing under `sim/`, `campaign/` or
`game/net/` changed, no hash or pin moved). Everything is the owner's "toy scale, a live swell with a resin feel, show the weather's look at
sea" of 2026-11-09, in the game's look: miniatures on a resin sea, readable and a little exaggerated.

**The clock and the sources.** `game/sea_fx3d.gd` (`SeaView3D.fx`, a child of the view) reads the sim and the event ring only:
`SeaBattle._events` hands every event to `SeaView3D.on_event`, which starts the effect. Every effect is a function of `gt`, the 2D screen's
own game clock (frame time scaled by the battle speed, frozen on pause; `_age_fx`'s rule), advanced in `update()`. A one-off (a
broadside, a splash, a hit, a blast, a wreck) is a record stamped with its event's `gt`; what it shows is computed from `gt - t0` (analytic
arcs and fades, no per-frame integration); a continuing effect (fire, the plume, a grapple's lines and scuffle, the foam over a sunk
ship, oar splashes, spray) is a function of the sim's state and `gt`. Variation is hashed from ticks and indices (`SeaFx._h`), never a
generator; two views fed the same events at the same clock draw the same (tests/sea_fx_test.gd). A rebind (`v3.rebind()`) clears the
records; past events are not replayed (as before).

**What each event shows** (sim event or state -> effect):
- Broadside (`EV_BROADSIDE`: ship, side, target, hits, shot): at each of the ship's gun ports along the firing side (`guns / 2 + 1`, at
  most 12) a flash (three additive layers, 0.2 s) and three cotton puffs that roll out from the hull, swell, rise and drift down the wind
  (`wind_to * (2 + w_str * 0.03)`, 6 s); one ball a hit or miss (up to 12) flies on a low arc with a tail from the port to its impact over
  `max(d / 450, 0.12)` s, dark for round, grey-brown for chain, a linked pair for chain shot; misses land as splashes scattered round the
  target, hits on its hull.
- Splash: the land's impact water column scaled to the toy ships (`game/impacts3d.gd` `_splash`): seven stacked spheres rising and thinning
  over 1.5 s (a heavier column for round shot), six droplets falling round it, a foam ring spreading over 4 s and a puff of spray; the
  height is the swell's at that point.
- Hit: when the ball lands, seven splinters (boxes) fly out from the struck side of the hull and fall, a dark puff and a small flash
  burst there, and a dark hole with a charred rim stays on the strake (at most 14 a ship, in the ship's own frame so it rides her heel
  and swell); a chain hit throws four pieces of canvas from the rigging instead (no mark, higher up); grape's puff is red.
- Fire aboard (`s_burn`, a lit fire ship; the strength is `s_burn / FIRE_MAX`, at least 0.12): 2 to 8 flame tongues along the deck (a
  fire ship's three more and a third larger), flames up the masts above half strength, glow cards under the biggest, 3 to 9 embers
  rising and drifting downwind, and a plume of 3 to 10 dark puffs rising 16 to 42 m and bending downwind. The tongue is a shader
  (`game/sea_flame3d.gdshader`: a teardrop that leans downwind and flickers with `gt`). `EV_FIRE`, `EV_LIT` and `EV_FS_CONTACT` add a
  flash and a puff of smoke at the moment. The crew's boat (`EV_ABANDON`) pulls away for 24 s.
- Magazine (`EV_BLAST`): a shock ring racing over the water, a fireball of three nested spheres and glow cards (3 s), a pall of eight dark
  puffs drifting off, fourteen pieces of wreckage thrown on arcs that land and float 34 s (the ship is hidden by the view at once, as
  before).
- Sinking (`EV_SINK`, state SUNK): the hull's 6 s settling and heel are D1's; D3 adds a boil of foam and a ring on the water (26 s,
  wider for a blown ship), bubbles breaking the surface round the hull while she goes, nine pieces of flotsam floating 40 s, and a splash.
- Mast by the board: when a ship's rig share (`s_rig / s_rig0`) crosses 30 % downward, her second mast (the only one on a sloop) falls
  over the side in 1.5 s with its yard, lands in the sea with a splash and floats with a heap of canvas, drifting downwind (22 s); the
  rig mesh keeps its stump as before.
- Striking colours (`EV_STRIKE`) and capture (`EV_TAKEN`): the ensign comes down the staff in 1.2 s and the new one goes up in 1.2 s (her
  own colours down, a white flag up on a strike, as the 2D screen's convention; the white one down and the captor's up on a capture;
  `SeaFx.ensign`, `SeaShip.flags` gains a `haul` argument).
- Boarding (`EV_GRAPPLE`, `s_grap`): four grapnel ropes thrown rail to rail over 0.5 s (sagging, a hook at the end), a scuffle of musket
  smoke at the midpoint and flickers of steel (`EV_DECK_SHOT` adds a puff and a flash); the order ribbons' ring and lines stay as the
  readable marker. The deck inset stays. A corvus that comes down (D2) crashes onto the rail with splinters and dust.
- Galleys: oar splashes (a white foam blob and a flick of spray at each blade on its pull stroke, from the oars' own transforms); the
  wakes and the bow wave are D2's.
- Ram, grounding (`EV_RAM`, `EV_GROUND`): a splash at the struck hull or the grounded bow; the ram's splinters are D2's.

**Weather at sea** (S12; `game/sea_weather3d.gd`, `SeaView3D.wx`). The scenario's `weather` string (the campaign's season for a pending
battle, the custom setup's Sky; the same string the sea sim's rules and the HUD chip read; `tests/sea_fx_shots.gd --weather=`) through
`Weather.spec`; a clear day builds nothing.
- The grade, the veil and the lightning: the land's own `WeatherLayer`, on a CanvasLayer at -1 (over the 3D scene, under the HUD, the
  ship bars and the cards), its own screen-space rain off; the strokes lift the water (`wx_flash`).
- Precipitation: one MultiMesh of rain streaks or snow flakes (`weather_precip3d.gdshader`, 5,000 / 6,000 at most, a quarter on Low),
  the volume following the camera target; its fall and wind are scaled with the zoom (`size / 160`, 1 to 12) so a drop crosses the screen
  as fast at 3,000 m as at 100 m; the slant from the sim's wind and the kind's `wind`.
- Fog: the environment's depth fog, CAPPED (`SeaWeather.MAX_FOG` 0.6; by kind `0.8 - fog_m / 1000` within 0.3 to 0.6) and fog banks
  (soft billboards 9 to 23 m over the water drifting downwind, at most 0.22 opaque each, up to 40 in a fog, 10 to 24 in rain and snow,
  kept on Low). **Never a ship hidden:** the sea sim has no sight and the 2D screen draws every ship in every weather (the weather
  rules only shorten the guns' reach, `wx_sight`: fog 100 m, a downpour 150 m), so fog and rain only veil the far fleet and no ship's
  `visible` ever changes (tests/sea_fx_test.gd). The plan's "hide ships beyond the sight rule's distance" has no 2D rule to match.
- The wind on the water: pale streaks running downwind (20 to 150, by the kind's wind and `w_str`; constant on the screen, fading in
  and out), not on Low, not on a clear day.
- The gale: the swell and the hulls' pitch and roll scaled (`Swell.wx_k`: tempest 2.0, storm 1.6, downpour and blizzard 1.35, rain 1.15,
  fog 0.8; the water grid, the CPU twin and the tilt clamp all follow), the water darker (`wx_dark`, 0.15 in fog to 1.0 in a tempest) with
  more whitecaps (`wx_caps`, in a gale, High only) in `sea_water3d.gdshader`, and spray: three white puffs off each moving bow in a
  storm. `Swell.wx_k` is reset to 1 by every sea view's setup.
- Quality: Graphics Low keeps the grade, the fog and banks, a quarter of the precipitation and, in the effects, the flashes, smoke
  puffs, splashes and one flame a burning ship; no balls, splinters, marks, embers, flotsam, ropes, oar splashes, bubbles, streaks, extra
  whitecaps or spray. `SeaView3D.apply_quality` (Quality Auto's mid-battle downgrade) trims the rain and streaks live.

**Budgets.** Six pooled MultiMeshes in the effects node (smoke and haze 640, flames 240, flashes 300, spheres 560, boxes 640, discs 220;
a full pool drops the newest) and two in the weather (rain, banks and spray), no node per effect; records are capped (90 a kind, 260 puffs).
The flash lights of the land (pooled OmniLights) are NOT used: the sea is painted unshaded, a light would light nothing.

**Tests and shots.** `tests/sea_fx_test.gd` (headless, run once with `-- --quality=high` and once with `-- --quality=low`: the High and
Low parts): each event kind starts what it should, the fire follows the sim state, the pools are capped, a frame leaves `state_hash()`
unchanged, two views fed the same events draw the same, the weather (the layer under the HUD, the capped fog, no ship hidden, rain
a quarter on Low, the gale's scale reset). `tests/sea_fx_shots.gd` (a window) takes one case a run (`--case=broadside|hits|splash|fire|
fireship|blast|sink|strike|mast|board|galleys|fog|rain|downpour|storm|tempest|snow|overcast|calm`, `--size=`, `--quality=`).

**Cost** (`tests/sea_shot.gd --bench=8`, 1280 x 720, vsync off, this desktop under other sessions' load (load average 8 to 11, so ±0.2 ms of noise), mean / p95 frame ms, before (an untouched copy at 5001bbe) -> after; `line` is the eight-ship coast battle, "t900" the same after 900 sim ticks so the fleets are firing and the effects are live; the first two rows show nothing yet):

| scene | High | Low |
|---|---|---|
| duel, t0 | 2.24 / 2.58 -> 2.32 / 2.63 | 2.18 / 2.30 -> 2.30 / 2.64 (the before re-run in the same session: 2.31 / 2.74) |
| line, t0 | 3.16 / 4.09 -> 3.34 / 4.33 | 3.04 / 3.43 -> 3.21 / 3.73 |
| line, t900 (firing) | 3.62 / 4.32 -> 4.17 / 5.08 (re-run; first before 3.51) | 3.53 / 4.27 -> 3.77 / 4.55 |

High costs +0.2 to +0.55 ms (gate: +1.5 ms), draws +6 to +8; Low in a fight +0.24 ms (the smoke and splashes stay on Low, so a fight is not free there: "Low not slower" holds only for a quiet sea). The effects node's own CPU is `fx.us_total`.


**Open.** No flash light on the ships (their shader is its own half-Lambert; the smoke takes none either); the splash column is spheres
(a painted miniature's blobs, as the land's); the hole marks are dark boxes on the strake (no decal projection, they ride a sea-going
hull but sit proud of a heavily flared one); a fire's flames sit on the deck plane, none in the sails; the sails do not burn away; the
foam ring and the wake do not know of the splash; the flag's hoist is a straight slide; no device check (the Tab S7's Low path above all).

### A broadside and a hit are seen on every quality (as built, 2026-11-16, view only)

The owner, on a weak laptop at Low: "There is no muzzle flash for the cannons or visuals for successful hits with the cannons." (the audit,
section 2: Low dropped the white core, the ball, splinters, flare and hull hole, the hit was one grey puff and a 0.2 s flash on the hull
side facing the shooter, behind the ship from the far camera, the white smoke buried the flash, a miss splash out-shouted a hit). All in
the existing six pools (no draw call added; `game/sea_fx3d.gd`, `game/sea_view3d.gd`, `game/sea_battle.gd`); no sim state, no hash.
- **Muzzle flash** on every quality: one a gun port (`MUZZLE_LIFE` 0.42 s): a white core in the first 0.14 s, an orange halo that fades
  as embers (Low: halo and core, 2 quads a port; above: 3), the halo at least `FLASH_MIN_PX` 5 px in radius on the screen (capped at 9 m so a
  far zoom does not paint the sea). The smoke starts 0.08 s late and thin (it rises over 0.6 s) so the flash is seen. When the firing
  side faces away from the camera the flash and smoke come from the rail over the deck.
- **The ball** on every quality (Low: one in three), a dark dot with a short streak, at least 1.5 px.
- **A hit**: a flame flare (0.4 s), an orange flash (0.3 s), a dark puff, splinter chips (4 on Low, 7 above; canvas and spars for chain)
  and the struck ship's hull tinted bright for `HIT_GLOW_S` 0.25 s (`SeaFx.hit_glow`, read by `SeaView3D` into the ship's `tint`). The
  persistent hull hole stays Medium and High only. On the struck side when that side faces the camera, else raised to the deck line.
- **A miss** is a smaller (round shot 1.2 against 2.0 before), bluer splash with a thinner smoke (Low: 7 spheres a column, not 11).
- **Sound** (`SeaBattle._age_fx`): when a ball lands, a hit plays `bolt_impact` (the land's wooden thud) and a miss `whoosh` (quiet), through
  `AudioFx` with the cannon's volume and pan rules; no new sample.

### Sailing without tacking (as built, 2026-11-12)

The owner: "The ship battles are frustrating. The tacking mechanics don't work properly and ships end up going in
circles or fleeing very early. I think we should drop the tacking or reduce it severely"; he approved the proposal
below. Sea sim, sea AI and view; nothing under `campaign/` or `game/net/`. This replaces the points of sail, the
navigator and the engagement rule of "Sea battles: the leeward fleet (sea pass 4)" and the fire ship's wait to
windward of N3c; the deployment (`LEE_ROOM_M`, `START_CLEAR_M`) is unchanged.

- **The wind sets speed, never the course.** A ship sails straight to where she is ordered on any heading
  (`_course` is the bearing). Drive by the angle off the wind (`drive`, integers, straight lines between):
  `DRIVE_UP` 55 % dead upwind, `DRIVE_CLOSE` 75 % close-hauled at 45 degrees (`DRIVE_CLOSE_A`), 100 % from the beam
  (`DRIVE_REACH_A`) to dead downwind; the same for every sailing row (the rows' `irons` and `tack` fields are gone).
  Rowed ships ignore the wind as before. The wind still shifts and still blows ships to leeward a little (leeway).
- **Turning is a plain turn rate**: the short way at the row's `turn` (less without steerage way, as before); a turn of
  `TURN_ASTERN` (157 degrees) or more goes to starboard, so a goal wavering about dead astern never swings her back
  and forth. Gone: the no-go zone, tacking and wearing, the way carried through the wind (`TACK_WAY`), the irons push,
  the turn direction kept between steers (`s_tdir`: a goal that moved a unit back across her heading sent her the long
  way round, a full circle; the probe's galleon never reached a point dead downwind), the planned boards (`s_tack`,
  `LAYLINE_M`, the sea-room choice of a board) and the lee-shore rule (`LEE_SHORE_M`: it kept a ship ordered near a
  coast to leeward from ever getting there). Land and shoals are still avoided by the probes (`_avoid`).
- **Arrival**: a sail order is done within 35 m, or when she has passed the point inside her turning circle (`_turn_r`:
  speed over turn rate) with it abaft the beam; she no longer circles a point she cannot turn tight enough to touch.
- **The engagement rule** (`_closing`, beyond her range + 220 m): her range off the target on its windward side when
  she gets there in no more than `WINDWARD_PCT` 125 % of the time to its lee side (distance over her drive on each
  bearing), else its lee side, sailed straight. Gone: the gauge point, the lee-bow approach, the leeward fleet hove to
  in line (`_closing` kind 2, `_beat_reach`, `BOARD_M`, `GAUGE_M`); `HOLD_TICKS` is now only the rallied fleet's hold.
  The AI's sail: full sail, battle sail within 320 m of the enemy with land close ahead. A fleeing ship takes the
  quickest way off the field by her drive (`_escape_goal`; the Skilled fleet's gauge preference is gone). A fire ship
  is lit within `FS_LIGHT_M` on any course and the AI sends her straight at the biggest enemy (no `FS_SERVES` wait).
- **Flight: a fleet fights unless clearly beaten.** The flight rule's fleet judgement also needs the fleet under
  `FL_SPENT_PCT` 70 % of its starting fighting strength (`fl_s0`, `_fl_strength` at setup); and no AI ship or fleet
  turns away (the fleet's flight, a ship's own flight when battered, morale-broken or hopelessly outgunned, a light
  galley keeping clear) in the first `FL_EARLY_TICKS` 2 minutes while its fleet keeps `FL_FULL_PCT` 80 % of that
  strength (`_may_flee`). A ship counts as hopelessly outgunned at three times the enemy's power only under 60 % hull
  or crew (was 75 %). Striking (morale 0, crew or hull nearly gone with an enemy near) is unchanged.
- **The view and the rules text**: the 2D and 3D course lines are one straight dash to the goal (`course_points`, no
  tack point); the ship book's Points of sail page draws the new polar with no no-go wedge and says the wind sets
  speed and not the course, the Ships page gives each sailing row's upwind and close-hauled shares, Full sail says
  "work up to windward", Engaging and Ending say how the AI closes and when it breaks off; the Key's course line.
- **Determinism**: integers only; `s_tack` and `s_tdir` left the hashed ship arrays, `fl_s0` is hashed and
  snapshotted (a script variable). Every sea battle's hash moves (no sea hash is pinned; `determinism_test --only=sea`
  prints the new finals). The campaign auto-resolves sea battles by its own formula (`CSeaBattle.formula_outcome`,
  not fitted to the sim), so no campaign pin moves; fought sea battles in a campaign play the new rules.

Measured with `tests/sail_probe.gd` (kept; the before figures from `--sim=` on a scratch copy of the old sim, not in the tree):

**Reaching an ordered point** (one ship on open water, wind from 090 at 80, a point 600 m off): time over the
straight line at her best speed, mean of five rows (sloop, brigantine, frigate, galleon, ship of the line):

| Off the wind | 0 | 20 | 45 | 60 | 90 | 135 | 180 |
|---|---|---|---|---|---|---|---|
| Tacking (before) | 5.10 (2 of 5 never arrived) | 4.65 (2 never) | 4.79 (2 never) | 3.37 (1 never) | 1.04 | 1.01 | 2.23 (the galleon circled the point) |
| No tacking (after) | 1.91 | 1.65 | 1.39 | 1.24 | 1.04 | 1.01 | 1.00 |

Before, 8 of the 35 orders never arrived (the galleon at 0, 20, 45, 60 and 180 degrees, the ship of the line at 0,
20 and 45) and the 35 made 15 heading reversals; after, all arrive straight, no reversal; mean 3.17 -> 1.32 x the
straight-line time, worst 7.28 -> 1.94 (dead upwind: 55 % speed).

**AI against AI** (72 seeds, each played twice with the fleets swapping sides, the campaign's waters; A the first
fleet; reversals and circles per ship-minute; "early" = ships turning away in the first 2 minutes with their fleet at
80 % or more of its starting strength; "struck early" = struck in the first 2 minutes), before -> after:

| Match-up (A v B) | A wins of 144 | Mean length | On the clock | Reversals | Circles | Ships fled | Early (ships / battles) | Struck early |
|---|---|---|---|---|---|---|---|---|
| frigate v frigate | 72 -> 72 (side 0: 80 -> 90) | 6:08 -> 4:16 | 0 -> 0 | 0.05 -> 0.02 | 0.006 -> 0.009 | 138 -> 144 | 0 -> 0 | 0 -> 2 |
| frigate + sloop, mirrored | 72 -> 72 (side 0: 74 -> 80) | 5:57 -> 4:22 | 0 -> 0 | 0.05 -> 0.02 | 0.007 -> 0.011 | 198 -> 252 | 2 / 2 -> 0 | 14 -> 60 |
| galleon + frigate + sloop, mirrored | 72 -> 72 (side 0: 106 -> 52) | 10:24 -> 4:41 | 36 -> 0 | 0.05 -> 0.03 | 0.008 -> 0.002 | 204 -> 226 | 0 -> 0 | 42 -> 112 |
| 3 sloops v galleon | 0 -> 0 | 6:40 -> 4:20 | 5 -> 0 | 0.04 -> 0.03 | 0.007 -> 0.001 | 404 -> 386 | 21 / 11 -> 0 | 13 -> 74 |
| 2 brigantines + sloop v frigate + sloop | 14 -> 57 | 5:35 -> 3:45 | 2 -> 0 | 0.05 -> 0.04 | 0.008 -> 0.006 | 278 -> 220 | 0 -> 0 | 34 -> 103 |
| ship of the line v 2 frigates | 140 -> 98 | 5:30 -> 2:47 | 3 -> 0 | 0.03 -> 0.02 | 0.005 -> 0.000 | 245 -> 179 | 2 / 2 -> 0 | 34 -> 78 |
| 3 triremes, mirrored (no wind) | 72 -> 72 (side 0: 100 -> 80) | 6:08 -> 8:57 | 2 -> 14 | 0.06 -> 0.04 | 0.007 -> 0.006 | 292 -> 310 | 0 -> 0 | 0 -> 0 |

**A scripted player who engages the nearest enemy and never flees** (side 0) against the AI, the same seeds: the
player's wins of 144, before -> after: frigate duel 72 -> 96, frigate + sloop 80 -> 90, the three-ship fleets 76 ->
70, 3 sloops v galleon 72 -> 72 (the galleon's side always wins), brigantines v frigate 71 -> 104, ship of the line v
frigates 77 -> 97, triremes 104 -> 88; the AI's early flights at full strength 9 -> 0 (all in 3 sloops v galleon).

**Index order** (`--swap`, side 1's ships listed first): the lower-index frigate of a mirrored duel wins 150 -> 178 of
288 (52 -> 62 %); frigate + sloop 152 -> 140 of 288. The duel's edge grew: the two ships now close on the same
symmetric straight lines, so the first ship in the update order fires first more often (`--swap` before 74, after 56
of 144 for side 0).

Reading it: the circling and the orders that never arrived are gone; nobody turns away in the first two minutes at
full strength; battles are about a third shorter (no beat to windward: the three-ship fleets no longer run to the
clock); in exchange more ships strike in the first two minutes (the fight is joined sooner and the light ships stay
in it), and the many-hulled fleets gain on the big ship (brigantines v frigate 14 -> 57 of 144 for the brigantines,
the ship of the line 140 -> 98 against two frigates). The galleys, which never tacked, changed only by the turn rule and the flight bar, and their mirrored battles grew longer (6:08 -> 8:57, 2 -> 14 of 144 on the clock; Rome's corvus lane raids: 4 -> 1 Rome win of 12). Not retuned here.

### Ship collisions and the sea deployment (as built, 2026-11-12)

The owner: "Ships don't seem to try to avoid each other, they just crash into each other and get stuck in the ocean"; and
of the start (his screenshot of the Miskito attacking Tierra Firme off Santa Marta: twenty-odd ships in one file down
the middle of the field, some stacked on each other, the rest strung to the shore): "large fleets are spawned grouped at
the edge of the map. We should group them in depth if they get very wide. Fleets should show up in fleet formation. Also
this makes it impossible for them to attack, as there is no setup time for fleets. We should also add a deploy time for
fleets." Sea sim (hashed, lockstep), the sea AI's steering, both sea views; `campaign/cseabattle.gd` and the custom
setup pass the deployment time; nothing under `game/net/`. Hashes of every sea battle move (none pinned); the campaign's
sea formula is not fitted to the sim, so no campaign pin moves (`pack_test` PASS).

**Why ships jammed (the diagnosis).** Nothing steered round a hull: `_steer` avoided only land and the field's edge,
and the course and engagement orders aimed straight through whatever lay between. Two hulls closer than 30 % of their
two lengths were pushed apart by half the overlap each and both lost a tenth of their speed every tick (`_contacts`);
two ships whose courses ran into each other (friends converging on one point or crossing in a formation, enemies on
reciprocal courses) kept driving into the push, bled their way to a standstill within a second, and at a crawl turned
at a quarter rate (`_turn_rate16`), so they lay locked, each holding the other, until a new order turned one away; the
player's line-abreast slots went to the ships in selection order, so the left-hand ship could be sent to the right-hand
place across the others. At the start `_place_line` strung each fleet in one line abreast 110 m apart whatever its size
(20 ships: 2,200 m, wider than the 1,600 m field of a "we" start) and `_clear_spot` pulled every ship on land or off the
field toward the middle in steps, stacking them on each other (the screenshot).

**Avoidance (`_give_way`, every steer).** A ship under way looks `AV_T` 12 s ahead on the heading she wants: for every
hull near her, the closest point of approach of the two straight runs (she at her speed, at least a third of her top
speed, on the wanted heading; the other as she sails), integers in cm. A pass closer than the clearance (`AV_CLR_PCT`
40 % of the two lengths + `AV_CLR_M` 12 m: two frigates 44 m, two canoes 22 m) is a conflict. Who gives way
(`_gives_way`, the rule of the road): everyone keeps clear of a ship that is stopped, grappled, struck or a lit fire
ship; meeting head on (each within 14 degrees of the other's bow) both turn to starboard; the overtaking ship keeps
clear; crossing, the ship with the other on her starboard side gives way and the other stands on, unless they would
touch within 4 s (then both act). The ship giving way takes the nearest heading in `AV_STEP` 17-degree steps, up to
100 degrees, starboard first head on and crossing, else away from the other, that clears every hull near her and the
land probes (`_probe_clear`); none does: the clearest one at `AV_SLOW` 35 % of her speed (`s_avs`). She goes back to
her course only when it clears by `AV_HYST_PCT` 125 % of the clearance (`s_av`: no weaving between the two). A ship hove
to (or a galley resting) does not steer. **Deliberate contact is kept**: a ship's own boarding, fire ship or ram mark
and any ship grappled to that mark, whoever is coming to board, burn or ram her, friends going alongside the same ship
(joint boarding), and every enemy of a ram galley at ramming speed (she steers off nobody on a run) are never avoided;
a lit fire ship steers for nobody.

**Touching hulls (`_contacts`).** The push is unchanged; the way lost is 2 % a tick between friends (they slide past)
and 6 % between enemies (was 10 % for both). Hulls touching for `UNSTICK_TICKS` 3 s (`s_touch`, `s_tw`; not grappled,
not a boarding or a fire ship at her mark: `_grip`) bear away: her heading within 56 degrees of straight away from the
other, no way lost while she does.

**Formation slots (view).** Line abreast now gives the places across the way to the ships in the order they lie across
it (no two courses cross); line ahead keeps the nearest-first order behind the leader.

**The start formation (`_layout`, `_place_line`, `_start_ranks`, `_start_fix`).** Each fleet comes in at its end of the
layout axis in its order of battle by class (`_start_tier`): the line (frigates, galleons, ships of the line, the big
galleys) in front, the light ships (sloops, brigantines, the lembos) behind, the dugouts, fire ships and unarmed hulls at
the back; a fleet whose whole line fits in one rank stands in one, the line in the middle and the lighter ships out on
its wings. A rank is at most `START_FRONT_PCT` 50 % of the field across; its ships `START_GAP_PCT` 150 % of its longest
hull + `START_GAP_M` 25 m apart (frigates 85 m, canoes 52 m); ranks the longest hull + `START_RANK_M` 50 m apart, every
other one staggered half a place; a fleet too deep for its end (the front rank no nearer the middle than
`START_APART_M` / 2, the rear back to `START_SIDE_M` 120 m from the edge) widens its ranks instead. The rear rank stands
where the old single line stood, so a small fleet starts where it did. The sea-room shifts are unchanged. Then every
ship, in order, must have no land or shoal within `START_LAND_M` 50 m, be 120 m inside the edges, on her own side and no
nearer any ship placed before her than `START_HULLS_PCT` 150 % of the longer hull (an exact distance); one that is not
goes to the nearest place that is (rings of 20 m out to 1,600 m, 16 to 96 bearings; failing that a hull apart). The old
pull toward the middle (`_clear_spot`) is gone. The attacker is not yet put to windward of the
campaign's approach (the layout axis is the coast's, as before).

**The deployment (`PH_DEPLOY`).** A scenario with `deploy_time` (seconds; -1 waits for every Ready) starts in a
deployment, as the land battle does: the clock (`tick`) stays at 0, nothing moves, fires, thinks or judges; the ships
stand in their start formation (the AI's deployment: its order of battle as it came in). A side's zone (`dep_z`,
`deploy_clamp`, `deploy_poly`) is its end of the layout axis from `START_APART_M` / 2 = 300 m off the middle line to
`START_SIDE_M` inside the edges (the scenario's `deploy_zones` may give others). `O_PLACE` (15: unit, x, y, facing or
-1) puts a ship at once: clamped into her side's zone, then on the nearest clear water within 200 m with no land or
shoal within 50 m and no hull within 75 % of the two lengths, else refused; refused outside the deployment. `O_READY`
(13, BattleSim's number, so `Lockstep` passes it as for land) sets the issuer's bit; the battle starts at tick 0 when
every player in `dep_need` is ready (Lockstep keeps it: the players taking part), when the countdown runs out, at once
when both sides are AI. Other orders given meanwhile wait in `pending_orders` for the battle's first step. Hashed
(`phase`, `dep_ticks`, `dep_left`, `dep_need`, `dep_ready`, `dep_z`) only when the scenario has a deployment; script
variables, so snapshots carry them. `form_places(list, kind, side, x, y)` gives the formations' places (integers):
"lines" two ranks by class (the start rule), "abreast" one rank bows to the enemy, "ahead" a column across the field
broadsides to the enemy. The campaign gives a fought sea battle its deployment setting (`settings.deploy_time`, as land
battles; auto-resolved battles none); the custom battle its Deployment pick.

**The deployment in the views** (2D and 3D alike, `game/sea_battle.gd`): the bar under the title, "Deployment 0:45
Place your ships in the blue zone", with Two lines / Line abreast / Line ahead (applied at once to the selected ships,
or the whole fleet when one or none is selected, about their middle) and Start battle (Enter; co-op: Ready, "Ready:
waiting", who is ready and who is awaited); the clock line shows the countdown. Our zone is tinted blue inside the land
battle's brass rule (`BrassRule.band`, the 2D sea's metres; the 3D view draws it on the HUD from projected points), the
enemy's faint red; the Key's new line "Deployment zone". A drag that begins on a ship of ours moves her (a ring shows
where she goes; one of a selected set moves the set, each keeping her place); a tap in the zone with ships selected
places them (one keeps her heading, several take the formation); a tap on an enemy says the battle has not begun. The
orders bar stays (sails, shot, fire set now apply at the start). Wakes are cleared while ships jump. The Ship book's
new page "Deployment" (the start, deploying, keeping clear), the How to play line `sea_5`, the buttons' tips and long
presses (`SeaBook.order_help` `sea_dep_*`, `sea_ready`).

**Fire in one volley (`_gunnery`).** Every broadside of a tick is chosen (reload, target, guns working) before any of
the tick's shot lands, then they land in index order (a ship sunk by an earlier one of the tick is not hit again). The
lower index used to fire first with a full crew and hull while the other answered with what was left.

Measured with `tests/contact_probe.gd` (new; `--sim=` runs an older sim), `tests/sail_probe.gd` (a first-broadside and a
struck-within-60-s column added) and `tests/sea_deploy_test.gd` (new); the before figures from `--sim=` on a scratch copy
of HEAD 12752ac's sim (and of 29e04b4's, the tacking model, for one column), not in the tree:

**Ships sailing through each other's lanes** (`contact_probe.gd` sail: N ships a side placed by the probe on open water, guns held, each ordered across the field; 4 seeds a cell; before -> after):

| Lanes | Ships a side | Hull contacts | Stuck ship-seconds | Never arrived (6 min) | Time / straight line |
|---|---|---|---|---|---|
| cross | 4 | 15 -> 2 | 30 -> 0 | 8 -> 8 | 1.23 -> 1.23 |
| cross | 10 | 374 -> 39 | 688 -> 2 | 21 -> 20 | 1.23 -> 1.23 |
| cross | 20 | 2471 -> 127 | 4889 -> 5 | 43 -> 40 | 1.25 -> 1.25 |
| cross | 40 | 9162 -> 474 | 16996 -> 50 | 100 -> 85 | 1.29 -> 1.23 |
| head | 4 | 67 -> 14 | 101 -> 7 | 6 -> 6 | 1.24 -> 1.24 |
| head | 10 | 505 -> 30 | 929 -> 11 | 14 -> 14 | 1.24 -> 1.25 |
| head | 20 | 1606 -> 52 | 2669 -> 1 | 28 -> 29 | 1.24 -> 1.25 |
| head | 40 | 4937 -> 301 | 8893 -> 51 | 56 -> 69 | 1.24 -> 1.24 |
| point | 4 | 454 -> 17 | 745 -> 4 | 0 -> 0 | 1.47 -> 1.35 |
| point | 10 | 2702 -> 58 | 4964 -> 6 | 6 -> 0 | 1.53 -> 1.33 |
| point | 20 | 7933 -> 533 | 14925 -> 56 | 22 -> 0 | 1.60 -> 1.46 |
| point | 40 | 24080 -> 3665 | 40239 -> 604 | 84 -> 17 | 1.70 -> 1.72 |
| all | | 54306 -> 5312 | 96068 -> 797 | 388 -> 288 | |

**The start** (`contact_probe.gd` start: the sim's own layout for N ships a side of mixed classes on 15 maps x 4 layouts; before -> after):

| Ships a side | Pairs of a side within 1.5 hulls | Hulls touching | Ships within 90 m of an edge | Fleets' nearest ships (m) | Widest fleet (m) | Deepest fleet (m) |
|---|---|---|---|---|---|---|
| 4 | 0 -> 0 | 0 -> 0 | 0 -> 0 | 252 -> 820 | 332 -> 318 | 268 -> 109 |
| 8 | 0 -> 0 | 0 -> 0 | 12 -> 0 | 252 -> 610 | 770 -> 750 | 590 -> 254 |
| 12 | 3 -> 0 | 0 -> 0 | 95 -> 0 | 39 -> 601 | 1210 -> 1166 | 915 -> 392 |
| 20 | 125 -> 0 | 31 -> 0 | 609 -> 0 | 31 -> 562 | 2090 -> 1841 | 1542 -> 658 |
| 30 | 263 -> 0 | 59 -> 0 | 1744 -> 0 | 84 -> 556 | 3190 -> 1184 | 1962 -> 534 |
| 40 | 261 -> 0 | 63 -> 0 | 2945 -> 0 | 77 -> 550 | 4290 -> 1588 | 3034 -> 685 |

**AI against AI** (`sail_probe.gd`, 72 seeds x 2 with the fleets swapping sides, the campaign's waters; before -> after; the tacking model 29e04b4 in brackets where measured):

| Match-up (A v B) | A wins of 144 | Mean length | On the clock | Ships fled | First broadside (s) | Struck in the first 2 min | Struck within 60 s of the first broadside |
|---|---|---|---|---|---|---|---|
| frigates | 72 -> 72 | 4:16 -> 4:18 (6:08) | 0 -> 0 (0) | 144 -> 146 | 76 -> 78 (157) | 2 -> 0 (0) | 0 -> 0 (0) |
| pairs | 72 -> 72 | 4:22 -> 4:10 (5:57) | 0 -> 0 (0) | 252 -> 236 | 70 -> 71 (110) | 60 -> 50 (14) | 60 -> 66 (36) |
| mixed | 72 -> 72 | 4:41 -> 4:36 (10:24) | 0 -> 0 (36) | 226 -> 232 | 69 -> 71 (107) | 112 -> 136 (42) | 142 -> 168 (76) |
| sloops_galleon | 0 -> 0 | 4:20 -> 4:31 (6:40) | 0 -> 0 (5) | 386 -> 395 | 80 -> 82 (157) | 74 -> 62 (13) | 133 -> 114 (56) |
| brigs_frigate | 57 -> 42 | 3:45 -> 4:00 | 0 -> 0 | 220 -> 239 | 69 -> 70 | 103 -> 78 | 114 -> 121 |
| line_frigates | 98 -> 122 | 2:47 -> 3:04 | 0 -> 0 | 179 -> 210 | 79 -> 81 | 78 -> 77 | 127 -> 119 |
| triremes | 72 -> 72 | 8:57 -> 5:35 | 14 -> 6 | 310 -> 276 | 0 -> 0 | 0 -> 0 | 0 -> 0 |

Index order (`--swap`, side 1's ships listed first): the lower-index frigate of a mirrored duel wins 178 -> 160 of 288 (62 -> 56 %; the rest is within two standard deviations of even, and phase-aligning the ships' steering and thinking ticks did not move it: 160 again); frigate + sloop 140 -> 136 of 288. The trireme battles are shorter again (8:57 -> 5:35, 14 -> 6 of 144 on the clock): the galleys no longer jam on each other's hulls. The many-hulled fleets lose some of what the sailing pass gave them (brigantines + sloop v frigate + sloop 57 -> 42 of 144 for the brigantines, the tacking model 14; the ship of the line v two frigates 98 -> 122, the tacking model 140): the volley rule takes away the first-in-index broadside. Rome's corvus lane raids (`sea_lanes_test`, its 24 seeds; the test's seeds raised from 12): Rome won 3 -> 2, corvus boardings 22 -> 29.

**Ships struck early, read again.** The fleets meet as soon as before (the first broadside at 69-82 s, before and after; the rear rank stands where the single line stood, and the AI against AI has no deployment): the struck-early count is a clock effect of the sailing pass (the tacking model's first broadside came at 107-157 s) plus fights that are more abrupt once joined: the ships struck within 60 s of the first broadside were 36 / 76 / 56 (frigate + sloop / galleon + frigate + sloop / sloops v galleon) in the tacking model, 60 / 142 / 133 before this pass and 66 / 168 / 114 after. Not a strike-rule change: with straight courses a whole fleet arrives at once and a light ship meets two or three broadsides in her first minute (a frigate's broadside costs a sloop about a quarter of her crew). Proposals: the AI keeps its light ships behind the line until the heavies are engaged (built 2026-11-13: "Light ships behind the line (as built, 2026-11-13)" below), or the AI engages at its round shot's long range (RANGE_PREF 165 -> 200 m) so the opening exchange is slower; the strike rule itself looks right.

Cost: a 40-a-side AI battle costs 10.6 -> 12.8 ms a sim tick (+20 %; 10 a side 1.05 -> 1.43 ms) on a loaded machine: the look-ahead runs in the 5-tick steer, over the hulls within its reach only.

Open: the attacker is not put to windward of the campaign's approach; a fleet anchored in a crowded bay can still end
up a hull (not a hull and a half) apart; ships that all sail to the very same point still touch there (the formations'
places avoid it); the AI does not reposition in the deployment (its order of battle stands); the fights are abrupt once joined (above; the light ships' half built 2026-11-13, below); the lower-index frigate still wins 56 % of mirrored duels; the start leaves the fleets as far apart as before (the player closes in the deployment, the AI does not); the 3D zone is drawn on the HUD (no brass on the water); on a phone the deployment bar covers the top of the field; no device check of the drag.

### Light ships behind the line (as built, 2026-11-13)

The owner found early fleeing frustrating, and early striking feels the same; he approved the proposal of "Ship
collisions and the sea deployment" (above): the AI holds its light ships behind its line. Sea AI only (`sim/sea_sim.gd`,
`_think` and the `_lt_*` functions); nothing under `campaign/` or `game/net/`, no view file but the ship book's Engaging
page. Only AI sides are touched (`_think` runs for them alone; the light ship's stern approach in `_engage_heading` checks
`ai_sides`), so a ship under the player's orders is never moved by it.

- **Who is light** (`_lt_setup`, once at setup, by the rows' data, not names): a gunned sailing row (not a galley, a
  dugout, a fire ship or an unarmed hull) whose broadside weight (guns x shot, `_bw`) is under `LT_PCT` 45 % of her own
  fleet's heaviest and under `LT_ENEMY_PCT` 34 % of the enemy fleet's heaviest (`lt_on`). Beside frigates a sloop (16
  against 120) and a brigantine (35) are light against frigates; a frigate (120) beside a ship of the line (420) is light
  against a ship of the line; a sloop is not light against brigantines (16 of 35: a sloop is not outclassed by one), nor
  in a fleet of sloops. A fleet with no line (all light) fights as before. Galleys keep the light galley's own rule (R1),
  dugouts the pack's and fire ships theirs.
- **Held** (`_lt_held`): until the lines have exchanged fire (a line ship of each side has fired a broadside: `lt_fx`,
  `lt_t1`) and then `LT_SETTLE` 30 s more, unless a ship of her line is already worn under `LT_FRESH` 75 % hull or crew
  (she is needed now); `LT_WAIT` 60 s after the battle's first broadside (`lt_t0`) at the latest; and only while a line
  ship fights (not fleeing) on each side. Held, she sails for her station (`_lt_station`): `LT_BACK_M` 180 m behind her
  line's middle, away from the enemy's middle, the light ships spread evenly along the line's front (at least
  `LT_SPREAD_M` 70 m apart) in the order they lie across it, so no two courses to the stations cross; pushed back to
  `LT_CLEAR_M` 40 m beyond any enemy line ship's round-shot range; there she takes her line's heading at battle sail.
  Held, the only ship she engages is an enemy of at most twice her broadside inside her own round-shot range; her guns still fire at will at whatever bears.
- **Released**: a fresh enemy line ship (twice her broadside or more, `LT_FRESH` % hull and crew or more, not grappled:
  `_lt_fresh`) is a target only while it is busy with her line (it engages or boards one of her line ships, one of them
  engages it, or it is grappled: `_lt_busy`), and then counts `LT_FRESH_COST` 400 m farther off; a grappled or half-sunk
  enemy counts `LT_PREY` 200 m nearer; enemy light ships as before. At a line ship she sails for its stern (two thirds of
  her range astern of it) to rake, then keeps her broadside on as before. With no target she takes a struck enemy within
  `LT_PRIZE_M` 700 m as a prize (boarding a struck ship takes her at once), else she goes back to her station.
- **Breaking off**: released, under `LT_BAR` 50 % hull or crew, she never targets a fresh line ship, and when one bears
  on her (within its round-shot range + 20 m and in one of its broadside arcs: `_lt_threat`) she goes back to her
  station. The flight rule is unchanged (`_may_flee` and the ship's own flight come first).
- **Determinism**: `lt_on`, `lt_fx`, `lt_t0`, `lt_t1` are script variables (snapshotted) and hashed in every sea
  battle, so every sea hash moves (none pinned). Integers only; every loop in index order. The campaign's sea formula is
  not fitted to the sim: no campaign pin moves (`pack_test` PASS).
- **Not built**: the AI opening fire farther off (`RANGE_PREF` round 165 -> 200 m). On 12 seeds it lengthened the
  frigate duel 4:16 -> 6:02 and frigate + sloop 3:54 -> 6:31 (half as long again) and did not lower the mixed fleets'
  early strikes (18 of 24 either way).

Measured with `tests/sail_probe.gd` (a by-row count of the ships struck within 60 s of the first broadside added) and
`tests/contact_probe.gd` (a new `fight` part: AI against AI to the end, 4 to 20 gunned ships a side of mixed classes in
the sim's own start layout); before = HEAD de935db's sim run as `--sim=` from a scratch copy.

**AI against AI** (72 seeds x 2, the fleets swapping sides, the campaign's waters; before -> after; the tacking model
29e04b4 in brackets where measured):

| Match-up (A v B) | A wins of 144 | Mean length | On the clock | Ships fled | Struck in the first 2 min | Struck within 60 s of the first broadside |
|---|---|---|---|---|---|---|
| frigates | 72 -> 72 | 4:18 -> 4:18 | 0 -> 0 | 146 -> 146 | 0 -> 0 | 0 -> 0 (0) |
| pairs (frigate + sloop, mirrored) | 72 -> 72 | 4:10 -> 3:57 | 0 -> 0 | 236 -> 226 | 50 -> 4 | 66 -> 4 (36) |
| mixed (galleon + frigate + sloop, mirrored) | 72 -> 72 | 4:36 -> 4:23 | 0 -> 0 | 232 -> 272 | 136 -> 82 | 168 -> 128 (76) |
| sloops_galleon | 0 -> 0 | 4:31 -> 4:31 | 0 -> 0 | 395 -> 395 | 62 -> 62 | 114 -> 114 (56) |
| brigs_frigate | 42 -> 42 | 4:00 -> 4:00 | 0 -> 0 | 239 -> 239 | 78 -> 78 | 121 -> 121 |
| line_frigates | 122 -> 122 | 3:04 -> 3:04 | 0 -> 0 | 210 -> 210 | 77 -> 77 | 119 -> 119 |
| triremes | 72 -> 72 | 5:35 -> 5:35 | 6 -> 6 | 276 -> 276 | 0 -> 0 | 0 -> 0 |

Of the 128 mixed-fleet ships struck within 60 s after, 96 are frigates, 30 sloops and 2 galleons: the rest of the gap
to the tacking model is the line's own fight (frigate against galleon and frigate), not a light ship's. The three
unchanged gunned match-ups have no light ship by the rows: three sloops against a galleon is a fleet without a line;
brigantines + sloop against frigate + sloop has none either since the enemy's heaviest must be three times her
broadside (with the bar at half, the frigate's sloop was held and the brigantines' wins swung 42 -> 76 of 144: built at
a third instead); the ship of the line's two frigates are the line themselves.

**A scripted player who engages the nearest enemy and never flees** (side 0) against the AI, the same seeds: the
player's wins of 144, before -> after: frigates 78 -> 78, pairs 62 -> 66, mixed 96 -> 102, the rest unchanged (no AI
light ship); length pairs 4:31 -> 4:35, mixed 4:31 -> 4:24; struck within 60 s of the first broadside pairs 32 -> 48
(the player's own sloop, sent in at once, meets the AI's frigate alone), mixed 144 -> 132.

**Collisions in battle** (`contact_probe.gd` fight, 6 seeds a cell; before -> after): friends' / enemies' contacts at 4 a side 25 / 50 -> 8 / 26, at 10 a side 46 / 49 -> 184 / 42, at 20 a side 172 / 117 -> 374 / 18; stuck ship-seconds 16 -> 0, 12 -> 9, 35 -> 7; mean length 2:36 -> 3:24, 3:27 -> 4:13, 2:36 -> 4:35. The held light
ships close up behind their line, so friends touch more in the bigger fleets (a contact is a pair coming within the
contact rule's distance; the hulls slide past at 2 % a tick); stuck ship-seconds stay low. The first try (every light
ship to one point behind the line's middle) made 1,189 friendly contacts at 20 a side: the stations are now spread
along the line in the order the ships lie across it. The `sail` part does not run the AI and is unchanged (54,306 ->
5,312 of the last pass stands).

Tests: `tests/sea_checks.gd` flight rally: the rally scenario's brigantine is now a second frigate (she waited on her
station behind the frigate, was left nearer the edge and ran off the field before the fleet could rally: 1 of 4; the
rule under test is the rally, which the hold does not touch).

Open: the mixed fleets' frigates still strike fast (the line's fight, not addressed); three sloops against a galleon
unchanged (no line to hold behind); battles of many ships run longer (contact_probe fight, 20 a side 2:36 -> 4:35: more light ships wait out the opening; none on the clock) and their light ships touch each other more behind the line; the stern approach is a straight
course to a point astern, through the target's arcs if she turns; the AI's light ships do not screen against fire ships
or boarders; no device check.

### Sail and blockade (as built, 2026-11-11, view only)

The owner: "On the overworld, it is difficult to 'blockade' a port from the water ... In Rome, simply right clicking on a city moves and blockades exactly like a siege on land. It should be easier to choose a fleet, then right click a city to sail there and blockade it", then "same for landing on the shorelines or docking at your own port".

The rules already had all three arrival actions, so nothing under `campaign/` or `sim/` changed and no state key was added (formats 6 and 8 and every pin unchanged): `fblockade {fleet, r}` and `fdock {fleet, r}` are stored voyages to the station / the dock (`CSea.station_plan`; a dock voyage keeps `dk` and docks on arriving), an `fmove` to a land cell lands everything aboard on arriving (an enemy shore is the opposed landing of `CFleet.landing_defenders` / `_contest`: a sea battle with the shore's docked or guarding fleet first), and a blockade needs no flag because `CSea.update_blockades` is positional (the strongest side at war with the port's owner within `BLOCKADE_CELLS` of its harbour, powers summed per faction). What was missing was the view:

- One helper, `order_voyage(ids, kind, r, c)` in `campaign_screen.gd`, for blockade / dock / land: one order per fleet through `set_station` / `set_fmove`, a toast naming each fleet's arrival ("Blockade La Habana: fleet 900 arrives next turn; fleet 901 this turn. Their power adds at the port"), refusals named with the reason (`blockade_why`: at peace "You are at peace with Spain: declare war to blockade Havana.", a friendly port, no harbour, no station, no way by sea). The same target again takes the voyage back.
- Right-click (desktop) or a tap (touch: a fleet's tap orders at once, as for lanes and docks; the army-style preview does not apply to fleets) on an enemy port with an empty fleet: blockade. A loaded fleet's tap on a port is still a landing; the Blockade button (now "Tap an enemy port": `blockade_mode`) lets a loaded fleet blockade by the next tap. An own or allied port: dock (empty fleet at once; a loaded one after the Dock button, as before). A tap on land: sail to the shore and land (`shore_cell_for`: the cell if it touches the sea, else the region's beach); an empty fleet is told "No army aboard". An army selected and a tap on a sea cell beside one of our fleets: board that fleet (the existing march-and-board, its toast now "March to board fleet N beside the shore: arrives in 2 turns, boards on arriving").
- Reading the intent back (`voyage_intent`): from the plan's orders, else from the stored voyage (a `dk`, a land destination, a sea cell within `BLOCKADE_CELLS` of an enemy harbour at war). The path ends in an anchor (blockade), a quay (dock) or the landing dot, with the label "Blockade La Habana, arrives in 2 turns" / "Land at Cartagena's shore, arrives next turn" / "Dock at Belize, arrives this turn" (`MapOverlay._fleet_path`, `draw_anchor`, `draw_dock_mark`).
- Before sailing: with a fleet selected every enemy port it could blockade shows an anchor, every own or allied port a quay (`port_marks_of`, `MapOverlay._port_mark`), bright when the station is within this turn's sail, dim with the number of turns otherwise (one `CFleet.reach` over 10 turns). Hovering a port (hint bar) or a long press (a toast) says "Blockade La Habana: 2 turns away. Cuts its sea and lane income (120 a turn, you take 48) and its supply in a siege." from `CSea.sea_trade` and the cut and take percentages.
- Groups: with a set of fleets the port tap orders each (`_group_port`); the empty ones (all after the Blockade or Dock button) go, loaded ones keep their orders and are named. Several fleets of a faction all sail to their own station cell off the harbour and their power adds: there is one blockader a port (the strongest side), not one ship.

Open: the label cannot tell a station chosen for a blockade from an ordinary sail ending near an enemy harbour after a reload (it reads the cell); the blockade needs more power than the port's own fleets and the label does not say so; farther shores are not tinted; group Raid and a loaded fleet's tap on an enemy port as landing are as before; no device check. The fleet audit is in `~/.cache/sc_blockade/fleet_audit.md` (not in the docs).

### Reading the sea: rings, blockade strength, warnings, raids (as built, 2026-11-12)

View only: nothing under `campaign/`, `sim/` or `game/net/` changed, no state key, no pin moved (the six 6 x 60 rows are the rules' own, untouched). The owner confirmed four items of yesterday's fleet audit (`~/.cache/sc_blockade/fleet_audit.md`) and added one: "yes add faint rings for 1, 2, and 3 turns", "the blockade strength needs a simple explanation for the player and should be easy to read during overworld play", the danger warned on the path, "we should tap a lane to raid, and it should show how much income is being generated for that raiding vessel", "'Raid' should be greyed out if you are on your own lands". All the reading is in `game/campaign/sea_read.gd` (pure reads of the state; every number is the rules' own function: `CSea._blockade_sides`, `CLanes.lane_state`, `CFleet.plan`, `landing_defenders`, `CStorm.danger`, `CRules.raid_map`'s own condition).

**Range at sea (rings).** With a fleet selected the overlay draws, beside this turn's shading, faint contours for what it reaches in 2 and 3 turns (`MapOverlay.sea_rings`; the 1 turn contour is the shading's own outline) with a small "1", "2", "3" disc on each, at the ring's outermost points up-right and down-left of its centre. The shape is `CFleet.reach` as it is: the trade wind lops the reach of a sailing fleet, a rowed fleet's is round. The reach is computed once per state and fleet (`_sea_reach_cached`, ten turns, the one array the shading, the rings, the port marks and the hover words all read; the port marks used to compute their own each refresh). A loaded fleet's shores reached on turn 2 or 3 are tinted dim with the turn count (`landing_dim`), this turn's stay lit as before. The hint says "rings: 1, 2, 3 turns"; the wind clause only for a fleet that sails (a rowed fleet: "rowed: no wind").

**Blockade strength (plates).** Every port under blockade, or with a fleet at war with it on station, wears a plate at its harbour without hovering (`MapOverlay.plate_layout` / `_draw_plates`, from `SeaRead.blockade_info`): a title ("Blockade: England", "Blockade next turn", "Blockade ends", "No blockade") over a pair of bars, the strongest side at war within `BLOCKADE_CELLS` and the port's own side, each with its number (the sums of `CSea._blockade_sides`; a fleet out of sight counts nothing). Zoomed out under 0.5 a chip "46 v 30"; plates of harbours that lie close are shifted down until none overlaps. The line is "Blockade: England 46 against the port's 30" / "No blockade: your 18 against the port's 30: bring more ships" / "Blockade starts at the turn's end: ..." (the rules set a blockade at the turn's end, so a stronger side on station says it will take hold) and, when a second fleet of ours would tip it, "A second fleet would tip it: fleet 3 (power 20) is about 2 turns away." The port's card (status, with the rule in its tooltip; the details panel `blockade_note` / `blockade_rule` / `blockade_tip`) and the fleet's card (status off an enemy port or bound for one; details `fleet_blockade`) carry the same line, and the rule in one sentence: "The strongest side at war within reach of the harbour blockades it; fleets of one nation add up; it must beat the port's own fleets."

**Danger on the path.** `SeaRead.path_danger(st, me, fl, plan)` reads a planned voyage: it enters a known enemy fleet's zone (a fleet in sight, at war, afloat; red warning segment, a triangle and "enters the Spanish fleet's zone: battle"), crosses a hurricane's cone (`CStorm.danger`; a storm flag and "crosses the storm: damage"), is a contested landing ("contested landing: defenders 40 against your 25", from `CFleet.landing_defenders` and `plan()["contest"]`), or goes round a zone (the planner never enters a zone it can avoid, so the way round is the order: the direct way is drawn faint red under it and the label says "goes round the Spanish fleet's zone (+1 turn)"). A loaded fleet on a path that fights (zone, contested landing or an attack) gets the path tinted orange, the card status "Armies aboard are at stake in a sea battle" and the same words in its details. The order always goes; a toast carries the words. **There is no confirm-the-direct-path tap**: `CFleet.plan` and `execute_moves` always route round a zone (`block_mask`), so a direct path cannot be ordered without a rules change; the warning is for what the plan really does (an attack, a contested landing) and the detour it takes.

**Raid by tapping a lane.** The Raid button no longer picks the richest lane: it says "Tap a lane to raid it" (`raid_mode`) and marks every raidable lane (`SeaRead.raid_marks`: at war with an end's owner; never a lane whose ends are both ours or a friend's; a lane of a nation we are not at war with is marked "needs war" and its tap says "At peace with New Spain: declare war to raid the La Habana - Veracruz lane") with a coin and what the raid pays a turn ("+18 a turn", `CLanes.lane_state` with the fleet as the raider: its `take`), bright within this turn's sail, dim with ", 3 turns". A lane that pays nothing says so ("+0: no trade" for an idle lane without a trade agreement, or at war between its owners). A tap orders `fraid` through `order_voyage(ids, "raid", lane)` (the voyage-with-arrival pattern: "Raid La Habana - Veracruz: fleet 900 arrives next turn: +18 a turn"; the path ends in a coin; the same lane again takes it back); a tap on a bold lane without the button works as before. A fleet raiding shows "Raiding Havana - Veracruz: +18 a turn, cutting Spain 24" on its card (`SeaRead.raider_line`) and its lane's badge says "your raid: +18 a turn" to its owner; the treasury line and the turn report's "raiding +N" were there already.

**The army's Raid stance at home.** `SeaRead.raid_why` ("Raid: only in another faction's land"; "Raid: only in the land of a faction you are at war with"): the stance button skips Raid where it is not allowed (its tooltip says why), `_set_stance6` refuses it (a flash), the region card's Raid button is disabled with the reason, and an army that stands in such land with the stance set (it walked home) drops to the default at the start of the turn with a toast ("One army is back to the default stance"; an undoable stance order, once per state). **Rules check**: in own, allied or peaceful land a raid stance earns nothing (`CRules.raid_map` and `_raider6` need the region's owner at war with the army and no siege); the only effect is `RAID_MP_PCT` on the march points (a slower march), which is the stance's price and not an income bug, so no rule changed and the pins are equal. The AI never sets it there (`cai.gd` raids from enemy regions).

**Small items.** Every voyage label says when it arrives ("Sail, arrives next turn", "Attack the Spanish fleet, arrives this turn", "Join fleet 3, arrives in 2 turns", "Raid X - Y, arrives ..."); one `cancel_voyage(id)` is the bar's Cancel for every kind (the plan's order dropped, a voyage stored from an earlier turn `fcancel`led, a toast "Voyage cancelled"); a new order that takes the place of an earlier voyage says "Fleet 900: replaced the voyage (Sail)."; the fleet hint is shorter, and a toast now takes the hint's place while it shows (the two overlapped in yesterday's shots). The guided campaign's lesson 11 ("Raiding at sea") follows the new button: Raid asks for a lane and the pointer moves to the richest one (`Tutorial._raid_lane_pt`; the lesson text and `tutorial_test` changed).

Open: the stored voyage keeps no intent, so after a reload a raid is read from a sail ending on a lane at war (the label may say Raid for a plain sail to a lane); no confirm-direct tap (needs a rules change); danger counts only fleets in sight and at their last positions (an enemy that sails in during the turn is the sea battle as before); a plate under fog shows nothing for a port out of sight; the plate bars scale to the stronger side (the powers are in the hundreds, the shot's two bars read near equal); group Raid is still one lane for the set by the same tap; no device check. Tests: `tests/campaign_input_test.gd` `_j_reading` (`-- --only=sea` runs the fleet steps alone), `tests/sea_read_shots.gd`.

### Ship models, the second pass (as built, 2026-11-12, view only)

Every one of the 15 rows now has a model of its own, built from a class plan so the roles read in a whole battle (the sloop low and
flush, the frigate lean with one ochre stripe, the galleon short, fat and tall, the ship of the line a wall of three stripes, the
fire ship a tarred hulk; the dugouts, the galleys and the corbita each their own), and a per-class sail plan in `SeaShip.rig()`.
`SeaShip.dims()` takes the model's main-deck height and a taller mast where the model stands over the old slab; the galleys keep the
old freeboard, so the oars and the corvus did not move. The line battle's frame cost rose 0.08 ms on High. Detail, the cost table and
the open items: art_pipeline.md "Ship models, the second pass: a class at a glance (as built, 2026-11-12)".

### Multi-select and formations in the sea battle (as built, 2026-11-10)

View only: nothing under `sim/`, `campaign/` or `game/net/`; a frame of selection leaves `sim.state_hash()` unchanged (`tests/sea_select_test.gd`
checks it). The owner: "How about multi select for the ship battles?" The campaign map's vocabulary (ui.md "Multi-select on the campaign map")
carried over; the 2D and the 3D view share the one code path in `game/sea_battle.gd` (`_tap`, `_box_select`, `_unhandled_input`), the 3D view
only supplying `ship_at` and `ships_in_rect` as before.

**The set.** `selection` stays the array of ship indices, its first the focus (the one the bar's lit buttons read); every old reader still works.
- Desktop: Shift or Ctrl click on a ship adds her or takes her out (`toggle_ship`); a plain click replaces the set; a double click takes the
  whole fleet (every ship of ours under sail that this player commands). Shift + left drag from open water draws the box at once (`_press_shift`);
  a plain left drag keeps panning and selects nothing; a box with Ctrl held (or in add mode) adds to the set, otherwise it replaces it. Esc clears the
  set and ends add mode.
- Touch: a finger held still on a ship of ours for 480 ms (`LONG_ADD`, ticked from `_process` in real time, so a drag cancels it) enters add mode and
  adds her; the release of that press is not a tap. The capsule "Selecting: 3 ships." with Done sits top left beside the cards; in add mode a tap on a
  ship (or her card) adds or removes her, a second tap on the same ship within 0.35 s takes the fleet, and Done, Esc or a tap on open water or an
  enemy ends the mode (that tap gives no order). A long press on open water then a drag stays the box (the 0.35 s `LONG_PRESS`).
- The left column: a tap on a ship's card selects only her; Shift / Ctrl or add mode adds or removes her; a double tap takes the fleet, and when the
  fleet is already the set it centres on her (follows her in 3D), so a lone ship's old double tap is unchanged. The cards of the selected ships wear a
  gold rim (`_rim_on`, restyled only when a card changes), and above the cards a summary line reads "3 ships, 112 guns, crew 340" (the guns row of each
  hull, the live crew) while more than one is selected. Every selected ship keeps her ring and both broadsides' arcs (2D and 3D drew them for all
  already).

**Group orders.** Each is the existing per-ship order once per selected ship, with a hint line saying so: Full sail / Battle sail / Heave to, shot kind,
Fire at will / Hold fire, Hold course, Flee, Douse and Light her through `_orders_all`; a tap on an enemy queues one `O_TARGET` per ship (one `O_BOARD`
each with Board armed or on a struck ship) with "3 ships engage the enemy galleon."; in co-op each goes through `coop.issue()` for the ships this player
commands only, as before.

**Formations** (`formation_slots(mine, tap, kind)`, computed in the view; the sim only ever sees one `O_SAIL` x, y per ship). A capsule at the head of
the orders bar, shown while more than one ship is selected, chooses what a tap on the sea does; the choice (`formation`) is remembered for the battle:
- Line abreast (the default and the old behaviour): across the way from the group's centre to the tap, 70 m apart, centred on the tap, in selection order.
- Line ahead: a column 90 m apart; the leader is the ship nearest the tap and takes the tap itself, the others follow nearest first, each 90 m further
  astern along the leader's course (the line from her to the tap; her own heading when she is within a metre of it).
- As they are: each ship sails to the tap plus her own offset from the group's centre, so the formation's shape is kept.
All slots are clamped 20 m inside the field. Help: tooltips and long-press cards (`SeaBook.order_help` `sea_form_*`), a Ship book page "Selecting", the
How to play line `sea_4`. The Key gains nothing (no new line or colour on the water; the gold card rim is a HUD mark).

**Tests.** `tests/sea_select_test.gd` (standalone; `-- --sea-view=3d`; `--shots=DIR` for the windowed shots): Shift and Ctrl add and remove, a plain tap replaces,
the long press in real frames, the capsule's words, the release not a tap, add and remove by tap, open water and Done ending the mode, the plain drag
panning, the Shift box and the Ctrl box, the double tap on a ship and on a card, the card tap, Shift and add mode on cards, the gold rim, the summary
line, each formation's slots (geometry) and the orders queued (one `O_SAIL` per ship at its slot), engage / flee / hold / full sail / round / fire /
board once per ship, Esc, the state hash, the layout at 1280 x 720 and 844 x 390 (capsule on screen and clear of the bar, nothing squeezed).
Shots: `~/.cache/sc_seasel/shots/select_{2d,3d}_{1280x720,844x390}.png`.

**Open.** No group formation for ships that are not in line to begin with beyond the slot assignment (abreast takes the selection order, not the nearest
slot, so crossing courses are possible); no formation held after arrival (each ship gets a plain course order); the summary line wraps to two lines in
the 136 px column; no device check of the long press.

**The HUD (2026-11-13).** The sea battle's HUD is the land's, with the sea's chips, cards, marks and result table:
`docs/design/ui.md` "The sea battle HUD in line with the land's (as built, 2026-11-13)". The orders bar, the speed capsule, the left card
column, the Leave button and the selection capsule described above are replaced by it (the orders and their handlers are the same).


## Stage D4: the 3D view is the default (as built, 2026-11-13)

Stage D4 of the 3D sea view (plan items S15 and S16's webcheck; view only; nothing under `sim/`, `campaign/` or `game/net/`; no hash moved).
The 3D sea view is what every sea battle gets: campaign sea battles, custom battles, the tutorial's sea lesson and the web export.
`SeaBattle.wants_3d()` now answers true unless `--sea-view=2d` (command line) or `?sea-view=2d` (web) is given; `--sea-view=3d` and
`?sea-view=3d` are still accepted and mean the default. The 2D screen stays as a developer aid until D5 deletes its drawing. A test that must
build the flat screen without the flag sets `SeaBattle.force_2d` (new, next to `view_3d`).

- S15 was built in D2 and D3 (budgets, Low path, shadows on High only, Quality Auto's first-3-s measurement in the sea view, the bench
  `tests/sea_shot.gd --bench=8`); D4 adds no cost. The device pass (a phone and the Tab S7's Low path) is the owner's.
- S16's webcheck: `go run ./cmd/webcheck -url URL -sea [-shots DIR]` loads `?sea-battle=rome&quality=high|low` (a testing aid in
  `game/main.gd`, `_start_sea_test`: straight into a sea battle with the setting's default fleets; `=west` for the West), waits for the
  console line `SEA3D_PROBE drawn=N ships=M of K quality=Q` that `SeaBattle._probe_3d` prints 40 frames in (frames the engine drew, ships shown),
  and checks no shader error; `?sea-view=2d` must build no 3D view. Result against a web export on a scratch server: High and Low each
  "drew 39 frames with 8 of 8 ships shown", `?sea-view=2d` builds none, PASS.
- Tests that follow the default (D5: the `--sea-view=2d` of these tests is gone, they run the 3D view only): `sea_select_test` and `sea_hud_test` took `-- --sea-view=2d` for the flat screen (3D without it);
  `sea_screen_test` checks the view is 2D exactly when `--sea-view=2d` is set; `sea3d_test`, `sea_shot.gd`, `ui_sea_shot.gd` set `force_2d`
  where they ask for 2D. `sea_help_test`, `sea_galley_view_test`, `custom_battle_test` and `battle_screen_test` run in both views.

Open: the device pass on a phone and the Tab S7 (High and Low); D5 (delete the 2D drawing and the flag); the 3D view has no flash light on the
ships (D3 note).

### Sea battles: boarding together, the dead zone and the free broadside (as built, 2026-11-16)

The owner, after a playtest: "2 Spanish galleons easily beat 4 brigadiers with a sloop." and "The larger ships should have a
minimum and maximum fire range. The galleons cannons could not point downward, so a canoe raider that has come alongside them
should be safe for boarding." He agreed to the three rules below ("Agreed with all of your recommendations"); the audit they rest
on is the sea audit of 2026-11-16 (sections 3-6). Code: `sim/sea_sim.gd`, `sim/sea_types.gd`; no new hashed state (the rules read
the existing arrays), so snapshots and the hash layout are unchanged; every sea trajectory with a grapple, a tall ship and a low
craft, or a boarding pack moves (no pinned sea golden; `Net.rules_hash` moves with `sim/`). Test: `tests/sea_rules_test.gd`.

- **Boarding together (pooled boarding, every ship).** `_join_of` no longer asks for a dugout: any ship of the side whose board
  target is held by a friend's melee (`k_on`, the first boarder of her side) grapples alongside and *joins* it as the dugouts
  always did (`_join`: her party, 75 % of her crew, 95 % for a dugout, plus troops, enters side 0 of the first boarder's melee;
  the losses are pooled and split at the end by `_join_settle`). "At once": the thrown-back test (`DECK_BREAK_ATT` 45 % of the
  defenders, after 2 s) waits while a friend under orders to board the same ship, not yet alongside, is within `POOL_M` 150 m of
  her, at most `POOL_TICKS` 10 s from the grapple (`_pool_coming`, `_deck_step`): the first boarder's men hold the rail for her,
  and every party that comes alongside in that window is counted in the test and in the fight. The defenders do not split: one
  melee a target, her whole crew against the pooled boarders (the second ship lies on her other side, `_hold_alongside`). A
  joiner sunk or burnt mid-melee is dropped (her men across fight on, charged nothing); the first boarder sunk, struck or thrown
  back ends the melee and casts every joiner off, as before. Dugouts: unchanged (the window is new for them too). War galleys keep
  their own rules (the corvus) and never join. The 45 % rule
  and the crews are unchanged.
- **The dead zone.** Each row has a deck height class `deck` (`ST.DECK_LOW` 0, `DECK_MID` 1, `DECK_TALL` 2) and
  `ST.DEAD_ZONE_M[shooter][target]` the metres (centre to centre) inside which a shooter's great guns cannot bear: 60 m tall onto
  low, nothing else (tall onto middle, equal classes, lower onto higher: none). `_pick_target` skips a target `under_guns`, so an
  ordered target there is not fired at and fire at will takes the next enemy in the arc. Classes: low = sloop, war canoe,
  piragua, great canoe, fire canoe, lembos, trireme; middle = brigantine, frigate, fire ship, corbita, both quinqueremes; tall =
  galleon, ship of the line. Rome's galleys carry no great guns, so the rule is inert in the Rome pack (their classes only matter
  as targets, and no Rome row is a gunned tall ship). Maximum range: every gunned row already has `range` (sloop 220, brigantine
  240, frigate 280, galleon 270, ship of the line 300, war canoe and piragua 120; chain 80 %, grape 40 %, weather may cut it),
  shown by the selected ship's arcs and the ship book; no row lacked one.
- **Small arms at a craft under her guns.** `_small_arms` every `SMALL_ARMS_TICKS` (2 s): a ship with a dead zone fires her
  crew's muskets and rail swivels at the enemy craft inside it that are sailing and not grappled: crew x her kit's shot % x
  `SMALL_ARMS_PM` 70 / 100000 men (the remainder a roll), shared over those craft, half while she is grappled, a quarter while
  dousing; men only (troops and crew in proportion), morale by the share lost, never hull; `EV_SMALL_ARMS` (a musket sound in
  the view). A full Spanish galleon (300 men, shot 14 %): about 3 men every 2 s; 15 of a sloop's 60 in 10 s alongside.
- **The free broadside.** A grapple silences only the broadside on the grappled side (`_grap_sides`: per ship a bit for the side
  each grappled ship lies on, by the bearing of its centre off her heading, `grap_side`); the other broadside fires at other
  ships as usual. A ship boarded on both sides fires neither; the boarder's free side fires too.

The AI (`docs/AI.md` 90): a low craft going to board a tall ship comes straight in at full sail or stroke (no run under her
stern); a gunned sailing ship whose own party would be thrown back alone counts its free friends near the target as a boarding pack (`_pack_free`, `PACK_M` 500 m), prefers
an enemy its friends are boarding (`PACK_JOIN`), and waits hove to just outside her guns' reach for the pack's last ship while its
own party would be thrown back alone (`_pack_wait`). A keep-off answer for tall ships (`_low_threat`: turn the broadside on a low
craft within `LOW_KEEP_M` 220 m and keep under way) is in the code but switched off (`KEEP_OFF` false): it took 4 piraguas ganging
up on a galleon from 19 to 0 / 72 and so undid the rule it came with. The flight rule is unchanged.

The view: the selected ship's arcs draw the dead zone as a dashed inner arc while an enemy craft it applies to is afloat
(`SeaView3D.dead_zone_shown`, both views); her card reads "Too close" while her engage target is under her guns; the Key's Guns
line and the ship book's gunnery page say the rule; a joining ship's log line ("joins the boarding") was already there.

Measured (`~/.cache/sc_searule/match.gd`, 72 battles a cell: 24 seeds x wind from 0 / 90 / 180, strength 70, open sea; small side
Brethren kit, piraguas Miskito kit; "gang": every small craft ordered to board the same galleon; "stage": they gather 330 m off
her first and go in together). Small side's wins, before -> after:

| Cell | Before | After |
|---|---|---|
| 4 brigantines + sloop v 2 galleons, both AI | 0 / 72 | 2 / 72 |
| ... small side ganging up | 0 | 0 (joins 2.8 a battle; galleons taken 0.08) |
| 4 piraguas v 1 galleon, AI / gang / staged | 0 / 19 / 6 | 0 / 39 / 11 |
| 8 piraguas v 2 galleons, AI / gang | 0 / 1 | 0 / 17 |
| 2 brigantines v 1 galleon, AI / gang | 0 / 0 | 0 / 0 |
| 1 galleon v 1 galleon; 2 quinqueremes v 2 Punic, 4 triremes v 2 Punic | 38; 72; 72 | unchanged, same battles |
| 4 brigantines v 4 brigantines (both Brethren) | 34 | 37 (grapples 0.2 -> 0.5 a battle) |

`tools/balance` plan `sea` (5 layouts x ai / hold x 24 seeds; before `075f5296cf`, after `113c506f0a`): side 0 wins 33 -> 35 %
(no group beyond its interval; hold/ns 4 -> 12, hold/camp 12 -> 21), boardings 149 -> 228, ships lost side 0 / 1 328 / 132 ->
315 / 149, median 4.8 min both.

The three rules do not answer the owner's matchup: the brigantines are middle class (no dead zone), and the galleons' broadsides
(raking a ship that closes bow on, about 25-65 men a broadside) strip their crews before the pack arrives; the parties that reach
her are small and are thrown back (with the keep-off answer on, as first built: 1 / 72 AI, piraguas ganging up 0 / 72). In isolation (all grappled at once, `~/.cache/sc_searule/probe/melee.gd`) 4 brigantines and a
sloop (313 men across) take a full galleon 40 of 40 times, 2 or 3 brigantines never; 4 piraguas (228) 38-40 of 40. The galleon's
keep-off answer (`_low_threat`) took the piraguas from 19 to 0 ganging up; switched off, the three rules give 39 / 72. Open
for the owner: the levers tried (dead zone for tall onto middle at 60 m; `DECK_BREAK_ATT` 30; raking x1; men per round-shot hit
halved) moved the scripted brigantine cells by 0 and the AI cell by at most 5 points; see `docs/AI.md` 90.
### Pirates after the owner's playtest (as built, 2026-11-16)

The owner: "the brethren don't work well at the moment. They raid a city, but can't hold it... there is no income to build even a raiding army." Rules as built (full text in `docs/design/campaign_rules.md` section 13): a human pirate's win at a port is answered Sack or Hold (the outcome's `sack` 1 / 2; no answer holds if it may); an army aboard a pirate fleet docked in its own, a friendly or the marque patron's port refills 8 % + 6 % a level of the port's line building a turn, free; France starts at war with Spain so the marque's +50 % pays against Spanish towns from turn 1. Measured and not built: the sack lump for independent towns and the haven's recruits (the session report). Since 2026-11-19: both are built, an independent town's sack pays `SACK_TURNS_FREE` 8 turns of its income (a nation's town still 3) and a haven recruits 2 companies a turn (campaign_rules.md "The sack pays more, a haven recruits and builds like a town").

### Hurricanes: rarer, smaller, one summer turn, a fixed track with an exact forecast (as built, 2026-11-19)

The owner (playtest): "hurricanes are cool but a new one that covers a large part of the map every turn seems historically inaccurate and a bit hard to play through". Before: 17 storms a campaign (0.74 a season year, but two or three alive at once, a storm at sea on 31.5 of 45 turns, the longest run 30), each 4-6 cells wide, 30-42 cells a turn on a re-rolled heading (a two-heading cone, 12 % swerves); 3.4 ships lost to storms a campaign.

The calendar: a turn is half a year (45 turns is 22.5 years), so a year has one season turn, the summer (even) turn. A storm of two moves would be on the map a whole game year, so (coordinator, same day) a hurricane is an event of ONE summer turn.

Rules (`campaign/cstorm.gd`, numbers in `campaign/data/west_ships.gd`; Rome has no `STORM_BOX`, nothing changes):
- **Season and notice.** `form()` runs at the end of the turn before a summer turn and writes "The season of storms has begun." (event `storm_season`, every year).
- **Frequency.** With no storm alive, one forms with `STORM_FORM_PCT[0]` 50 % (the second value is unread): far east (x 174-186), heading west or west-north-west, so never two in a year or alive together.
- **One turn.** `STORM_LIFE` 1: it is on the map, with its forecast, for its summer turn; it strikes once at the end of that turn (after the fleets have moved) and is gone before the winter turn. No storm is ever on the map in a winter turn. The next can form only at the end of that winter, for the next summer (never on the tick one dies).
- **Size.** Disc radius 7-8 cells (1.0-1.3 % of the 15,467 sea cells); the one move is lengthened to 36-44 cells (`STORM_SPEED` 3600-4400) so the band matters: a storm's whole track is 4.9 % of the sea on average (max 6.1; limit 20 %). The track is fixed (`heading_next`: no rolls, no swerve); over land the disc shrinks a cell.
- **Forecast.** The band the move sweeps is exactly what the strike hits (`in_cone` and `strike()` share one distance). The map draws it (shaded, dashed edge, "next turn"); the news names the waters when it forms ("A hurricane is brewing east of the Windward Islands: ... Next turn it passes off X"). A storm is drawn for the whole turn in which it strikes, so a fleet always has the turn to leave.
- **Effect, unchanged.** In the core (hull 100) a sloop sinks 8 %, a brigantine 12 %, a galleon 35 % (59 % at hull 30), the edge 40 % of that; survivors lose 12-32 hull % and half that crew. Docked ships are untouched, ships in a friendly harbour but not docked take a fifth, ports lose a turn's sea trade in the core, armies ashore 6 %. Ships lost to storms 3.4 -> 0.3 a campaign.
- **AI.** `cai_fleet.gd` already reads `CStorm.danger`, now the exact band: a fleet in it sails out or to a port, nothing is ordered into it; fleets in port stay while a storm is on the map (a storm turn in four). No AI line changed.
- **State.** None added. No `CState.VERSION` bump. An old save with a storm alive finishes it on the new rule; online clients of the old rules are refused by the rules hash. The Brethren story's scripted storm (`cstory.gd _storm`: r 5, life 2) keeps its own life and speed (the script wants it to last two turns, and it forms only when none is at sea); it moves on the fixed track.
- **Measured** (72 seeds x 45, West, all-AI, `~/.cache/sc_hur/hurprobe.gd`, before -> after): storms a campaign 17.0 -> 10.9; a season year 0.74 -> 0.47 (years with none 37 -> 53 %, with two 11 -> 0 %); turns with a storm on the map 31.5 -> 10.9 of 45, the longest run 30 -> 1; ships hit 39.3 -> 8.1 a campaign. Regions at turn 45 by faction, largest moves: f0 12.17 -> 11.39, f2 4.58 -> 5.17, f1 10.58 -> 10.72, f4 6.56 -> 6.86, the rest within 0.3; alive at 45: f5 89 -> 88, f6 99 -> 96, f7 96 -> 94 %.
- **Open (the owner).** 50 % a summer gives 0.47 a year because a storm cannot form for the first summer (turn 0); lower or raise `STORM_FORM_PCT`. Tests: `tests/hurricane_test.gd`.

### Map and grid agree (as built, 2026-11-25, view and tests only)

The owner (a screenshot of a raid on the Havana - Santo Domingo lane, the route ending off Puerto Rico): "it looks like some of the cities dont quite match up with their actual ports ... that is supposed to be Santa Domingo, its way off." `tools/map_agree.gd` (`godot --headless --script res://tools/map_agree.gd -- --pack=west|rome [--out=file.md]`) lists, per region, the painted town (`MapGeo.site`), SITE / PORT / CAMP, harbour and dock cells, the port's distance in cells and whether the painted landmass flood-filled from the town reaches the port cell; per lane the end cells against the towns it names, the drawn curve (`MapView.lane_poly`) over painted land, and where a docked fleet is drawn. Result: no port, harbour, dock or lane end is more than 2.0 cells from its painted town or off its coast (Santo Domingo: port 1.1 cells, both lane ends within 1.1), so no grid data changed (no rules hash change, no `CState.VERSION` bump, pins unchanged).

- The Santo Domingo cause: a lane's last cell is its port, so a tap in the port's harbour water was `overlay.lane_at` of that lane and ordered `fraid` on it; the station of a raid is the lane cell nearest the fleet. `MapOverlay.LANE_END_CELLS` 3: `lane_at` skips a lane for a point within 3 cells of its port end (the exit lane's open-sea end is not a port); the lane's middle is still a lane. The tap in the harbour is a sail to the water there.
- `FleetTap`: `SNAP_WATER` 5 cells (old cells of 20 px; on the 10 px grid the code multiplies by `CGrid.s()`, 10 cells) (water with no open sea this near is a lagoon the rules do not sail, said in words as before); a loaded fleet's tap on drawn land that is a sea or unclaimed cell takes the nearest passable land within `SNAP_SHORE` 4 cells. `tests/coast_tap_probe.gd`: points 4 px either side of every drawn coastline of both maps: drawn water gives a sea cell, drawn land (loaded) a land cell, exempting points with no valid target in reach (unclaimed shores, lagoons: counted and printed). Before -> after: West 345 -> 0 misses, Rome 457 -> 0.
- `Minis.fleet_spot`: a fleet docked at a port is drawn at the town plan's water spot only within `SPOT_MAX_CELLS` (3) of the port's dock cell, else at the dock cell (cell size read from the grid).
- `MapView._sea_at` (lane smoothing) also asks `MapGeo.on_land`.
- Tests: `campaign_test` (the audit's hard mismatches are none in both packs), `sea_tap_test` (8, 9), `town_tap_test` (every marker and harbour mark).

### Coast taps follow the drawn coast (as built, 2026-11-20, view only)

The owner: "It lets you click some areas and not others along the coast, it should be easier, like Rome 2." A fleet tap used the 20 px grid cell under the finger, but the coast the player sees is drawn from polygons (`MapGeo.lands()` + `islands()`), which do not follow the cells. Measured with `tests/sea_tap_probe.gd`, of the drawn water within half a cell of the drawn shore only 60 % (West) / 56 % (Rome) lay on open-sea cells, 31 % / 30 % on land cells (an empty fleet refused, a loaded one ordered to land) and 9 % / 14 % on other water (nothing happened). Nothing under `campaign/`, `sim/` or `game/net/` changed: the order is still an ordinary fmove / voyage to a cell.

- `MapGeo.on_land(p)`: true inside a drawn land or island polygon (bounding boxes cached, rebuilt when `MapGeo.gen` changes). `game/campaign/fleet_tap.gd` (`FleetTap.plan(point, loaded)`) returns `{cell, kind, snapped}` (kind `sea`, `land` or `none`, with `why` for a refusal). It is used by the single tap, the desktop right click (which calls it) and the group tap (resolved once, loaded when any fleet of the group carries an army; an empty fleet in a landing group still stays).
- The rule: (a) the point is not on drawn land and its cell is open sea: that cell, as before. (b) The point is on drawn water but its cell is land or other water: the open-sea cell whose centre is nearest, within `SNAP_WATER` = 3.5 cells (a sea move, also for a loaded fleet; first built at 2.5, widened at the merge: the leftovers were small bays drawn on land cells 2.5 to 4 cells from the sea); none: refused with "Ships cannot reach that water." (a lake, a lagoon, the far ocean). (c) The point is on drawn land and the fleet is loaded: a landing as before (when the cell under it is open sea, the nearest land cell within 1.5 cells is the tapped one; none: a sea move to the cell). (d) The point is on drawn land and the fleet is empty: the nearest open-sea cell within `SNAP_LAND` = 1.5 cells (the player meant the water by that shore), else the old refusal "No army aboard: ...". Ties go to the lowest cell index. Settlement, fleet, lane, dock and blockade taps are handled before, as before.
- A snapped tap is an ordinary sea move (same sounds and toasts); a refusal flashes its words with the refused sound. Telemetry: `fleet_move` carries `snap: 1` when snapped; `fleet_tap_refused` with `why` (`no_army`, `no_water`).
- Measured (the probe's AFTER lines, an empty fleet; share of the drawn water near the shore that now gives a sea destination, counting only water with open sea within 4 cells and not on an other-water cell): West 0.5-cell band 99.7 % (before 60.2 % in open-sea cells), 1.5-cell band 99.9 %; Rome 99.4 % (before 56.0 %) and 99.7 % (at 2.5 cells: 98.8 / 99.6 and 98.0 / 99.2). Over all the drawn water of the band (lakes, the Pacific and the far Atlantic included): West 84.3 % sea / 15.7 % none at 0.5 cells, Rome 82.2 % / 17.8 %; the rest are the bodies no ship reaches. Test: `tests/sea_tap_test.gd`.

### The index-order edge (as built, 2026-11-26)

Open since 2026-10-24 (STATUS, the Rome navy line): with identical fleets on mirrored starts, the side whose ships are
listed first won more (sea_probe `--swap`: 2 in 3 of the trireme battles then, 62 % of the frigate duels after the
sailing pass, 56 % after the volley rule of 2026-11-12). Sim only (`sim/sea_sim.gd`); nothing under `campaign/` or
`game/`.

**Measured before** (HEAD 4a74b9b; `sea` plan, 5 layouts x 2 modes, 72 seeds a cell, each played as listed and with
`--swap`): the lower-index side won 49.2 % pooled (ai 49.7, hold 48.8; every cell 46-55 %), the frigate duel 47.9 %,
four triremes a side 52.1 %. The win-rate edge the older measurements saw is no longer there: the volley rule
(`_gunnery`, every broadside of a tick chosen before any lands) took it out. What was left was the sim still
depending on the order: the same battle with the ships listed the other way had another winner in 31 % of the plan's
battles (54 % under the AI, 9 % with side 0 hove to), 88 % of the frigate duels and 56 % of the trireme battles. A
player who happened to be side 0 did not win more, but the battle he got was a different one.

**The places that favoured an index** (found with `tests/sea_swap_probe.gd`: each battle played both ways, every ship
compared with her own self every tick; the first tick and field that differ):
- **The thinking and steering cycles by index** (`(tick + s) % 10`, `% 5`): ship 0 thought at tick 0, the enemy's
  first ship at tick 9, so the side listed first reacted up to 0.9 s sooner. Every battle differed from tick 1. With
  only this left (`dbg_off` 2): 120 of 120 AI battles differ, 31 of 120 (26 %) change winner.
- **Every per-ship loop in index order**: the broadsides of a tick landing (and their hit rolls drawn from the RNG)
  in index order, the contact pushes, the boarding claims (who grapples first in a mutual boarding), rams, fires,
  small arms, strikes. With only this left (`dbg_off` 1): 116 of 120 differ (typically at the first broadside, the
  hulls after the hit rolls), 59 of 120 (49 %) change winner.
- Order effects inside a tick, which the fix also removes: contact pushes applied one pair at a time (the first pair
  moved a ship before the next pair was measured; 25 of 360 winners change with the old way back, `dbg_off` 8),
  strikes one by one (a ship that struck first was no longer "an enemy near" for the next; no winner changed in 360,
  `dbg_off` 4), the fleets' judgements always side 0 first (none changed, `dbg_off` 16).
The win-rate shares of these are within noise at 72 seeds, as is the edge itself; the share of the battles each
changes is the measure above.

**The fix.**
- A ship's place in the cycles is her place in her own side's list (`s_rank`): both sides' first ships think on the
  same tick, both second ships the next, and so on.
- The tick's order (`ordr`, rebuilt at each step): the ships rank by rank, the two sides' ships of a rank together, the
  side going first by `_first_side()`, a hash bit of the tick and the seed (neither side holds it). Every rule that runs
  over the ships (orders aside: those keep (tick, player, seq)) runs in this order, so the RNG is drawn in the same
  order too, whichever side is listed first.
- Contacts: every pair's push is worked out from the places at the start and applied together; a ship's touching
  partner is the nearest one. Strikes: every ship's choice made on the same second's state, the colours come down
  together. The fleets' judgements: the side first by `_first_side()`.
- Deterministic and lockstep-safe: integers, the order a function of the tick, the seed and the sides; `s_rank` and
  `ordr` are script variables (in the snapshot), not hashed (both are rebuilt from hashed state). `static var dbg_off`
  (measuring only, never set in play) switches the parts off by bit for the probes (`sea_probe --dbg=N`,
  `sea_swap_probe --dbg=N`); 31 plays HEAD's battles exactly (72 of 72 ns winners both ways).

**After** (the same 72 seeds a cell): every battle plays tick for tick the same with the ships listed either way, so the
lower-index side wins exactly 50 % and no winner changes:

| Cell | side 0 wins as listed, before | with `--swap`, before | lower-index before | winner changes before | after (as listed = swap) | winner changes after |
|---|---|---|---|---|---|---|
| ai ns | 33 / 72 | 36 / 72 | 48 % | 39 / 72 | 33 / 72 | 0 |
| ai we | 44 / 72 | 37 / 72 | 55 % | 39 / 72 | 45 / 72 | 0 |
| ai gauge0 | 36 / 72 | 39 / 72 | 48 % | 37 / 72 | 34 / 72 | 0 |
| ai gauge1 | 33 / 72 | 37 / 72 | 47 % | 38 / 72 | 36 / 72 | 0 |
| ai camp | 40 / 72 | 39 / 72 | 51 % | 41 / 72 | 36 / 72 | 0 |
| hold ns | 13 / 72 | 14 / 72 | 49 % | 9 / 72 | 13 / 72 | 0 |
| hold we | 19 / 72 | 18 / 72 | 51 % | 3 / 72 | 19 / 72 | 0 |
| hold gauge0 | 23 / 72 | 23 / 72 | 50 % | 6 / 72 | 22 / 72 | 0 |
| hold gauge1 | 8 / 72 | 11 / 72 | 48 % | 5 / 72 | 14 / 72 | 0 |
| hold camp | 8 / 72 | 14 / 72 | 46 % | 8 / 72 | 9 / 72 | 0 |
| pooled | | | 49.2 % +- 2.6 | 225 / 720 | lower-index 50.0 % | 0 / 720 |
| frigate duel (ns, we, camp) | 106 / 216 | 115 / 216 | 47.9 % | 189 / 216 | 113 / 216 | 0 |
| triremes 4 a side (ns, gauge0, camp) | 121 / 216 | 112 / 216 | 52.1 % | 121 / 216 | 73 / 216 | 0 |

The plan's ordinary cells (as listed): no cell moved beyond its interval (side 0 wins above; battle length and
boardings within noise). The trireme battles on the ns layout went 44 -> 20 of 72 for side 0 (gauge0 33 -> 34, camp
44 -> 19): that is the mirrored start, not the index (the start is a reflection, so the rule of the road's
starboard turns and the wind's side fall differently on the two fleets); it was hidden under the order before. Open:
the side edge of the reflected start in galley fights.

Cost (a bench outside the tree, old and new sim in one process, 40 a side, AI v AI, 3,000 ticks x 3 seeds x 2): 15.8 -> 15.2 ms a tick (within noise on a shared machine).

Tests: `tests/sea_swap_test.gd` (new: 19 mirrored battles, fleets on every layout under the AI and hove to, galleys,
dugouts with a fire canoe, fire ships, must play alike tick by tick both ways); `tests/sea_swap_probe.gd` (new, the
probe). Every sea battle hash moved (`determinism_test --only=sea` finals, old -> new: frigates 680db9d8 -> 82db9ada, sloops_galleon c0380bbb -> 455ffc7c, boarding 1425562a -> 9e9dbf53, upwind 0a586bbb -> 714ccfef, downwind 97c20b85 -> 4105a7f5, coast d2cda710 -> 72c72915, melee e2269075 -> d241f85f, fireship 08854f71 -> 2c8d5e46, flight 0987aec7 -> 4581fa77, galleys 262b8656 -> 783ba548; printed, not pinned); the campaign auto-resolves sea battles by formula, so no campaign pin
moved). The flight rally check (`tests/sea_checks.gd`) rallied in 1 of its 4 seeds after the change (3 before): it runs
8 seeds now, 2 at least (3 of 8).

### The side edge of the reflected start (as built, 2026-11-26)

Open since the index-order edge closed the same day: with the ships acting in an order no side holds, four triremes a
side under the AI still lost about 7 in 10 mirrored fights from side 0's place (ns 20 of 72, we 17, camp 19; the
gauge layouts fair). Sim only (`sim/sea_sim.gd`); nothing under `campaign/` or `game/`.

**Why.** Every start is a reflection: the two lines stand at the same places across the field, side 0 looking north
(or east), side 1 south (or west), so what is a ship's starboard hand for one fleet is the other fleet's port. A sim
with a hand (a rule that prefers starboard over port, or a rounding that prefers north or west) plays the mirror image
of a battle otherwise, and the reflected start hands the edge to one place. Found with `tests/sea_mirror_probe.gd`: an
open-sea battle from an exact mirror-image start (the wind held from dead east), each ship compared with her twin
every tick; the first field that stops being a mirror image names the rule. At HEAD the fleets parted at tick 1.
The hands, in the order the probe met them:
- **The ram set-up on the keel line** (`_ram_heading`): a galley dead ahead of her mark (two fleets meeting square
  on, as the ns and we lines do; never exactly on the gauge layouts' slanted axis, which is why those were fair) set
  up on the mark's starboard beam, both fleets alike. The main share: with only this rule put back
  (`dbg_side` 1) the winner changes in 17-28 of 72 battles a cell and side 0 drops to 18 / 32 / 25 of 72 (ns / we /
  camp); at HEAD, making only this rule even took the four-trireme cells from 20 / 17 / 19 to 33 / 43 / 34.
- **Rounding**: a ship's heading read as `s_h16 >> 4` (a turn to port came out half a unit farther round than the
  same turn to starboard) and every `>> 12` of a signed product (a way north or west a unit longer than the same way
  south or east). Now `heading()` rounds to the nearest unit (a half to the even one) and `_r12()` rounds half away
  from zero, in every moving, aiming and steering sum of the battle (the land generation and the deployment helpers
  keep theirs). Alone a unit a tick; amplified by the fight, it decided the open-sea battles.
- **The rule of the road** (`_gives_way`, `_give_way`): head on both turned to starboard; crossing, the ship with
  the other on her starboard side gave way; two ships abreast fell through to that crossing rule. With it put back
  (`dbg_side` 4) the winner changes in 14-17 of 72.
- **A turn nearly astern** (`_move`, TURN_ASTERN or more off) always went to starboard (`dbg_side` 2: 12-15 of 72).
- Ties met less often: a ship blocked dead ahead tried starboard first (`_avoid`), the engage rule's two headings
  alike in score took the one with the target to port, a boarder or fire ship coming up dead ahead or astern of her
  mark lay on its starboard side (`_hold_alongside`, `_fs_alongside`).
The last agent's reading ("the starboard turns of the give-way rule and the wind fall differently on the two fleets")
was half right: the hand, yes, the give-way rule a smaller part of it; the wind no part (holding the wind at 10 %
strength changed nothing; oared craft feel it only as leeway).

**The fix: no hand.** Each choice is now made by the geometry, which the mirror image reflects too:
- `_free_hand(s, x, y, h)`: the side of a line to take when nothing else chooses: away from the nearest other hull
  under way within 400 m, else toward the field's middle, else a hash bit of the tick and the seed (`_tie_bit()`,
  another bit than `_first_side()`'s; never the side or the index).
- The ram set-up on the keel line: `_free_hand` (so a line's ships spread to their own outer beams instead of
  crossing each other's bows); off the line the side she is on, as before (the exact sign of the product, not the
  rounded metres).
- Who gives way: head on both; much the same way the one astern, abreast both; crossing, the one that would come to
  the crossing of the two courses later (her way there over her speed against the other's), at the same time or on
  courses that do not meet ahead of both, both. The heading she takes: head on, away from the side the other lies on
  (dead ahead `_free_hand`); crossing, toward her side (passing astern of her); else away from her.
- A turn nearly astern: round by the side away from the nearest hull (`_free_hand` on the line of her goal, so her own
  turn does not flip it and a goal wavering about dead astern does not swing her).
- Blocked dead ahead: first to the side with more clear water (`_clear_run` at 20 degrees each way), alike
  `_free_hand`. The engage rule's tie: the heading on `_free_hand`'s side. On the keel line alongside: `_beam_of`.
- Deterministic and lockstep-safe: integers, no new state (every choice a function of hashed state, the tick and the
  seed). `static var dbg_side` (measuring only, never set in play) puts the old hands back by bit (1 the ram set-up,
  2 the astern turn, 4 the rule of the road) for `tests/sea_side_probe.gd --side=N`.

Now a trireme battle from the exact mirror start stays a mirror image tick for tick until the first missile volley's
RNG draw (tick 861) and only diverges by chance after; so do the mixed Roman fleet and the dugouts
(`tests/sea_side_test.gd`). The sailing fleets part earlier, by a unit of place (a frigate pair at tick 300): at
their first RNG draw too, a wind shift (below); their plan cells are fair.

**Measured** (`tests/sea_side_probe.gd`, both sides the AI, the same fleet each side, sea_probe's scenario by seed,
72 seeds a cell; side 0 wins of 72, before -> after; the interval of 50 % is 26-46; mean battle length):

| Fleets | Start | side 0 wins | length |
|---|---|---|---|
| trireme 4 a side | ns | 20 -> 31 | 322 -> 342 s |
|  | we | 17 -> 38 | 400 -> 406 s |
|  | gauge0 | 33 -> 38 | 336 -> 338 s |
|  | gauge1 | 39 -> 39 | 339 -> 338 s |
|  | camp | 19 -> 27 | 324 -> 358 s |
| trireme 2 a side | ns | 51 -> 36 | 315 -> 338 s |
|  | we | 47 -> 31 | 396 -> 406 s |
|  | gauge0 | 33 -> 34 | 242 -> 239 s |
|  | gauge1 | 34 -> 32 | 247 -> 240 s |
|  | camp | 31 -> 29 | 327 -> 353 s |
| trireme 8 a side | ns | 50 -> 28 | 437 -> 417 s |
|  | we | 47 -> 32 | 457 -> 440 s |
|  | gauge0 | 40 -> 33 | 396 -> 438 s |
|  | gauge1 | 37 -> 40 | 405 -> 427 s |
|  | camp | 44 -> 28 | 410 -> 392 s |
| quinquereme + 2 triremes + lembos | ns | 14 -> 34 | 424 -> 389 s |
|  | we | 25 -> 34 | 466 -> 484 s |
|  | camp | 25 -> 31 | 421 -> 409 s |
| 2 Punic quinqueremes + 2 triremes | ns | 20 -> 38 | 422 -> 325 s |
|  | camp | 20 -> 26 | 436 -> 366 s |
| 3 piraguas + 3 war canoes | ns | 28 -> 39 | 630 -> 658 s |
|  | we | 32 -> 32 | 689 -> 760 s |
|  | camp | 28 -> 36 | 634 -> 720 s |
| 2 great canoes + 2 war canoes | ns | 49 -> 36 | 620 -> 631 s |
|  | camp | 52 -> 31 | 660 -> 682 s |

Before, cells were off both ways (the hand favoured side 0 with 2 or 8 triremes and the great canoes, side 1 with 4
and the mixed fleets: pooled over the ns, we and camp cells 619 of 1368, 45 %, the errors cancelling); after, every
cell is inside 26-46, pooled 617 of 1368 (45 %: ns 48 %, we 46 %, camp 41 %). The pooled lean to side 1 is the waters,
not a hand: the campaign's coasts (`camp`) are not placed symmetrically (more coasts to the north and west, the we
start chosen when there is one), and the we start puts side 1 to windward (oared craft feel only leeway). **The
weather gauge for an oared fleet** is worth nothing by design (drive 100 % on every heading; the wind is leeway only):
the gauge cells, 6 of them, 216 of 432 for side 0 before and after.

The plan (`sea`, 72 seeds a cell, the sailing fleets; `tools/balance/table.py`): no cell moved beyond its interval;
side 0 wins ai ns 33 -> 39, we 45 -> 43, gauge0 34 -> 32, gauge1 36 -> 40, camp 36 -> 42, hold ns 13 -> 14, we 19 -> 17,
gauge0 22 -> 25, gauge1 14 -> 10, camp 9 -> 10; the median battle 4.8 min both; boardings 635 -> 699 over the 720
battles (+10 %, inside the combined interval; most in hold we 85 -> 112, hold gauge0 88 -> 107), groundings 78 -> 71.

**The flight rally** (`tests/sea_checks.gd`, the AI side flees and is let go; `tests/sea_rally_probe.gd` over 72
seeds, an older sim from a copy of the project): rallied 32 of 72 before the index change (e56e4be), 27 at HEAD, 31
after this change: about 2 in 5 throughout. The check's "3 of 4 before, 1 of 4 after" was four seeds' chance, not
the index order. The check now runs 16 seeds and wants 3 (under 3 % to miss by chance at 2 in 5).

**The corvus count** (`determinism_test` "sea galleys over 6 seeds" read 0 corvus after the change, 7 before): the
corvus was still used; the count missed it. The design's rule is that any grapple a corvus ship makes is a corvus
boarding (`EV_GRAPPLE` b 1, a corvus melee), but `stats["corvus"]` was counted only when `_corvus()` dropped the
bridge (an enemy within reach at a relative speed up to `CORVUS_REL`), not when the ordinary boarding rule grappled
first (her mark stopped or slowed to 150 or less by another ship's blow, any relative speed; under 360 otherwise), and
the corvus ship is in board mode, so that rule runs before `_corvus()` in the same tick. In the 6-seed scenario the
new approach (the ram set-up spreading the lines to their outer beams) has the quinquereme come alongside a trireme
just stopped by a ram (8 drops by the events over the 6 seeds, all through that rule) instead of ramming first and
dropping through `_corvus()` (7). Now the count is kept in `_grapple` (every grapple with the corvus), so it reads what
the design calls a corvus boarding; the stats are not hashed. Measured on Roman against Punic quinqueremes (2 a side,
`tests/sea_corvus_probe.gd --ships0=quinquereme:2 --ships1=quinquereme_p:2 --seeds=36`, each seed both ways: 72
battles a start; drops counted from the events in both sims, so before and after count alike; before: the project at
a4e77f2): ns: the corvus side won 57 -> 59 of 72, drops 1.80 -> 2.05 a battle, the corvus ships' rams 42 -> 54; camp:
55 -> 53, 1.69 -> 1.94, 36 -> 46. Not lower: the approach still brings the corvus ship in and the bridge drops on
either hand. The approach was not changed for it, so the side cells were not re-measured.

**The co-op test** (`tests/sea_checks.gd` `lockstep_coop`, run by `lockstep_test --only=sea`): its scripted battle
ended at frame 332 with the change (376 before), before player 1's re-admission (frame 344) and 32 frames after the
joiner (60 wanted). The AI's frigate and galleon now start 200 m farther off (y 360 and 200, were 560 and 400): the
battle runs to tick 7675 (side 1 wins), every scripted step happens (gift, refused order, pause, 4x, drop at 304,
back at 348, the deck melee, the fire ship) and the joiner compares 1820 frames from frame 300. The checks and their
thresholds are unchanged.

**The frigates' parting** (first written as "a frigate pair at tick 172, no rule found"): not a hand. With the probe's
start a frigate pair stays a mirror image to tick 300, where the battle's RNG is first drawn: a wind shift
(`_wind`: the goal moves 18 units, `w_from` one unit that tick, inside the step, after the probe has held the wind),
which turns one ship's point of sail and not her twin's (drive 92 % against 93 %, speed 618 against 620); later seeds
part at the first broadside's random hits. `tests/sea_mirror_probe.gd` now prints the tick of the first RNG draw and
counts a rig as damage, and `tests/sea_side_test.gd` wants the parting to come at or after that draw.

Tests: `tests/sea_side_test.gd` (new: mirror-image galley battles stay mirror images until the RNG; seven mirrored
galley cells, 12 seeds each, side 0 a fair share); `tests/sea_mirror_probe.gd`, `tests/sea_side_probe.gd`,
`tests/sea_rally_probe.gd`, `tests/sea_corvus_probe.gd` (new probes). Every sea battle hash moved (printed, not pinned): see the dated row in
docs/history/2026-11.md. No campaign pin moved (the campaign resolves sea fights by formula).


## Stage D5: the flat sea view is gone (2026-11-26)

View only: nothing under `sim/` or `campaign/` changed, the rules hash does not move. The owner of the old 2D sea drawing: "delete them".
The sea screen has one view, the 3D one (`game/sea_view3d.gd`, `SeaBattle.v3`, always built).

- **The switch.** `SeaBattle.view_3d`, `force_2d` and `wants_3d()` are gone. `--sea-view=2d` and the web's `?sea-view=2d` are ignored (one
  log line: "The flat (2D) sea view was removed (stage D5): the 3D view is the only one."); `--sea-view=3d` is accepted and does nothing.
- **Deleted from `game/sea_battle.gd`:** the five Node2D layers and the Camera2D (`camera`, `_water`, `_land`, `_props`, `_ships`, `_sky`),
  their draw functions (`_draw_water`, `_draw_land`, `_draw_ships`, `_draw_ship`, `_draw_galley`, `_draw_rig`, `_draw_orders`,
  `_draw_order_labels_2d`, `_dashed`, `_draw_sky`, `_draw_ghost_2d`, `_draw_zones_2d`, `_view_rect`, `_ship_at`) and every `camera` / `v3 == null`
  branch (the camera helpers `_frame_fleet`, `_world`, `world_to_screen`, `_cam_center`, `_zoom_at`, `_pan_px`, `_center_on_ship` go straight to
  `v3`). From `game/sea_look.gd`: `draw_props`, `draw_wake`, the foam and soft blob textures and the prop atlases they loaded.
  `SeaHud.build_sea` lost its `v3` flag (the map and follow chits are always built).
- **Kept though it looked flat-only.** `sea_shore.gdshaderinc` (the 3D shaders include it; the canvas materials and shaders `sea_water.gdshader`,
  `sea_land.gdshader` were folded into the 3D materials on 2026-11-27, see "The flat sea materials folded into the 3D ones").
  `SeaBattle._wake` (the 3D wakes read it), `_draw_pos`,
  `order_labels`, `course_points`, the deck-melee inset, `_gs` / `_fx` (the 3D effects read them).
- **Tests.** `sea_select_test`, `sea_orders_test`, `sea_hud_test`, `sea3d_test`, `sea_screen_test`, `sea_galley_view_test`, `sea_fx_test`,
  `sea_fx_shots`, `sea_shot`, `ui_sea_shot` lost their flat-view flags and branches (`sea_select_test` and `sea_orders_test` ran flat by default
  and now run the 3D projection); `sea3d_test`'s "view-less run" is a bare `SeaSim` run. `server/cmd/webcheck -sea` now checks that `?sea-view=2d`
  is ignored (the removal line is logged) and the 3D view is built.


### Weather on deck and for the galleys' missiles (as built, 2026-11-26)

Rules (sim/sea_sim.gd), with the land's numbers from `sim/wx.gd`. Nothing new is hashed: the tiers are hashed already whenever some
rule applies. A fight without weather hashes exactly as before. STATUS had listed this gap: "the deck fight and galleys' missiles at sea
have no weather".

- **Powder on deck** (`_wx_pw`, applied when the deck figures are made in `_deck_side`). The deck fight has two terms: cold steel
  (`f_atk` / `f_def`, figures next to each other) and the volley (`f_shot` x `DECK_SHOT_PM`, at range on deck). In rain or snow a powder
  volley's shot % becomes `shot x 100 / (100 + Wx.reload_pct)`, with integer rounding down (a downpour: x 100 / 135, so 26 -> 19 and
  22 -> 16). The reload factor is applied to the effect, not the reload, because a deck volley is only one or two shots. Which volleys
  count as powder:
  - The crew kit's volley (crew and captain figures), when the kit's `arms` (`ST.DECK_CREWS`) name a pistol or a musket. That is navy,
    england, dutch, france and brethren. new_spain ("sword and buckler"; tierra_firme, which had the same crew, is merged into new_spain since 2026-11-30), the Miskito and Itza bows, and Rome's,
    Carthage's and the Greeks' javelins, slings and bows do not count.
  - A troop kit, when its unit row has `m_gun` 1 (muskets, buccaneers, pistols, dragoons, marines, militia). Troops with no kit count
    (`DECK_TROOPS`, musket and bayonet).
  - Grenades are not touched. The grenadiers' and boarding grenadiers' rows have `m_gun` 0, as on land, where their throws are not slowed
    either.
  - Cold steel (blades, pikes, axes, the captain's attack) is not touched.
- **Small arms** (`_small_arms`: a tall ship's muskets and swivels at a low craft close alongside). Men killed x 100 / (100 + reload %)
  when the crew kit is powder, and x 100 / (100 + scatter %) always. It fires every `SMALL_ARMS_TICKS`, so the rate factor and the
  effect factor are the same thing here.
- **Galleys' missiles** (`_missiles`). Hits are `troops x shot % x DECK_SHOT_PM x 100 / (100 + Wx.spread_pct)`. On land the
  scatter grows; at sea there is no scatter, so the hit chance falls the same way. The reload timer `s_msl` is
  `reload x 10 x (100 + reload % x powder share / 100) / 100`. The powder share (`_troop_pw`) is the powder kits' part of the shooting
  troops, by their % of the troops, as `_troop_shot` weighs them. Bows, javelins and slings keep their rate.
- **Sight.** A missile is thrown within `min(MSL_M, Wx.sight_m)`. The smallest sight is 100 m (fog, a blizzard), which is more than
  `MSL_M` (60 m), so the cap never binds today. The guns' cap was already in `shot_range`.
- **Fire.** A fire ship or fire canoe is not lit by her crew when `Wx.fire_ok` is false (rain 2+, a blizzard). This covers the O_LIGHT
  order, the AI lighting her close to her mark (`_fire_heading`) and her morale breaking (`_strike_or_light`: she strikes instead).
  A shot into her combustibles or a burning ship still sets her alight. The sea has no fire arrows, fire pots or heated shot. The
  ships' guns start fires by chance (`FIRE_PM`), which is not fire shot and is not touched.
- **The player.** `Weather.effects(w, true)` adds three lines: "Pistols and muskets on deck and at the rail kill 26 % fewer." (a
  downpour), "Arrows, javelins and bullets between ships scatter a fifth more." and "Fire ships cannot be lit by their crews.". The
  last line now reads "No effect on the wind, morale or cold steel."

Measured by `tests/sea_wx_test.gd` (headless, deterministic, 12 seeds a case):

| Case | Clear | Downpour | Fog |
|---|---|---|---|
| Deck: powder casualties a minute of deck fight (two England brigantines, 40 troops half musketeers half cutlass, first minute) | 42.04 | 25.22 | - |
| Deck: a volley's expected casualties | 1 | x 0.726 (factor 0.741, the shot % rounded down) | - |
| Deck: cold steel per mille a man-strike | 11.8 | 11.5 (morale only) | - |
| Galley (trireme, 40 archers, 50 m): volleys a minute | 8 | 8 | 8 |
| ... hits a minute | 28.80 | 24.00 | 24.00 |
| Galley of musketeers: volleys in 5 minutes | 38 | 28 (x 0.737) | - |
| Archers' reach | 60 m | 60 m | 60 m (sight 100 m) |
| Fire ship lit (an order, her morale breaking, the AI in the "fireship" scenario, 4 seeds) | yes, yes, 4 of 4 | rain: no, she strikes, 0 of 4 | - |

Per minute, the deck's powder casualties fall by more than the factor (x 0.60). The volleys are a fixed number (one or two a figure),
and the fight lasts longer when they kill fewer: 3.5 -> 4.1 deck minutes over the 12 boardings.

Without weather, the "melee", "galleys" and "canoes" scenarios hash every tick as before (36 of 36 traces against
`tests/data/sea_wx_base.json`, recorded on the tree before the change). The balance plan `sea` is identical cell for cell
(`sea@c70a862a4b` -> `sea@65b97215f9`, 240 battles, every result row equal).

Still without weather at sea:
- cold steel (as on land, by design);
- ramming and the corvus;
- the wind (the sea sim's own);
- fires already burning (the land's `Wx.burn_pct` is not applied at sea);
- the deck volley's scatter (a few metres across a deck: only the powder factor);
- mud and snow cover (the land's).

The AI still sends a fire ship at her mark in rain. She cannot be lit, so she sails alongside until she strikes, is taken or the battle
ends; choosing not to send her is AI work, not done here.

## Rain at sea: the fire ship and fires aboard (as built, 2026-11-26)

Two rules left on the "Still without weather at sea" list. Both apply only when the battle has weather (`wx_on`); a fight
without weather hashes as before (the 36 traces of `tests/data/sea_wx_base.json`; every `tests/sea_checks.gd` scenario and
"canoes", 3 seeds, 3,000 ticks, the same per-tick hashes before and after). No new state; the RNG draws are the same in number
and order with or without weather.

- **The AI does not send a fire ship she cannot light.** `_think_fire`: when `_can_light()` is false (rain 2+, a blizzard) she
  gets no mark. Running with her fleet (`M_FLEE`, `_fl_send`) she runs on. Else she keeps the light ships' station behind her line
  (`_lt_station`: behind the line's middle, out of the reach of every gunned enemy; a fire ship is not a line ship, `_bw` 0). With
  no line ship of hers fighting she keeps clear as a light galley with nothing to take on does (R1): `M_FLEE` once `_may_flee`
  (not in the first two minutes unless her fleet is spent); else she lies to (`M_FREE`, sails 0). A player's order to a fire ship
  is not changed (she may be sent; she strikes instead of lighting). A fire ship already alight (a shot into her combustibles,
  sparks) is not thought for, as before.
- **A fire aboard grows half as fast in rain.** `_fires`: the growth of a second is `(FIRE_GROW + _roll(FIRE_GROW_ROLL + 1)) x
  Wx.burn_pct(wx_t) / 100` (the land's rule for fires already burning: 50 % from rain 2, else 100 %). The roll is drawn in any
  weather. The crew's `fire_fight`, the hull lost per intensity, the magazine and a fire ship's own burn (`_fireship_burn`) are
  not changed.
- **The player.** `Weather.effects(w, true)` adds "Fires aboard spread half as fast." when `Wx.burn_pct` is under 100.

Measured by `tests/sea_wx_test.gd`:

| Case | Before | Now |
|---|---|---|
| "fireship" scenario in rain, the AI's fire ship (4 seeds) | sent at the galleon, never lit; lay to when her frigate broke, shot to no crew; taken 4 of 4 (closest 18 to 272 m) | 0 ticks at a mark; on station behind her frigate, then runs; escaped 4 of 4, closest 274 m, never struck |

| A frigate at 60 % crew, a fire of 300, 3 minutes, 12 seeds | Dry | Rain | Drizzle |
|---|---|---|---|
| Fires out | 0 | 12 (mean 301 ticks) | 0 |
| Ships lost | 12 | 0 | 12 |
| Hull burnt | 8,400 | 361 | 8,400 |
| Mean peak intensity | 621 | 300 | 621 |

With 60 % of a crew the men beat down 27 a second against a dry growth of 25 to 45: the fire wins. In rain it grows 12 to 22 and
the crew win.

Ramming and the corvus get no weather rule: like cold steel, they have none by design.

Still without weather at sea (this list replaces the one in the section above):
- cold steel, ramming and the corvus (by design);
- the wind (the sea sim's own);
- the deck volley's scatter (a few metres across a deck: only the powder factor);
- mud and snow cover (the land's);
- the AI's Douse judges a fire's growth at the dry rate (`_think_douse`), so in rain it douses a little sooner than it needs.

The closing paragraph of the section above ("The AI still sends a fire ship at her mark in rain ...") is out of date since this piece: she is not sent.

## The flat sea materials folded into the 3D ones (as built, 2026-11-27)

The sea battle is drawn in 3D only, but `SeaLook` still built a canvas `water_mat` and `land_mat` (shaders `sea_water.gdshader`, `sea_land.gdshader`) and `materials3d()` copied every uniform from them into the spatial `water3d_mat` and `land3d_mat` (`_twin`). Now `SeaLook._materials` makes the two 3D materials (`sea_water3d.gdshader`, `sea_coast3d.gdshader`) and fills them with the same code: the field sizes, the shore constants and `BattleLook.apply` on both; the water's `hi`, `WaterLook.apply_sea` and `apply_sky`; the land's palette, tile textures and means. `_textures` sets `fld`, `fld2` and `cells` on them; `tick` sets `t`, `wdir` and `wstr` on the water (one copy, not two). `materials3d()` and the call in `SeaView3D.setup` are gone; the materials exist from `SeaLook.setup`. The canvas shaders are deleted; the includes `sea_water_body`, `sea_land_body` and `sea_shore` stay (the 3D shaders include them) and their comments no longer name the canvas shaders. The look does not change: no uniform, palette or shader body was edited.

## Sea fight frame times over a fight (measured, 2026-11-27)

The question (the battles queue's last performance leftover): does a sea fight get slower as it goes on (smoke, wrecks, fires, boarding)? A measure only; no file of the game changed.

**How.** `tests/sea_shot.gd --sc=<scenario> --ticks=N --bench=8 --quality=high|low --size=WxH` on the build desktop (RTX 3070, the Compatibility renderer, vsync off, the fight at 1 x after a 3 s warm-up): the fight is advanced to tick N, then 8 seconds of frames are timed (`SEA_BENCH`: mean and 95th percentile frame ms, GPU ms, draw calls). Six scenarios at ticks 0, 600, 1500 and 3000, two runs a cell at 1280x720 High (48 runs); the two heaviest again at the phone's window size (1182x450) and at Graphics Low; the 40-ship deployment at ticks 300, 900 and 1200 as well (67 runs, one at a time, all ended clean). Other agents' tests ran on the machine meanwhile (load average 1.5 to 3.8); the two runs of a cell agree within 15 % (the largest gap: the deployment at tick 600).

**1280x720, Graphics High** (mean frame ms of the two runs / 95th percentile ms / draw calls):

| scenario (ships) | tick 0 | tick 600 | tick 1500 | tick 3000 |
|---|---|---|---|---|
| frigates (2) | 1.58 / 1.9 / 275 | 1.70 / 2.2 / 295 | 1.85 / 2.4 / 294 | 1.59 / 2.4 / 837 |
| line (8) | 3.05 / 3.7 / 486 | 3.58 / 4.4 / 500 | 2.03 / 2.6 / 840 | 2.03 / 2.7 / 829 |
| havana (8, a coast) | 2.91 / 3.6 / 444 | 3.15 / 3.8 / 451 | 1.89 / 2.5 / 802 | 1.97 / 2.8 / 794 |
| galleys (5) | 3.23 / 3.7 / 401 | 3.15 / 3.6 / 389 | 5.06 / 8.2 / 951 | 2.19 / 2.4 / 274 |
| fireship (4) | 2.10 / 2.5 / 331 | 2.43 / 3.0 / 364 | 1.97 / 2.8 / 308 | 1.44 / 2.3 / 761 |
| deploy20 (40) | 7.09 / 8.1 / 1393 | 8.43 / 12.3 / 1368 | 4.61 / 6.2 / 1107 | 4.79 / 6.5 / 1108 |

The deployment between those ticks (one run each): tick 300 6.27 (95th 7.0), tick 900 7.74 (11.8), tick 1200 9.13 (14.1). The phone's window size at High: the deployment 6.75 / 8.76 / 4.45 / 4.22 ms at the four ticks (95th 8.1 / 12.8 / 6.1 / 5.5), the galleys 3.06 / 2.97 / 4.93 / 2.24. Graphics Low at 1280x720: the deployment 6.10 / 6.91 / 3.43 / 3.43, the galleys 2.69 / 2.58 / 4.53 / 1.90.

**What it says.** No sea fight slows down as it goes on. The cost peaks in the first two minutes (ticks 600 to 1200: the deployment 1.3 times its start, the lines of eight 1.1 to 1.2 times) and from tick 1500 it is lower than at the start (0.65 to 0.68 of it for four of the six). The one late peak is the galleys' fight at tick 1500 (1.6 times its start, 951 draw calls against 401: the boarding and the fires), back to 0.7 by tick 3000. No cell's 95th percentile reaches 16 ms; the worst is the 40-ship deployment at tick 1200 (14.1). Graphics Low takes 10 to 28 % off a frame; the phone's window size costs the same as 1280x720. Draw calls do not follow the cost: a duel has 275 at the start and 837 at tick 3000 with the frame at 1.6 ms both times. Why the frame gets cheaper from tick 1500 (the GPU time halves too) was not looked into.

**What it cannot say**: anything about a phone. The land battle sends a `perf` row to the telemetry every 5 seconds; a sea fight sends none (only `render_scale_auto` and `sea_input`), so no sea fight played on a device has ever been measured. A piece of its own adds the rows (`sea_view`, `sea_perf`): the next section.

Runs: /home/ggiordano/.cache/sc_seafps/runs (one text file a run), pictures in /home/ggiordano/.cache/sc_seafps/shots (the phone batch overwrote the 1280x720 pictures of the two heaviest scenarios: the same file names).

## A sea fight sends its frame times (as built, 2026-11-27)

Why: the land battle sends a `perf` row every 5 s and a `battle_view` row once; a sea fight sent only `render_scale_auto` and `sea_input`, and the 1.4 to 9 ms a frame measured on the build desktop says nothing about a phone. View only: `game/sea_battle.gd`, `game/perf_window.gd` (new); nothing under sim/, campaign/ or server/, `game/battle.gd` and `game/telemetry.gd` unchanged.

`PerfWindow` (RefCounted, no engine reads): `add(delta, process_s)` per frame, `add_tick(ms)` per sim step, `due(sample_sec)` (time >= sample_sec, with a millionth of a second of slack: a hundred frames of 0.05 s sum to a hair under 5), `take()` returns the figures with the formulas of battle.gd's `_send_perf_sample` (deltas sorted, p95 the element at min(n - 1, int(n * 0.95)), `fps_avg = n / max(total, 0.001)`, `fps_min = 1 / max(largest, 0.0001)`) and empties the window; an empty window gives zeros.

The screen looks up `/root/Telemetry` once in `_ready` (`_perf_tele`; null in most tests: nothing is sampled). `_process` calls `_perf_frame(delta)`: while `sim.ended == 0` and the node exists, the frame goes into `_perf` (process time from `Performance.TIME_PROCESS`). Each solo `sim.step()` is timed in microseconds and given to `add_tick`; the time is reported only. No row after the fight has ended.

Row `sea_perf` (every `PERF_SAMPLE_SEC` = 5.0 s of frames): `window_s`, `frames`, `fps_avg`, `fps_min`, `frame_ms_p95`, `frame_ms_max`, `process_ms` (mean), `ticks`, `sim_ms_mean`, `sim_ms_max` (all from `take()`); `tick` (sim.tick); `ships` (`sim.fighting(0) + sim.fighting(1)`: ships under sail and not burning, the count the end check uses); `ships_all` (sim.n_units); `speed` (speed_q / 4.0); `paused` (speed_q == 0: in co-op the lockstep's pause sets it); `coop` (1 or 0); `quality` ("low" or "high", Quality.is_low()); `render_scale` (RenderScale.percent() / 100.0); `scale_pref` (RenderScale.load_pref()); `draw_calls`, `prims` (the engine's per-frame monitors, ints); `cam_m` (the 3D view's `v3.size`, the orthographic camera's height in metres).

Row `sea_view` (once, after `VIEW_SAMPLE_SEC` = 10.0 s of frames, counted in `_view_time` and `_view_frames`): `ships_a`, `ships_b` (`sim.fighting(0)`, `fighting(1)` when sent), `quality`, `render_scale`, `size` ([width, height] of the viewport's visible rect), `fps_avg` (frames over the 10 s), `coast` (1 when the scenario's `land.kind` is not 0), `weather` (the scenario's `weather` string, as the sim parses it).

Not timed or left out: the frames, the draw calls and the primitives are reported in a co-op fight as in a solo one, but a co-op fight's steps run inside `coop.update` (the lockstep), not seen by this screen: `ticks`, `sim_ms_mean`, `sim_ms_max` are 0 there. Nothing personal in either row (no names, ids, addresses).

Test: tests/sea_perf_tele_test.gd (headless): the window by hand (figures of 251 frames, ticks, empty window), a screen of the "frigates" scenario with a stand-in `Telemetry` (the real autoload removed from the root for the test and put back): `_process(0.05)` by hand, one `sea_perf` per 100 calls with every key, one `sea_view` after 200, nothing after the end; a screen without the node samples nothing. With the `sea_perf` send commented out the second block fails.

What the rows are for: the measure of the section above says nothing about a phone; the next sea fight played on a device on a build with these rows measures itself (read the rows of kind `sea_perf` in playtest_logs by session, as the land battle's `perf` rows are read). `tools/playtest_report.py` passes over kinds it does not know, so it neither breaks on the new rows nor tabulates them.
