# The pivot: design guide

Started 2026-11-30. This is a guide for decisions, not a record of things built. Nothing in it is built yet. The owner answered the first eight open decisions the same day ("I agree on all counts"): section 8.

How to read it. **Decided** is the owner's word. **Proposed** is the default the main session plans on until the owner says otherwise. **Open** needs the owner's answer before the piece is built. When a piece is built, its "as built" record goes to the design file of its area (`battle_sim.md`, `siege_and_towns.md`, `campaign_rules.md`) and this guide keeps one line pointing there.

## 1. The game in one paragraph

A grand strategy game in the pirate-period Caribbean. It starts as rival powers and pirates fighting over ports and trade. An ancient species comes up from underground near the Bermuda Triangle and spreads by real rules: food, nurseries, founders that travel. The rivals are forced into a coalition, one earned alliance at a time. Battles are close: squads of 10 to 15 men, a camera near the ground, a town fought street by street from one piece of cover to the next, and formed lines on open ground. The story is told as StarCraft tells it, with characters and missions, but the missions come out of what is happening in the world.

## 2. The owner's words (2026-11-30)

- "A grand strategy game set in the Pirate time period is what we want to start off as. And we want it to result in combining factions and fighting these underground invaders with street to street and open line warfare."
- "We want to swap the story to be developed like starcraft single player, with the story unfolding as a result of events happening in the world."
- "I think I want to pivot the battlefield to spread the city out, so the streets are a bit wider and the units have more space to move around and take cover. The camera is much more zoomed in, Comapny of Heros or Starcraft 2 style."
- "I also want the battles to feel more intimate, like the new Dawn of War 4."
- "I understand we are not base building, so it cant be exactly the same. But I want to come up with a way that this can play out. Defending sections of the city from the monsters, moving back through the city, creating cover models that we can put in the streets to actually select some buccaneers and take cover behind."
- "I think 15 men for the line and 10 for buccaneers. We can use dawn of war 4 as our reference for unit size and quantity."
- "I want to get large pieces figured out first then refine them so we can do less long balancing sessions."
- On the eight decisions of section 8: "I agree on all counts. Desktop is the only target for now."
- "How about Warhammer units for quantities. Orks or tyranids for hord and Astra militarum and skitarii for the humans"

## 3. Pillars

1. **The world stands on its own first.** Ports, trade, fleets and rival powers must be a game before the threat arrives.
2. **The threat is an economy, not a script.** The species grows by costs the player can see and cut. A victory stays won.
3. **A coalition is earned by action.** An ally is a force the player fought beside, with its own job on the field.
4. **Battles are close.** Few men, each one visible. The player places squads, not masses.
5. **Position beats numbers.** Cover, barricades, lines of fire and the moment to fall back decide a fight.
6. **The story comes out of the world.** Events on the map cause the missions; characters carry them.
7. **Co-op, not versus (decided 2026-11-30).** The owner: "I dont anticipate all units of the Buried to be playable, so some of these things can only function as one offs for the single player focus. We will worry about multiplayer later. I want coop to be a thing, but im not worried about humans players against human players in this game. Coop focused". The game is one or two players against the world. Nothing is balanced for men against men played by two people. The Buried are the AI's: a caste may exist for one mission only, with a rule no other unit has. Co-op still needs every battle to be equal on both players' machines, so one-offs live in the sim like everything else.
8. **Large pieces first, coarse numbers.** Every piece is built whole and rough, played, then refined. No long balance pass on a piece that may still change shape.

## 4. What stays, what changes, what is parked

**Stays.** The deterministic battle sim (packed arrays, lockstep, snapshots). The campaign rules discipline and the campaign map of the West. The server and online co-op. The sea battles. The 3D figures. The human rosters and the rule that every unit says how it fights hand to hand. The Captain, Mercy Teague, Rook and Vane.

**Changes.** Unit size. The battle camera and controls. How a town is laid out. Cover. What a battle is fought for (objectives, not only the enemy's rout). A new enemy. The story. An ally fighting on the player's side.

**Parked (decided 2026-11-30).** Phones and tablets: the desktop is the only target for now. The Rome pack, frozen as it is: kept running where that is free, never a reason to hold a pivot piece back. The balance pass of the old scale: its numbers describe companies of 60 to 120 men and die with them. Weekly turns from the drafts: not taken; the calendar stays two turns a year until the story needs otherwise.

## 5. The large pieces

### P1. Scale: squads

- **Decided.** A line squad is 15 men. Buccaneers are 10. Dawn of War 4 is the reference for unit size and quantity.
- **Decided.** One campaign unit is one squad: an army of 12 units (today's cap) is 12 squads, and two armies on a side make a battle of 24. Nothing in the campaign rules has to change for it.
- **Decided.** Quantities follow Warhammer 40,000's tabletop units: Astra Militarum and Skitarii for the humans, Orks or Tyranids for the horde. The table is the main session's reading of that (unit sizes as the tabletop's datasheets give them, written from memory). The owner on 2026-11-30: "Yeah the quantities look good." Decided.

| Ours | Men | The tabletop unit it follows |
|---|---|---|
| Line: musketeers, pikemen | 15 (decided) | Astra Militarum infantry squad (10; Cadian Shock Troops 10 or 20) |
| Skirmish and assault foot: buccaneers (decided), coureurs, cutlass men, rodeleros, Holcan, canoe raiders, marines, grenadiers | 10 | Skitarii Rangers and Vanguard (10), Kasrkin (10) |
| Horse: lancers | 6 | Rough Riders (5 or 10), Serberys Raiders (3 or 6) |
| Light guns | 2 pieces, 3 crew each | Heavy Weapons Squad (3 teams of 2) |
| A heavy gun | 1 piece, crew of 5 | Field Ordnance Battery |
| Command: the Captain or a general with a guard | 5 | Command Squad (5) |
| An army | 12 squads, about 120 to 160 men | an infantry army of the Astra Militarum at full size is about a hundred men |
| Crawlers (added 2026-11-30; proposed) | 30 | Ripper swarms, Termagants at full strength |
| Hunters | 20 | Hormagaunts (10 or 20); Ork Boyz are the same (10 or 20) |
| Spitters | 5 | Tyranid Warriors, Hive Guard (3 or 6) |
| A brute | 1 | Carnifex (1 or 2) |
| Workers: foragers, excavators | 10 | Termagants, Ripper swarms |
| Coordinator (later) | 3 | Tyranid Warriors as the synapse creatures |
| Burrower that opens a breach (later) | 1 | Trygon, Mawloc |
| Breeder | 1, does not move | Tervigon |
| Creatures in one battle | two to three for every man, over the whole fight, in waves | a horde army fields about twice the bodies of a human one |

- **Proposed.** The Tyranids are the model for the horde, not the Orks: castes grown for a job, a creature that keeps the others together, one that tunnels, one that breeds. The numbers come out the same either way.
- **Proposed.** On open ground a line squad stands in two ranks, about 8 m wide. Several squads side by side dress into one line by a group order. That is the open line warfare: the line is made of squads the player can still pull apart.
- **Proposed.** With 15 men every loss shows, so men must fall more slowly than today. Coarse targets, to be set once and then held: equal squads firing in the open, one breaks in 20 to 30 seconds; behind good cover, 60 to 90 seconds; hand to hand, a formed squad beats a loose one in under 20 seconds.
- **Decided.** A squad takes replacements during a battle, slowly, only at a held powder store or at the boats.
- **About the reference.** Public previews of Dawn of War 4 confirm squads, heroes that attach to squads and an expanded sync-kill system; they do not give squad sizes or a unit cap. The owner's 15 and 10 are the numbers.

### P2. Camera and controls

- **Proposed.** The default view shows about 60 to 80 m of street, tilted low enough to see faces of buildings. The player can pull back to see a whole district but fights at the close view. Box select, right click to move, a click on cover to take it, keys for groups and abilities.
- **Proposed.** A selected squad shows the cover near it and where its men would stand before the order is given.
- **Decided.** The desktop is the only target for now: mouse and keyboard, a large screen. No phone or tablet work on the pivot. (The main session reads "desktop" as the game on a desktop or laptop computer, in the browser as today or as the desktop export.)

### P3. The city as a battlefield

- **Proposed.** A battle is fought in one district, about 250 to 350 m a side, not a whole city. High streets 12 to 16 m wide (8 to 12 today), lanes 8 to 10 m (6 to 7 today), squares, a quay, a market, yards behind houses.
- **Proposed.** A district is divided into 4 to 7 sectors. Each sector has a name, an edge the player can read on the ground, and one thing in it that matters (P5).
- **Proposed.** Some buildings can be entered and held from windows and doors. Most are blocks that shape the streets.

### P4. Cover the player selects

- **Decided.** Cover models stand in the streets, and the player selects a squad and puts it behind them.
- **Proposed.** A cover object has slots for men and a protected side. It protects against fire from that side and gives nothing against fire from behind, so flanking matters. Low cover (barrels, crates, carts, low walls, boats hauled up): men kneel, fire over it. High cover (stone walls, barricades, doorways, windows): men stand, fire around it.
- **Proposed.** A slot exists only where a man can shoot from. This is the mend for the fault measured on 2026-11-30, when a third of the cover spots a company took were blind.
- **Proposed.** A squad or a work party builds a barricade across a street from what is at hand, in about 20 seconds, during the battle. This and P5 stand in for base building.
- **Proposed.** Against creatures that rush, a barricade stops movement and men fighting across an obstacle fight better. Against anything that shoots, cover reduces hits. Both kinds of enemy are needed for both kinds of cover to matter (P6).

### P5. Holding a city without a base

- **Proposed.** Each sector does a job while it is held. The powder store refills ammunition. The quay brings boats: reserves from the fleet come in there and civilians leave from there. The road gate admits reserves from the army outside. A bell tower shows what approaches. Lose the sector and the job is lost.
- **Proposed.** A battle starts with part of the army on the field, about 6 squads. The rest arrive through entry points the player still holds. This uses the reinforcements the sim already has.
- **Proposed.** A fall-back order: the squad runs to the next sector's cover, fast, not firing. Falling back in time saves the squad; falling back late loses it.
- **Proposed.** A battle is won by its purpose: hold until the boats are away, seal a breach, kill a founder, carry the powder out. Routing every enemy is one purpose among several.

### P6. The enemy in battle

- **Decided as a direction (2026-11-30).** The species is a caste species whose queens breed new castes as the war goes on: the old brood (crab, worm, fossil forms) first, then improved range, heavy and fast melee forms, then forms never seen ("so old its alien"), the later ones better in sunlight. `docs/design/pivot_units.md` section 4a.
- **Proposed.** The enemy must press in two ways, or half of P4 is useless. First castes (with the Crawler, a swarm of 30 lighter than the hunters, added by the owner the same day):
  - **Hunters.** A pack of about 20. Fast, weak one by one. They pull down men who stand alone or are reloading. They break against pikes and barricades.
  - **Spitters.** Shoot from about 40 m, slowly. They are the reason to be in cover.
  - **A brute.** One large creature, armoured in front. It breaks barricades and doors. It needs a gun, grenades or a flank.
  - **A breach.** The ground opens where there was warning (sound, moving earth). Only so many come through at a time. A work party with powder seals it.
- **Proposed.** The creatures do not rout as men do. A pack loses cohesion when its numbers fall or its leader dies, and pulls back to its breach.
- **Proposed.** Difficulty is one dial: how many come through and how fast. Unit numbers are not tuned per mission.
- **Decided.** The enemy shoots: the one caste above.
- **Decided.** The body, as a direction for concept art before any model: cave arthropods and crustaceans grown large (blind hunters like cave centipedes, a brute like an armoured land crab). It belongs to the Caribbean and it looks like nothing the player has fought.
- Later: the coordinator, the sprayer (the answer to cover), the carrier. Every caste's capabilities, sizes and art brief are in `docs/design/pivot_units.md`.

### P7. The enemy on the campaign map

- **Proposed.** Take the draft's colony rules nearly as written (`strategic_command_reference/Factions/Underground Faction Development.md`): food carried to a colony, a nursery, a breeder, a founder that travels as a visible group and costs the colony its replacements while it is raised. The same rules for the AI as for any later player. No reinforcement without an origin.
- **Proposed.** The breach is in the channel north of Hispaniola, between San Juan and St Augustine: both are towns on the map and corners of the Triangle.
- **Proposed.** A new caste is a queen's project: time and food during which she raises fewer fighters, visible to the player, stopped by starving or killing her; the caste spreads only with founders of her line.
- **Proposed.** First build: one island, two possible nursery sites, a few feeding grounds, one sea crossing. It is campaign rules only and can be built beside the battle pieces.
- Fights underground are at the surface for now: cellars, sea caves, mine heads, and a breeding chamber in a cenote open to the sky. No roofed maps.

### P8. The coalition

- **Proposed.** Three steps as the draft has them: local cooperation (a named detachment for one operation), treaty partner (limited recruiting), coalition member (shared logistics and operations).
- **Proposed.** First form of an ally in battle: its squads are put under the player's hand for that battle. In co-op the second player takes them. An AI that holds its own sector on the player's side comes later; today the AI runs a whole side or none of it.
- Each ally's job on the field is what its roster already does: Spanish pikes hold a street, Dutch guns cover open ground, English grenadiers clear a building, the French and the Itza work the rough ground, the Miskito the shallows, the Brethren are the mobile reserve.

### P9. The story

- **Proposed.** An operation is a battle with a purpose, caused by something on the map: a colony reaches a port, a founder sets out, an ally's convoy is cut off. A small set of reusable purposes (hold, evacuate, escort, destroy, intercept, seal) covers them.
- **Proposed.** A few authored missions carry the turns of the story, with the characters: the open gate (first contact), the harbour evacuation (the first alliance), the first nursery, the harbour held together (the compact), the chambers below. The drafts' sixteen bespoke operations are not taken as a list.
- **Decided.** "The Brethren's Due", the 45-turn story of today, is not worked on further (its gaps and the divided ending are dropped) and is retired when its replacement plays.
- **Decided.** Five authored missions, the ones above; the rest are caused by the world.

### P10. Look and feel

- A close camera needs figures that hold up near: the 3D figures are the base. Later, for intimacy: paired melee animations and kills shown as pairs (in the view only, the sim does not change), faces and voices for squad leaders, sound that places a volley in a street.

### P11. The sea

- Unchanged for now. Later the founders' crossings make sea interceptions part of the war.

## 6. Order of work

Each step is whole, rough and playable, and is released for the owner to play before the next is refined.

1. **A district fight between men.** Squads of 15 and 10, the close camera, one district with wider streets, cover objects the player selects. Pirates against Spaniards, as a custom battle, no campaign. It proves P1 to P4 against an enemy that already exists and shoots.
2. **Hold the harbour.** Sectors with jobs, reserves through entry points, the fall-back order, hunters and one breach, the boats. This is the draft's operation 5 and proves P5 and P6.
3. **A colony's cycle on one island.** Campaign rules only (P7). It can be built beside steps 1 and 2.
4. **Allies and operations.** Loaned squads, the purposes as campaign events, the first authored mission (P8, P9).
5. Then the rest of the castes, the map-wide war, the story's later turns.

## 7. Numbers: how we avoid long balancing

- A table of relations is fixed before numbers: who beats whom, at what range, on what ground. Numbers are tuned once to the coarse targets of P1 and then left until the piece has been played.
- The first slices use few rows: five human units and three creatures.
- Measures answer one question each (does a squad in cover last three times as long as in the open?) with the existing `tools/balance`. No win-rate tables across every town and wall level.
- Against the creatures the dial is how many arrive, not what each one is worth.
- Nothing from the old scale is balanced again.
- No versus play: the two sides of a battle need not be fair to each other. A fight is tuned to be won with skill and lost without it, which is one number (how many arrive), not a table.

## 8. Decisions

Decided by the owner on 2026-11-30 ("I agree on all counts. Desktop is the only target for now."), each as the main session had recommended it:

1. The enemy shoots: one ranged caste.
2. The desktop is the only target for now.
3. Rome is frozen as it is.
4. Five authored missions; the rest caused by the world.
5. One campaign unit is one squad.
6. Replacements during a battle: slowly, at the powder store and the boats.
7. The creatures' body: cave arthropods and crustaceans grown large; concept art before any model.
8. The old To do list: section 9 as written.

Open now:

1. (Closed 2026-11-30: "Yeah the quantities look good.")
2. Tyranids, not Orks, as the model for the horde?

## 9. What the pivot does to the current To do list

- **Carried into the pivot.** Cover spots placed where a man sees the enemy (becomes P4). The fall-back along the streets (P5). Reinforcements with no cap and no choice of who waits (P5). Pursuit and leash in towns (decided in step 1's play).
- **Parked with phones and tablets (decided).** Reading the phone's and tablet's frame rates, the features never played on a phone, the figures' poses on Graphics Low.
- **Kept as they are.** Release w29a. The server, the AM02 cutover, distribution. Ship models. The fleet tap after the owner has played.
- **Dropped with the old scale (decided).** The balance pass. Siege tuning of towers, works and light artillery. The storm marches. The random aim at a deep column.
- **Dropped with the old story (decided).** The Brethren story gaps and the divided ending.
- **Frozen with Rome (decided).** The Rome overworld update, Rome's own faction taking no town, Rome's navy polish.

## 10. The reference drafts

Four drafts written for the owner by another AI are in `strategic_command_reference/` ("dont treat them as final, but as a direction we want to go"): `Campaign Foundation.md`, `Campaign Pacing and Missions.md`, `Factions/Underground Faction Development.md`, `Factions/Mech 1 Alien Reference.md`. The audit of 2026-11-30 in short. They fit at the campaign layer: one Spain (done that day), coalition roles that are our rosters, a colony economy that suits the campaign rules, the sea kept important, breaches with a warning and a limit. They do not fit in three places: weekly turns (every pacing number would move), sixteen bespoke operations (a studio's work, and at odds with a story that comes out of the world), and battles inside tunnels (no roofed maps). They are silent on the battlefield: no camera, no scale, no cover, and a roster of eight castes of which five do not fight. The Mech 1 reference is inspiration only; none of its names are used.

## 11. The survey of 2026-11-30: how deep the big companies go, and step 1 in pieces

An Opus diagnosis read the sim, the AI, the map generator, the view and the campaign, and ran battles at 15 and 10 men (70 pirates against 76 Spaniards in squads, the AI on both sides, three seeds in the open and three in a town). Nothing was changed. Its logs are in `~/.cache/sc_squadsurvey/`.

**Where size comes from.** A unit's men are its data row's `size`; the West's rows are 100 musketeers, 120 pikemen, 60 buccaneers. Price is per man. The campaign stores a unit as its men and works in fractions everywhere that matters (strength, upkeep, veterancy, the auto-resolve formula), so one campaign unit as one squad needs no rule changed. There is no pack-level scale today.

**It runs.** Every battle at squad size ran to an end without an error, at a third of the cost in time. Squads in a town took cover by themselves: 10 of 15 men of a musket squad behind cover on average, 13 to 14 at best. The street-line rule acted.

**What breaks at 15 men.**
- A squad stands four files by four ranks, a column 3 to 6 m wide, not two ranks of 8 m (the smallest front is four files).
- Taking a town's square needs 10 men alive in the unit: horse and guns can never hold it, a squad of 10 loses the right with one death. Two of three town battles ended undecided.
- Squads never break under fire. Morale comes back between volleys faster than one or two deaths take it away, so a squad is shot to the last man (235 to 278 seconds) or breaks by the luck of the first volley.

**What plays wrong.**
- Heavy cover stops every straight shot: a covered squad lost 0 to 1 men in 300 seconds.
- Fleeing friends within 30 m shake a squad, and the AI stands squads 4 m apart: routs run down the line. Sword foot routed before taking a loss.
- A formed musket squad loses hand to hand to loose buccaneers (so does a company today).
- The AI's distances are tuned for fronts of 25 m: buccaneers, half the pirate army, took no loss in five of six battles.
- The field is at least 560 m wide for a front of about 100 m. West towns are 380 to 600 m with high streets of 8 to 12 m.
- The battle camera is orthographic. At its nearest it shows 32 m by 18 m from above, with no depth: a map, not a street.

**Against the three targets of P1.** Open fire, one squad breaks in 20 to 30 s: today 0.7 s to 278 s, by luck. Behind cover, 60 to 90 s: today never. Formed beats loose in under 20 s: pikes yes (6 to 8 s), muskets lose. The dials are few: morale's recovery against the reload time, the fear of a volley, the musket's scatter, what heavy cover lets through, the musket rows' hand-to-hand numbers.

**Step 1 in pieces.** Everything squad-specific in the sim sits behind one scenario key, so each piece lands on its own and every existing battle, Rome's above all, stays exactly as it is. The West's rows change to squad sizes in one later commit.

| # | Piece | Kind | After |
|---|---|---|---|
| A | The scenario key; formed foot in two ranks; capture counted by share. **Built 2026-11-30**: `docs/design/battle_sim.md` "Battles at squad size (as built, 2026-11-30)" | sim core | |
| B | Morale at squad size: the open duel breaks in 20 to 30 s | sim core | A |
| C | Cover lets a share of shots through: 60 to 90 s behind good cover | sim core | B |
| D | A formed musket squad beats a loose one hand to hand | rows, doctrine | A |
| E | The close camera. E1: a close preset inside today's camera (nearer zoom, lower tilt; it already turns and tilts), judged from pictures. E2, only if E1 does not read as a street: a true perspective view | view | |
| F | The district map: 250 to 350 m, streets 12 to 16 m, lanes 8 to 10 m, the field sized to the armies | map generator | |
| G | The AI at squad size: gaps, routing range, skirmishers that close | AI | B, F |
| H | Cover objects the player selects: slots, a protected side | sim core, view | C, E, F |
| I | The West's rows at squad sizes, the campaign's battles under the key, a new state format, new pins | data | A to D |
| J | A custom "District" battle to play it | UI | F, I |

Two lanes, one agent each: the sim lane (A, B, C, D, G, H in turn) and the view and map lane (E, F, J). The first playable release for the owner is when A to F and J are in: pirates against Spaniards in a district, at the close camera, with today's cover. H follows it.

**The camera, found on 2026-11-30 (a Sonnet builder stopped at its step 0, as briefed; nothing changed).** The battle is a 2D scene with a 3D scene behind it. The camera is a 2D camera over a tilted board; the 3D camera is placed from it each frame, orthographic, so that the 2D overlay (markers, flags, rings, paths, smoke, prints) lies on the 3D ground. Every pick, drag, box and preview goes through that one flat mapping (about 36 places in `game/battle.gd`, 28 in `game/overlay.gd`, some 14 ground layers, the figures' tiers and the painted-card soldiers' shaders). A true perspective camera is therefore a new view layer of a few thousand lines, not a camera setting. What exists already: right-drag turn, tilt on Home and End (25 to 60 degrees), W A S D and arrow pan, PageUp and PageDown zoom. So E is cut in two: E1 tries the close view inside today's camera, and the owner judges from pictures whether E2 is worth its cost. A long lens at a steep angle, which is how StarCraft 2 looks, is close to what an orthographic view gives.

**What piece A found for the later pieces (2026-11-30).** The town battles that ended undecided were not caused by the capture rule: the attackers never walked into the square; they hunted the last defending squads 100 to 140 m away, in firing duels that never end (piece B), and the siege AI's stall rule gives up after too few kills by the old scale's count (`S_STALL_PROG`, piece G). A pike squad of an odd number of men in two ranks is never "formed" by the sim's test (it wants two full ranks: 15 men in 8 files have 7 behind): piece D must settle it, or pikes have no pike wall. The siege AI still reads the old 10-man capture count in one place; deployment and siege gear sizing still read the scenario's files.
