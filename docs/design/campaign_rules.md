# Campaign rules (goals, campaign layer, story, milestones, risks, future)



> **Formats below 11 were removed on 2026-11-26.** The game knows campaign format 11 only (`CState.MIN_VERSION` is 11): the region-hop rules, the old AI planning, `CState.as_format`, the migration steps and every branch on a format number below 11 are deleted; an online campaign or a local save of an older format (including format 10) is refused ("made by an older version of the game and cannot be continued"). Format 11 is format 10 on a grid of 10 px cells instead of 20 (`docs/design/campaign_rules.md`, "The switch to 10 px cells (stage 2, 2026-11-26)"). Passages below that describe the older formats, `--format=5` and the like, are history.
> **Cells in this file.** Unless a passage says otherwise, a distance, radius, reach or cell count written in cells below was written for 20 px cells ("old cells", 20 map px); the grid is now 10 px, and the code multiplies such a number by `CGrid.s()` (2) through `CGrid.m()` (a distance), `m2()` (an area) or `within_m` / `disc_m` (a radius): every rule keeps its map distance.
Moved verbatim from `docs/DESIGN.md` on 2026-10-22 (the docs split; index in `docs/DESIGN.md` and `docs/design/README.md`). Design sections first, then the "as built" sections in date order.

## 1. Goals and non-goals

Goals (v1):

- Two players, allied, against AI factions. Co-op only.
- A campaign turn fits in a 15 minute session, and neither player blocks the other for long.
- Real-time battles where player skill beats auto-resolve.
- Per-soldier combat: every soldier has health, can block, and takes individual hits.
- Must-have battle mechanics: pikes, missiles, cavalry charges, morale, retreat.
- Runs in a browser on Android and iPhone (installed to home screen), plus desktop.

Non-goals (v1): head-to-head play, friend controlling the enemy army, generals,
family/politics, agents, naval combat, accounts, anti-cheat,
original art.

## 2. Campaign layer

### Turn structure

- Simultaneous planning: each player issues orders for their own faction at any time.
- The turn resolves when both players have submitted. AI factions then move.
- Whichever client submits last runs the resolution and the AI turn, then uploads the new state.
- Turn timeout is a campaign setting: disabled (always wait), or one of several
  durations (e.g. 12 h, 24 h, 48 h, 72 h). When it expires the waiting player
  may force-resolve; the absent player's faction simply holds position.

### Map and economy

- Continuous overworld (state format 6, October 2026): regions with one
  settlement each over a static nav grid (cells of 0.2 deg of latitude,
  square on the map); armies stand anywhere on it. The older formats were a
  region-node map (settlements connected by routes); online campaigns of
  those formats still play that way.
- Each region has one settlement with a small number of building slots.
- Buildings come in a few chains: economy, military (unlocks units), growth/order.
- Resources: money and one growth/population value. Upkeep for armies.
- **Trade along the sea lanes (agreed and built 2026-10-22, both packs):** every sea lane between two ports pays
  (level_a + level_b) x 4 gold a turn (a pack row may override), half to each end port's owner, as the income's "trade
  lanes" part. A fleet at war with a port's owner that lies on the lane at the end of a turn raids it: the lane pays 60 %
  less and the raider's owner takes half of the cut; a blockaded or besieged port's half is not paid. Raiding and
  blockading are voyages to a station (orders `fraid`, `fblockade`), so a navy is the weaker side's play (raids) and
  the stronger side's (blockades); the treasure fleet sails along its lane, which is where a raider meets it. Rome's
  lanes pay the same way and will carry its navy. As built: docs/CAMPAIGN.md "Lane trade, raids and blockades".
  **Decision (2026-10-31): a raided lane is shown to its owners whatever the fog.** The owner of either end port, the
  raider's team and whoever sees the raider are told: the raided lane on the map (`MapOverlay.raided_info`) and the
  chronicle row `lane_raided` (`CSight.event_seen` tells the two owners and the raider by faction, anyone else where they
  see the cell), because an owner knows his trade is being taken, as he sees his own income fall. This is the design, not
  a gap in the fog: there is no separate "a port sees its lane's cells" rule (the 2026-10-22 plan of CITY_R + 1 was never
  built and is dropped), so `csight.gd` stays the one function for what a faction sees (its settlements' CITY_R squares,
  coasts, armies, fleets) and the lanes add nothing to it. A Skilled AI fleet blockades the port its own army besieges
  (`CAIFleet._blockade`: value x 3, reach BLOCKADE_TURNS + 2) and the blockaded port's stores fall by two a turn
  (`CRules._siege_turn`), by one before the blockade stands; `campaign_test _skilled_siege_blockade` plays it (England
  Skilled, Havana besieged, the fleet four turns off: the blockade stands at the end of the fourth turn, the stores falling 1, 1, 1, then 2, 2, 2 a turn), with
  Average and Easy picking another port from there.
- Armies recruit in owned settlements, limited by the military buildings present.
- Missile units come from the Range (owner 2026-10-23): every non-siege missile line (archers, javelins, slingers, buccaneers, and now **musketeers**: Range of their tier, 1 for musketeers, 2 for the veterans) is made at the Range, not the Barracks; mounted missile units (camel archers, light horse, pistoleers, cuirassiers) keep the Stables for the horse and also need a Range 1. Artillery stays the Workshop. Capitals start with a Range 1, towns do not (a town needs one built to raise musketeers).
- **West building chains (owner 2026-10-23: "tier 2 and 3 should have light and heavy cannons in the Caribbean, not rock throwers and siege arrows"):** the West pack has its own `CHAINS` (`campaign/data/west.gd`; the same keys, costs and rules as Rome's, only the texts in Caribbean words, Rome's untouched) and its **Workshop has three levels** (cost 600 / 1200 / 2000, build 2 / 3 / 3 turns): level 1 falconets (light guns) and the hand cart, level 2 culverins and ammunition wagons (with Stables), level 3 **heavy guns** (24-pounders, unit `heavy_gun`, `UNIT_NEEDS` Workshop 3; the second tier of the `field_gun` line, so the AI's best-tier pick takes it when it can; sim row in battle_sim.md "Firearms"). Spain, England, France and the Dutch may raise them (France only the heavy guns, no culverins; Tierra Firme, which was the same, is merged into Spain since 2026-11-30); pirates and natives never. The AI's mixes are unchanged (it builds the Workshop as its build-up and general plan do).
- **Reuse:** the campaign layer is meant to carry a different game later
  (the American West). Everything specific to the Mediterranean is data:
  regions, routes, sea lanes, factions, rosters, starts and numbers in
  `campaign/cdata.gd`, the coastlines and territories in
  `game/campaign/map_geo.gd`, from which `tools/campaign_grid.gd`
  generates the nav grid (`campaign/data/grid_data.gd`). The rules
  (`campaign/crules.gd`, `cgrid.gd`, `cai.gd`) read only those tables.

### Diplomacy

- States per faction pair: war, peace, trade agreement, alliance (state format 10: dip ALLIED between factions on different teams, which includes trade; team mates are ALLIED too). Military passage is a treaty on top of peace or trade (10 turns). Trust: repute per faction and regard per pair, both fading (`campaign/cdip.gd`; "Diplomacy: trust, alliances and passage" below).
- The players are allied through the teams (format 7); a team now comes through an alliance (format 10).
- AI accepts or refuses proposals from a score (format 10: regard + repute against each treaty's floor, with the old strength and timing tests kept as a second gate where the plan says so; `CAI.why`, the one place the rule is); it never starts a war on a faction it regards 30 or more, twice as often on one it regards -30 or less, and a threatened AI seeks allies (creation setting `ai_alliances`).
- Team victory option (2026-10-23, owner: a few AI team-ups ended the game early): the creation setting `team_regions` (1 default, the old rule: the regions of every member of the players' team count toward the regions and key cities to win; 0: only the regions the human players hold count, AI factions that joined the team do not; co-op players always count). Stored in `settings` only when 0 (absent reads 1, no `CState.VERSION` bump); `CRules.victory_progress` / `_check_victory_teams` honour it; the Goals panel says which rule is on. The victory goal is otherwise `victory_regions` (default 20) with `victory_capitals` (default 3) key cities.

### Diplomacy: trust, alliances and passage (plan, 2026-10-26; agreed with the owner)

The owner's brief (phone playtests, 2026-10-26): a light version of Rome 2's
trust, where what you do on the board changes how the AI answers you and it
fades with time; a little gold sways it, but only so much; a way to cross a
peaceful faction's land; alliances below the team; the Caribbean's asymmetry
carried by starting treaties. All of it is campaign rules (`campaign/`,
hashed, state format 10) plus the diplomacy screen; the sim is untouched.

**Trust: two numbers, both fading.** Integers in the state, moved by the
rules only, read by the AI's answers and shown on the diplomacy screen.

- `repute [n]`: one number per faction that everyone reads, how it keeps
  its word. Clamped -50..50, moves 1 toward 0 a turn. Falls for a broken
  treaty (war on a trade partner or an ally: -20), an unprovoked war (-10;
  a war joined on an ally's call costs nothing), a sack (-5), a call to arms
  refused or sat out (-5). Rises +2 for a battle fought beside an ally.
- `regard [n*n]`: `regard[a*n+b]` is how `a` regards `b`, what `b` did to
  `a`. Clamped -100..100, moves 1 toward 0 a turn. War declared on us -40
  (and the treaty break above when it was a partner), a city of ours taken
  -15, a town of ours sacked -20, a trespass -2 per army per turn, a call to
  arms refused or sat out -20, trade cancelled -10, an alliance left while
  we are at war -20, peace made +5, a battle fought beside us +10, a gift
  as below. A starting treaty sets +30 both ways.
- Gifts: an order `{"t": "gift", "to": g, "gold": x}` (x >= 50, from the
  treasury) raises `regard[g][f]` by x / 50; the gift share is kept apart in
  `gift [n*n]`, capped at +25 standing, and fades 2 a turn instead of 1, so a
  gift opens a door and cannot hold it open. Nothing to a faction at war.
- `regard_log [n*n]`: the last 4 entries `[turn, delta, why]` per pair, so
  the screen can say why ("they took Trujillo, -15, turn 31").
- Everything that moves a number is an event `{"k": "regard", "a", "b",
  "d", "why"}` / `{"k": "repute", "f", "d", "why"}` for the chronicle.

**How the AI answers (`CAI.why`, the one place the rule is).** The score is
`regard[to][from] + repute[from]`; each treaty needs a floor, and the
existing strength and timing tests stay as a second gate unless said
otherwise: trade >= 0 (its turn and strength tests kept); passage >= 10 and
at peace or trade; alliance >= 25, at peace or trade, and the answering AI
threatened (at war, or a neighbour stronger than it that is not its ally);
team: already allied, regard >= 50 and a battle fought side by side
(`fought [n*n]` counts resolved battles with armies or fleets of both on
one side); the turn count and the strength test of the old team rule go.
Peace keeps its rule. An AI never declares war on a faction it regards >= 30
except by the trespass line below, and its war chance doubles on one it
regards <= -30. Pirates keep the marque as their only peace.

**Alliance** (`dip` value 3, ALLIED, between factions not on one team; team
mates stay ALLIED and on a team). Shared sight (`csight`: the sight of allies
is shared as a team's is), `friendly()` (free entry, docking and repair in
each other's ports, reinforcing each other's battles within range), no
regions counted for victory, no shared victory. Orders: propose
`"alliance"` (needs peace or trade, no war between the two sides),
`{"t": "leave_alliance", "with": g}` with 5 turns' notice (`aleaving [[a, b,
turn]]` like `leaving`); after the notice `dip` falls to TRADE.

- **Call to arms.** When `c` declares war on `a`, or `a` on `c`, every ally
  `b` of `a` gets a proposal `{"what": "call", "from": a, "to": b, "vs": c}`
  the next turn (a human answers in the inbox, an AI by score: it joins when
  its wars are under its MAX_WARS and its strength is at least WAR_RATIO_BUSY
  % of `c`'s, else refuses). Accepting declares war on `c` as "called" (no
  repute loss). Refusing: regard -20, repute -5. Sitting out: an ally `b`
  still at peace with `c` 5 turns after the call, while `a` is at war with
  `c`, counts as refused (same costs) and an AI `a` then leaves the alliance
  at once (event `alliance_left`). Voluntary with a trust cost, as agreed:
  no hard obligation an army four turns away could never meet.
- **AI-to-AI alliances**: creation setting `ai_alliances` (1 default, stored
  only when 0). An AI that is threatened proposes an alliance to the
  neighbour it regards best that is not at war with it or its allies, at
  most 2 allies each, ALLY_PROPOSE % a turn (0 at Easy). The same score
  answers.

**Military passage.** `passage [n*n]`: `passage[a*n+b]` the turn until which
`b` may cross `a`'s land (0 none); proposal `"passage"` grants 10 turns. A
human army may march into a peaceful faction's land without one (today
`can_enter` refuses): a **trespass**, -2 regard per army per turn it stands
there (one event per pair per turn), shown when the move is planned ("a
trespass: -2 a turn, war at -40") and on the map; once `regard[g][f]` is
below -40 an AI `g` declares war on `f` (event `war` with `"why":
"trespass"`). The AI never trespasses: its `can_enter` stays strict, it uses
only passage it holds (asking for passage itself is a later item).

**Starting treaties and the Caribbean asymmetry** (West pack data,
`START_TREATIES` in `west.gd`; Rome has none): the Miskito begin allied and
trading with England, France holds a marque on the Brethren, the Itza begin
with nobody. The Miskito musket line (`TREATY_LINES` in `west.gd`: faction
key -> line -> the faction keys any trade agreement with which unlocks it)
needs a trade agreement with a European nation, so Miskito Musketmen are
there from turn one and lost only by breaking with England ("needs a trade
agreement with a European nation" in the raise dialog). Later item, not in
this build: a European allied with a native faction recruiting that
faction's rows at a shared-border city.

**Build order.** Rules with tests first (state format 10 with a migration
that fills the new arrays with zeros; `campaign_test` cases for every delta,
the fade, the gift cap, each answer floor, the call to arms including
sitting out, leaving with notice, trespass and the trespass war, passage,
the starting treaties, the musket gate, AI-AI alliances on and off; the
determinism check; `campaign_sim` pins move), then the diplomacy screen
(regard and repute per faction with the log lines, Propose trade / passage /
alliance / team, Gift with 100 / 250 / 500, Call to arms when at war, Leave
alliance, the inbox answering calls and alliances, the creation setting, the
trespass toast and map marking, the raise-dialog refusal).

**As built (rules, 2026-10-26; the screen is next).** Built as planned in
`campaign/cdip.gd` (every number of the plan in its const table; the AI's
per-level ALLY_PROPOSE 0 / 15 / 25 % and ALLY_MAX 2 in `cai_profile.gd`),
state format 10 (server StateVersion 10), with these decisions where the
plan left a point open or was changed:

- State keys `repute [n]`, `regard`, `gift`, `passage`, `fought [n*n]`,
  `regard_log [n*n]` (lists of `[turn, delta, why]`), optional `aleaving
  [[a, b, turn]]` and `called [[a, b, c, turn]]` (the calls a human ally has
  not answered: the sitting-out rule reads it); `settings.ai_alliances`
  stored only when 0. A state without `regard` (format 9 and older, an
  unmigrated online campaign) plays the old rules exactly: no trespass, no
  alliances, the old team rule, no treaty lines (`campaign_sim`, which plays
  format 6 by default, and its `--format=8` rows reproduce their pins).
  Migration 9 -> 10 adds zeros; no treaty is applied to a running game.
  `as_format(st, < 10)` undoes the starting treaties of a new campaign.
- Unprovoked war: not an answer to a call and the victim has no army in
  the declarer's land; a war on a trade partner or an ally costs both
  (-30). Declaring war on an ally is allowed (team mates still not): the
  alliance drops with the broken treaty. The trespass war is declared by
  the rules at the end of a turn (`why: "trespass"`), costs no repute and
  needs a trespass that turn.
- The fade: regard = gift share + the rest; the gift share falls 2 a
  turn, the rest 1 toward 0 (a regard of 10 that is all gift is 8 a turn
  later). A gift past the cap still moves the gold. Trespass costs come
  after the fade (the first turn's -2 is exact), and only human armies pay
  (an AI army without passage is sent home by the rules before it could).
- The call to arms is a **defensive pact** (owner, 2026-10-26): when `c`
  declares war on `a`, `a`'s allies are called; when `a` declares war on
  `c`, nobody is (so sitting out only follows a defensive call). An AI ally
  answers at once (`CAI.why "call"`); a call is not posted to an ally that
  is allied to the enemy too.
- Deterrence: the AI's opportunistic war test (and `_unwise_war`) weighs
  the target's bloc, its own strength plus that of each ally not at war
  with the AI already and not allied to it (`CAI.bloc_strength`);
  WAR_RATIO / WAR_RATIO_BUSY unchanged. The pirates' war rule uses no
  strength ratio and is unchanged. Measured (`campaign_sim --format=10`, 6
  x 60): without these two the Spanish-Dutch bloc called each other into
  every war and the Miskito fell in 3 of 6 West seeds, the Greeks in 3 of
  6 Rome seeds; with them no faction falls in 3+ seeds that did not before. Sitting out is
  judged 5 turns after the call (`CDip.CALL_WAIT`, a rule for humans too,
  so in `cdip.gd`, not a per-level knob). A human's unanswered proposal
  expires as others do; the `called` record stays until answered, sat out
  or moot (the war over, the alliance gone).
- AI-AI alliances: the plan's score alone (all regard 0 at the start, no
  source but peace +5 and the battles of allies) never reached the
  alliance floor of 25, so an alliance's score adds `COMMON_ENEMY` 25 when
  both sides are at war with one faction (the old diplomacy bullet's
  "shared enemies"). Pirates sign no alliances. With `ai_alliances` 0 the
  AI still proposes alliances to players.
- The team rule (format 10): no war between the two teams, allied, regard
  >= 50, a battle fought together; formats 7-9 keep the old rule.
  TEAM_ACCEPT_TURNS / TEAM_ACCEPT_PCT remain only for them.
- Shared sight: `csight.gd` reads `CState.friendly` (team or alliance).
  Live-battle guests (`battle_side_of`) and the gifts between players stay
  team-only.
- Starting treaties: a story campaign is created with settings `treaties`
  0 (not stored): none (the Brethren's story gives its own letters).
- The Miskito's fall, diagnosed and the start army (2026-10-29, no
  diplomacy rule changed): 72 West seeds at format 10 (baseline 21
  eliminations of the Miskito): in all 21 the English alliance still
  stood at the death; England never attacked and never sat out (the
  sitting-out rule judges human allies only, `_post_call`; an AI ally
  answers at once); the killers were Tierra Firme (14, from Veraguas
  through Talamanca) and New Spain (6) declaring war themselves, France 1;
  England refused the call as too weak. Answering a call on the pooled
  strength of ally and caller (tried) made it worse (27 of 72: England
  dragged into Tierra Firme's war). The lever that paid is the start: the
  only Miskito region facing Tierra Firme overland, Talamanca, began with
  no army; it now starts with one of four (2 warriors, a bowman, a chief;
  `west.gd`, Cabo Gracias and Bluefields unchanged). 72 seeds: Miskito
  eliminated 21 -> 7 (format 10), 18 -> 12 (format 6); a +1 unit at Cabo
  Gracias and Bluefields alone did nothing (21, 17). Doubling the new
  armies (7 / 7) overshot at format 6. No cooling period for a former
  ally was built: no death followed an ended alliance.

**Answering a call to arms pays (as built, 2026-11-02).** The owner (phone,
the West as the Miskito): "England called me to join in on a war with Terra
Firma as Miskito, but it didn't really benefit my repute or relationship
with England, even as I was taking their towns." Diagnosis (reproduced
headless: England attacked by Tierra Firme, the Miskito called): answering
moved nothing (a "called" war only avoided the unprovoked-war repute);
battles and towns won from the common enemy moved nothing with England
(`on_battle` paid `fought_together` +10 only when both had armies in the
same battle; `on_capture` only cost the loser's regard); the call's
proposal lapses after its turn while its window ("called", sitting out at
5 turns) stays open, and a war order declared inside that window was an
ordinary war: repute -10 "unprovoked war" (-30 on a trade partner); and
the starting treaty's +30 faded 1 a turn the whole time. Ignoring the call
already cost regard -20 and repute -5.

- **Rule** (`campaign/cdip.gd`). Answering a call (the inbox, or any war
  order on the enemy while a call against it is open: `war_answers_call`,
  the war is "called" and answers every open call) keeps faith: the
  caller's regard of the answerer +15 (`REG_KEPT_FAITH`), the answerer's
  repute +5 (`REP_KEPT_FAITH`, the mirror of the refusal), and an
  `answered [[a, b, c, turn]]` record (optional key, absent = none, sorted;
  no `CState.VERSION` bump: a new key with a default read). While the
  record lives (caller and answerer allied, both at war with `c`, all
  alive), each settlement the answerer takes from `c` gives the caller +8
  (`REG_CALL_TOWN`) and every other faction at war with `c` +3
  (`REG_CALL_TOWN_OTHER`), index order; each battle won with `c` on the
  losing side +2 (`REG_CALL_BATTLE`, once per caller and battle). The
  record goes at the caller's (or answerer's) peace with `c` (`on_peace`)
  and at the end of a turn when no longer live, so the gains stop. An AI
  answering an AI's call keeps faith the same way. Ignoring: unchanged
  (regard -20, repute -5, an AI caller leaves).
- **Numbers.** An alliance today earns almost nothing from the rules: 12
  AI seeds x 60 turns at format 10, the positive regard events between
  allies were `fought_together` alone, 1.3 (Rome) / 1.1 (West) a pair per
  ten turns, the mean regard while allied 0.3 / 2.4; so a standing
  alliance is carried by its start, the treaty's +30 (`REG_TREATY`), which
  the fade spends in 30 turns. Answering and taking two towns is 15 + 2 x 8
  = 31, one treaty's worth: it lifts the caller's regard over
  `NO_WAR_REGARD` 30 and the alliance floor 25 by itself, and halfway to
  the team's 50 from a starting treaty. The owner's case: England's regard
  30 -> 45 (answered) -> 47 (a field battle) -> 55 -> 63 (La Guaira, Coro),
  repute 0 -> 5; the Brethren, at war with Tierra Firme, +3 a town.
- **The AI.** No decision code changed (no knob): the caller's higher
  regard feeds `CAI.why`'s score for the answerer's proposals and the
  no-war line as any regard does; the AI's own answer to a call is
  unchanged (`CAI.why "call"`: the gains are not weighed; a knob if ever).
- **The view** (`game/campaign/campaign_panels.gd`). The turn report and the
  battle result show every gain of a call, small ones included: "Kept faith
  with England against Tierra Firme: their regard of you +15.", "Took La
  Guaira from Tierra Firme, England's enemy: England's regard of you +8.",
  "Beat Tierra Firme, England's enemy, in battle: England's regard of you
  +2.", "Your repute: +5 (kept faith with England)."; the regard log on the
  diplomacy screen says "you answered their call to arms", "you took a city
  from their enemy", "you beat their enemy in battle"; the call's inbox
  text adds what answering earns.
- **Measured** (`tests/campaign_sim.gd`, 72 seeds x 60 turns, HEAD ->
  as built; the per-seed diplomacy tallies are in its `--json` line): Rome
  formats 6 and 10 and West format 6 identical seed for seed (no AI call is
  answered in Rome; no diplomacy below format 10); West format 10: 19 of
  72 seeds identical, eliminations 35 -> 35 (Brethren 15, England 2, Itza 9,
  Miskito 9, each unchanged), battles 47.8 -> 47.7 a seed, field 3.5 ->
  3.5, wars 9.75 -> 9.68, calls answered 1.10 -> 1.10, refused 1.86 ->
  1.82, alliances standing at turn 60 3.82 -> 3.82; per seed 1.1 calls kept,
  0.25 towns and 0.25 battles paid. Pins: `campaign_sim --format=10` West
  seeds 1, 4, 5, 6 moved; Rome, formats 6 and 8, `ROME_20` and the AI
  goldens unchanged.

### Settlement attacks

- v1: attacking a settlement is a field battle in which the garrison joins the defender.
- As built (October 2026): every settlement has its own battle map with
  streets, walls and gates (section 4 "Battle maps: woods and settlements").
  Ladders, a ram and tower engines since 2026-10-07 (section 4 "Siege
  equipment and wall towers"); siege towers are later.
- Sieges (as built, October 2026, state format 4; CAMPAIGN.md "Sieges and
  battle odds"): marching into a hostile settlement lays siege by default
  (Assault, the battle at once, is one tap away). Since format 5 (free
  movement) marching in raids, and laying siege or storming is chosen;
  since format 6 (the overworld) moving onto the city lays siege from its
  ring and besiegers also go hungry once the city's supplies run out. A siege cuts the city's
  income, recruiting, building and growth, runs down its supplies (2-4
  turns by level, +1 with granaries) and then starves the garrison until it
  surrenders. Each turn the besiegers may storm it (a settlement battle),
  the defenders may sally, and an army of the owner's side marching in
  relieves it; sallies and reliefs are field battles on the region's
  terrain with the garrison riding out. Every battle shows its odds (the
  battle formula's prediction) as a balance-of-power bar.

## 3. Pending battles

A battle created during planning or resolution becomes a *pending battle* on
the campaign state rather than blocking the turn. It can be resolved by:

1. Auto-resolve.
2. Solo real-time battle against the AI (pause and slow-motion allowed).
3. Live co-op battle after pinging the other player.

Rules:

- The turn cannot advance past a pending battle; it must be resolved first.
- Battles the player starts during their own planning can be fought immediately.
- Battles started by the AI wait for the affected player's next session.
- Armies within reinforcement range join the battle, including the ally's.
- If the ally's army is in range and they are offline, the present player
  chooses per battle: wait for the ally (the battle stays pending and they are
  pinged), or take command of the ally's army (the ally is notified).

## 9. Milestones

1. **Battle sandbox.** Deterministic per-soldier sim, MultiMesh rendering,
   touch controls, infantry melee, morale. Benchmark on both phones.
2. **Full battle mechanics.** Pikes, missiles, cavalry, retreat, battle AI.
   Done: pike walls and multi-rank pikes, archers and javelins with
   projectiles, cavalry charges and knockdowns, bracing, withdrawal and the
   per-unit battle result, the battle AI, multi-select and group moves,
   mixed-army and test scenarios, balance matchups (`tests/matchups.gd`).
   Deferred: horse archers, fatigue, and line-of-sight past friends for
   javelins at soldier level (it is checked unit to unit).
   Then terrain height (see "Terrain height: as built"); vegetation and map
   generation from the campaign map come with milestone 3.
   Then (battle depth): artillery (bolt and stone throwers) as above.
3. **Minimal campaign.** Small map, armies, recruitment, buildings, economy,
   pending battles, auto-resolve, campaign AI, diplomacy states.
4. **Async backend.** Save store, turn submission, Discord pings, hosted on Proxmox.
5. **Live co-op battles.** Lockstep over the relay, unit gifting, reinforcements,
   desync recovery. Built 2026-10-05 (section 5 "Live battles: as built");
   reinforcements arriving from the map edge are still to do.
   Battle maps with character (woods, settlement maps with walls and gates,
   ground palettes, stronger shading): built October 2026 (section 4).
6. **Depth.** Siege equipment (ladders, towers), more factions and units, tech, enemy-control mode.

## 10. Main risks

1. Per-soldier sim performance in a phone browser.
2. Touch controls for real-time tactics.
3. Battle AI good enough to be worth fighting.
4. Keeping the sim deterministic as features are added.
5. Scope creep in the campaign layer.

## 11. Future themes: the American West (not started)

Once the Rome game is where we want it, the same engine should carry a
second, fantastical American West campaign with hammed-up factions. It is a
content pack over the existing engine, added non-destructively: nothing in
the Rome data changes, and the shared sim, campaign rules, lockstep, server
and tooling are untouched except for the new mechanics below. It is also the
stress test for the sprite pipeline (section 8).

**Factions (sketch).** Many distinct tribes (Comanche as the best cavalry,
Iroquois woodland infantry, Apache raiders who win by attrition); colonists
as a militia spectrum (Crockett-style frontiersmen with rifles and cover,
cheap brittle farmers, mounted rangers, Quakers as a non-combat campaign
bonus); Mexican militia and lancers; French trappers (woods, rivers, trade
with tribes); the British Empire as the "Roman" line-and-artillery faction;
Spanish horses and mercenaries as a recruitable market; Chinese medicine
men (healing, morale), explosives (sapper gear using the equipment objects)
and the railroad. Faction character comes from stat tables and per-faction
AI profiles, the way skill profiles work today.

**What carries over.** Campaign core (regions, armies, async turns,
proposals, gifting, sieges as a fort holding out); the battle sim
(formations, morale, occupancy grid, equipment objects, artillery); siege
structure (a stockade fort is a walls-1 city, blockhouses are towers with a
cannon); ammunition types and the ammunition wagon (ball, buckshot, shell,
dynamite, wagon trains); animal roles (mustang vs draft horse is the
camel/horse split with different numbers); AI profiles.

**New mechanics.**
1. Firearms: a volley mode on the missile code (long reload, high damage,
   morale shock, smoke); rifles slow and accurate, pistols a cavalry melee
   bonus.
2. Cover and line of sight: terrain that reduces hits and blocks sight
   (woods, rocks, buildings), reusing the wall shelter knob; makes ambush and
   "fighting from the trees" real tactics.
3. A railroad graph laid over the region map: buildable, raidable, a
   movement and supply network.

**Preparation while building Rome.** Keep unit types, ammunition, buildings,
animals and faction AI knobs as data tables rather than code branches, so a
theme is a data folder plus its art. Smaller units (companies of 30 to 80)
mean every balance number is re-fitted; the fit-the-formula tooling from the
siege work is what calibrates a new theme. Victory conditions for tribes
(land and buffalo, not cities) are the open design problem.

### Story campaign: "The Brethren's Due" (agreed 2026-10-14; steps 1-2 built 2026-10-15, see "as built" below)

A single-player (co-op optional) story campaign on the Caribbean pack that
teaches how the world works through events the player must answer, not
"go here, do this" tasks. Agreed with the user: **swashbuckling with a dark
edge**, **about 45 turns** (4-6 hours), **three endings**, **co-op as an
option**.

**Premise (c. 1665).** You are a pirate crew's quartermaster; turn 1 opens
the morning your captain, Josiah Vane, is hanged at Port Royal. The crew
votes you captain and you slip out on one battered sloop with a Spanish
guardacosta on your tail. Hidden goal: Vane's dying words of "a free port
where no flag but ours flies" -- a pirate republic the nations must
recognise (after Nassau, 1706-18), revealed only in Act 3, foreshadowed by
the pages of Vane's logbook.

**Characters (they talk the player through the game).** Mercy Teague, the
quartermaster: blunt, the crew's voice (plunder, shares, morale, mutiny;
"The crew votes, Captain. Remember that."). Isaac Lindo, a Port Royal fence
and fixer: smooth, amoral (selling plunder, the letter of marque,
diplomacy; whose side is he on?). Josiah Vane, dead: his logbook pages
teach sailing and the wind and reveal the goal.

**Antagonists.** Don Rodrigo de Mendoza, admiral of the Armada de
Barlovento (Spain's real anti-pirate Windward Fleet): patient, honourable,
personal once you take his treasure; his patrols grow with infamy.
Governor Sir Thomas Ashby of Jamaica: the patron who issues your letter of
marque and sells you out when England makes peace with Spain (the real
Treaty of Madrid, 1670). "Le Boucher" Jean-Baptiste Nau (after
L'Olonnais): a cruel, charismatic rival for crews and fame whose
atrocities bring Spanish reprisals on every pirate.

**Beats.** Prologue (turns 1-4, the tutorial): the chase (run west with
the wind or turn and fight: sailing, a first sea battle), the hungry crew
(a prize or a fishing village: plunder and shares), Tortuga (the first
haven: crews). Act 1 "Brethren" (5-15): the crew's purse pressure
(grumbling, desertion, mutiny threat), hurricane season (shelter or risk an
unguarded prize), Le Boucher's massacre brings a Spanish punitive raid on
Tortuga (defend the haven: a land battle), then hunt him or join him.
Act 2 "The Commission" (15-30): Lindo brokers Ashby's letter of marque
(English ports, plunder bonuses); the flota at Havana (build a real
fleet, ally the Miskito and other captains); Mendoza's Armada hunts you
and blockades your havens; midpoint twist: peace between England and
Spain, the letter revoked, Port Royal shut, a price on your head (escape
the harbour under fire if you are there). Act 3 "The Free Port" (30-45):
the goal revealed (hold a fortified haven for N turns, a fleet able to
beat the Armada, enough plunder to buy recognition); the Brethren council
(persuade, buy or beat the rival captains, Le Boucher if alive); the great
raid on Cartagena or Panama to fund it (forts, street fighting); the
finale: Mendoza's Armada attacks the free port, a combined sea and harbour
battle. Endings: **the Republic** (you hold), **the Pardon** (take the
King's pardon and betray the Brethren to Ashby: rich, safe, despised),
**the Legend** (you go down fighting; the chronicle sings of it).

**Pressures, not quests.** The screen shows running pressures instead of a
quest log: the crew's purse (turns since plunder), the Armada's attention
(infamy), patron favour, the hurricane season clock, haven safety. Events
fire when they cross thresholds or when the scripted actors move. An event
arrives as news with 2-3 responses and consequences ("A Spanish frigate
lies careened at Isla de Pinos, helpless. Mercy wants her; Lindo says it is
bait."). Characters speak on first sight of a mechanic, when a pressure
rises and after big results: they react, they do not assign. Le Boucher,
Mendoza and the flota act on their own clocks, so the player is always
answering someone else's move.

**Co-op (optional).** The partner is a second captain of the same
Brethren: their own ships and crew, one shared story. Story choices are a
**crew vote** between the two captains (agree: it passes; disagree: Mercy
calls the vote by each captain's fame and crew, and the loser's crew
grumbles). The endings can split: one captain may take the Pardon and
betray the other, who fights on (the dark edge).

**Build (later; about 4-5 steps).** A scripted West campaign: a fixed
start state; a data-driven event system (conditions on the state, choices,
effects) that is deterministic and in the campaign rules, so it works
online and in co-op; a dialogue panel with portraits; the pressure
display; the scripted actors (Le Boucher, Mendoza's Armada, Ashby's
favour) as AI factions with story hooks. Everything else reuses the
existing systems.

**As built, step 1 (2026-10-15): the story engine, the Prologue and Act 1, solo.**
- **Engine** (`campaign/cstory.gd`, campaign rules: integers, the state's
  RNG, arrays in index order). The script is data
  (`campaign/data/story_brethren.gd`): characters (name, role, badge
  colour), the start, the pressures' numbers and the events. An event has
  `when` (all must hold: turn range, flags set / not set, a pressure at or
  below a threshold, the attention, a captain's fleet near a region, a
  region owned / lost, the hurricane season, a storm on the map, a siege by
  or of the player, any plunder, plunder within N turns, an actor alive or
  gone, gold, a timer, ships), or is fired only when scheduled (`if`
  re-checked when due); `once` (default) or `every N` turns; lines
  `[speaker, text]`; effects on firing; 0-3 choices, each with a hint, a
  `need` (greyed with a reason when not met), a reply and effects; a
  chronicle line; a map focus. Effects: gold, plunder (counts as plunder),
  a pressure, infamy, fame, flags, schedule an event N turns on (0: at
  once), timers, the act, crew / hull %, companies joining at a region,
  losing the weakest ship, gambles (also by fame), spawn / place / goal /
  home / hold / chase / release / remove / join a scripted actor, a sea
  battle with an actor now, a raid (an army lands and storms a settlement
  now: a land battle), a story sack, the flagship's stored voyage, a
  hurricane east of the flagship, war / peace.
- **State**: one optional key `story` (key, y0 years added to the
  calendar, act, `cap` the captains = human factions, pressures, flags,
  fired, sched, timers, pending, log, actors, battles opened, plunder seen,
  mercy). Normal campaigns never get it (and no fleet gets `sto`), so Rome
  and West are byte-identical. `CData.year_shift` (set by `use_state`)
  moves the calendar: the story starts in summer 1665.
- **Flow**: events fire at the end of a turn (after the turn number moves
  on), after a choice and after a battle. A choice waits like a pending
  battle: `resolve_turn` refuses while any is pending; `CStory.answer(st,
  f, id, k)` is a pure function like `apply_battle` (each pending entry
  names the captain who answers: two captains fit, the co-op crew vote is a
  later step). A choice that opens a battle sets phase "battles". Battles
  the story opened, or with an actor's fleet in them, set `won_<tag>` /
  `lost_<tag>` (read from the battle's event); AI-only losses set
  `gone_<tag>`. A captain left with no ship and no land is spared by
  `check_eliminations` while rescues are left (2): a battered sloop at the
  haven and "Cast ashore".
- **Scripted actors**: fleets tagged `sto` that the AI's fleet plans skip
  (`cai_fleet.gd`: plans, merges, debt scuttling); the story moves them in
  step 5 of the turn: `chase` (the nearest captain's fleet, until a turn,
  then home), `hunt` (the Armada: a captain's fleet within 25 + attention
  cells while the attention is 35+, else its home port), `goal`, `home`
  (then back to the AI), `hold`; a `ttl` removes one. The guardacosta San
  Telmo (a New Spain sloop) chases the player for three turns; Mendoza's
  Armada de Barlovento (two frigates and a sloop at Havana) hunts by
  attention; Le Boucher is a French fleet (L'Olonnais sailed under a French
  commission from Tortuga) the story moves; Ashby is England with the
  favour pressure.
- **Pressures** (end of turn): the crew's purse +6 a turn without plunder
  (+2 while 300+ shares are owed), - plunder / 6 (max 60); shares owed +
  half of plunder; Spain's grudge (heat) -1 a turn; attention = infamy +
  heat; the haven drifts 5 a turn toward 40 + 15 a walls level + 15 with
  an army of ours there - attention / 4 (0 when lost); favour moves only by
  events; the hurricane clock is read from the season and the storms (no
  state). Lindo's fence (a timer): plunder pays 25 % more.
- **Start**: the West pack, the Brethren played; the player holds only
  Tortuga (Port-de-Paix; Trujillo goes independent), 200 gold, infamy 5,
  peace with the Dutch, England and France; one sloop (hull and crew 70)
  off Port Royal with a company of cutlass men aboard, under "The Captain";
  victory at 30 regions / 5 great cities.
- **Script** (state turns 0-14): Gallows Point; the chase (run west with
  the wind: the flagship's voyage, the San Telmo gives up; fight: a sea
  battle now; bluff: a 55 % gamble, else a battle with the first broadside
  hers); Vane's logbook on the trades; the hungry crew (the Santa Catalina
  becalmed off Cabo Cruz for three turns with 250 in silver, or the fishing
  village: 120 plunder and infamy, or tighten belts); Tortuga on arrival
  (crews: buy a round, promise shares, volunteers); Lindo's letter (his
  fence, pay Vane's debt, burn it); Act One; the purse's grumbling (40),
  desertion (65) and the crew's vote (85; a speech is a gamble by fame);
  Le Boucher arrives (turn 5); the hurricane (season, turns 6-10: shelter,
  the treasure nao in the storm's path, or ride it out); Maracaibo
  sacked (turn 8); the warning (turn 9) and the Spanish reprisal on
  Tortuga a turn later (four companies land and storm it: a land battle);
  Mendoza's letter (attention 30) and the Armada sailing (35); strangers
  in Tortuga (haven below 30); Le Boucher's bargain (turn 12: hunt him at
  the Ile-a-Vache, join him, or let him go); End of Act One (turn 14).
  First-sight logbook pages: the wind, shares, havens, hurricanes, walls.
- **Balance probes** (formula): the San Telmo fight is won about 70 %; the
  reprisal holds 13 % with only the garrison, 30 % / 53 % / 73 % with one /
  two / three companies of ours in Tortuga; Le Boucher careened at the
  Ile-a-Vache (hull 50 %, crew 60 %) beats a lone sloop every time and loses
  to two of ours about 63 %.
- **View** (`game/campaign/story_view.gd`): the dialogue panel (a
  coloured initial badge per character, name, role, the lines; the
  narrator in parchment colour; choices with their hints; on a short screen
  the scene and the choices are two pages), the reply, "Look at the map"
  (the strip's Decide button reopens it; End turn does too); the pressures
  strip under the top bar (five gauges, colour by danger; a tap opens the
  story log with each pressure explained); the story log (also Realm >
  Story log); captions over the story's fleets, the haven's safety ring and
  the lair while it is hunted; the map centres on what an event is about.
  New campaign screen: "Story: The Brethren's Due" (offline). Chronicle
  lines for the story's big moments. Testing aids: `--story=seed[:turns]`,
  `--story-seen=N`, `--story-choices`, `--story-log`.

**As built, step 2 (2026-10-15): Act 2, Act 3 and the three endings, solo.**
- **Script** (`campaign/data/story_brethren.gd`, state turns; about 60 new
  events). Act 2 "The Commission" (15-29): the Armada refitted (it hunts
  from attention 30, respawned if Act 1 sank it); Ashby's commission
  through Lindo (needs patron favour 30, or 400 gold to buy his signature,
  or "No flag but ours": England's real letter of marque, `CSea.grant`,
  with England at war with both Spains so Spanish plunder pays +50 %);
  the flota (Lindo's news at 16-18 with three ways to a fleet: buy a
  brigantine, the Miskito, steal a ship; the careened frigate at Isla de
  Pinos, 50 % bait with the Armada behind the island; King Jeremy's war
  canoes and warriors; Tom Hesketh's Ranger for shares or gold); the real
  flota at Havana (hunt it: a sea battle when within 3 cells of any of its
  fleets, or shadow it for a straggling galleon, or let it go; taken,
  silver, Mendoza's vow and a frigate more); the Armada blockading
  Tortuga at attention 40 (break it, wait, or bribe a captain); the
  Treaty of Madrid (turn 22): peace England-Spain, the letter revoked,
  war with England, favour 0, the Armada hunts from 20; at Port Royal,
  run the gauntlet (a sea battle) or slip out (a gamble by fame); Ashby's
  price on your head (HMS Oxford chases you 4 turns); Lindo's loyalty
  (outbid Ashby, trust him: a 55 % gamble, or cut him off); Le Boucher
  as your ally (his church-burning: look away, rebuke him, cast him out
  to Spain) or as a rival (hunt him, sell his careening place to
  Mendoza); End of Act Two. Act 3 "The Free Port" (30-44): Vane's last
  pages reveal the goal (raise the walls with gold or with the crew);
  Lindo's or Mercy's arithmetic; Tortuga retaken if lost (from Act 2);
  Le Boucher returns (frigate and brigantine) or, if he sailed with you,
  turns his coat and sells your walls to Mendoza; the Brethren council
  (a speech: gamble by fame; buy the votes, 600; or beat Le Boucher in
  Tortuga road before them all: a sea battle, then he hangs at low
  tide); won, Hesketh, Black Ned Corbin's two ships and four companies;
  split, half the captains go to Le Boucher; the great raid (Cartagena
  1500 plunder or Portobelo 1000; off the harbour storm it at dawn: a
  land battle with a quarter of the defenders caught asleep, or bribe a
  gate for 300: half of them and the walls a level lower; six companies
  of the Brethren land with whoever is aboard); the King's pardon (36-41,
  every 3 turns: take it, keep the letter, burn it); recognition when the
  chest is full (the Dutch squadron in the road: the Armada loses its
  strongest ship, two companies); Mendoza's last letter (38: the Armada
  gathers with a galleon); the night before (40: meet them at sea, fight
  from the walls with three companies more, or a kept pardon); the
  finale (41): the Armada attacks the fleet in Tortuga road (a sea
  battle, the fort's batteries with us), then lands 3 companies after a
  win, 7 after a loss, 6 against the walls; at sea with no port left, a
  last sea battle. Endings: **the Republic** (the finale's land battle
  held), **the Legend** (lost; or the last sea battle; or every captain
  gone: `END_OVER`), **the Pardon** (1500 gold, peace with England and
  Spain, infamy gone, favour 100); turn 44 without one: the Republic if
  Tortuga is ours with 2 parts of the goal, else the Legend.
  Tips (first sight): letters of marque, the flota, blockades, a sea fight
  (real time or at once), walls and forts, the free port. Characters
  added: Jeremy (King of the Mosquito Coast), Tom Hesketh. `MERCY` 3.
- **The free port** (`CStory.fp_parts`): fort (Tortuga held with walls 2+,
  unblockaded, unbesieged, 5 turns; lost resets it), fleet (the captains'
  power at least 80 % of the Armada's: in Tortuga road with walls 2 the
  batteries make that about 85 % to win), chest (1500 gold: plunder
  since the reveal and what events pay in). State `story.fp {held, gold}`.
- **Engine** (`campaign/cstory.gd`). Conditions: flota / noflota, blockaded,
  capt / nocapt (a captain the story made, `captains[].sto`), fp / fp_ge,
  walls_ge, fame_ge, sea_pending, any [...]. Effects: dip2 (two other
  factions), marque / unmarque, ship (joins the flagship), actor_add /
  actor_lose / actor_att / until / blockade (a new actor mode: lie off a
  port until a turn, then hunt), build (a chain level), slight (walls
  down), assault (the captain storms a settlement now: a story landing
  party plus everyone aboard within 5 cells), weaken, desert (a story
  captain of ours becomes an actor of another faction), free_port,
  fp_gold, ending; spawn takes a home; sea_battle takes a tag and "they
  attack" (the captain defends: port batteries count). A battle opened by
  sea_battle / raid / assault sets `bt_<tag>`; a raid on a settlement with
  someone else's battle pending waits for it (`story.rq`, this turn); a
  hunting or chasing actor rests 3 turns after a battle (`rest`); the
  flota's fleets are tagged "flota" in story battles (`hunt_flota`).
  `_ending`: `story.end`, `end_t`, flags `ended` / `end_<k>`, the stats
  counted, every actor released, nothing pending or scheduled, no event
  after it: the campaign plays on as a sandbox. `story.sx` (ships taken,
  towns sacked, battles won / lost) is counted from each turn's events.
  Outside cstory: `cturn.resolve_turn` calls `CStory.end_turn` also when
  the game is over (the story's Legend), `cfleet.end_of_turn` launches no
  ship into a story fleet (`sto`). All new state is lazy and story-only:
  Rome and West are byte-identical (`CState.VERSION` unchanged).
- **View** (`story_view.gd`): the Free port gauge (shown once revealed; its
  tooltip and the story log list the three parts and their progress), the
  favour text after the treaty, captions for the new actors, prizes in
  gold, the flota once seen, a dashed ring on the great raid's target, the
  haven captioned "the free port"; the ending screen (title, a line, the
  epilogue paragraph, "What became of them": a fate for each of the seven
  characters by ending and flags, "The Captain's account": plunder, ships
  taken, towns sacked, fame, battles won / lost, infamy; "Continue in the
  sandbox" or "The story so far"; the log has "The ending" after it);
  `campaign_screen._next_step` shows the story's news before pending
  battles and the ending before the game-over panel.
- **Testing aids**: `game/campaign/story_autoplay.gd` plays a story headless
  (choices by path: first, random, or scripted for the Republic, the
  Pardon, the Legend; the scripted captain wins his battles except the
  Legend's finale; fleets sail for the raid, a weaker prize, else home; a
  sloop when shipless and buccaneers at the haven). `--story=seed:turns
  --story-path=... --story-show=ID|ending`.
- **Balance** (formula; `scratchpad` probes). Sea (power x 85-115 % roll,
  defenders in their port x (110 + 15 x walls) %): the Pinos frigate and
  the straggler are sure for an Act 2 fleet (sloop, brigantine, two
  canoes, about 400), a lone sloop never; a flota part (galleon and
  frigate, about 840) needs an Act 3 fleet (about 1070: 97 %), the whole
  flota (about 2100) is out of reach; HMS Oxford falls to the Act 2 fleet
  (98 %); Le Boucher at the council (about 610) 45 % with Hesketh, sure
  with the council's ships; the finale Armada (about 1630) against an Act
  3 fleet in Tortuga road 26 %, against a strong one (about 1690) 100 %,
  recognised (no galleon, about 1060) 100 %. Land: the finale with walls
  2 against 6 companies holds 22 / 59 / 83 / 92 % with 0 / 2 / 4 / 6
  companies of ours (3 after a sea win: 69-99 %; 7 after a loss: 16-88
  %); the great raid on turn-0 garrisons by surprise 2-18 %, with the
  bribe Cartagena 23 / 41 / 60 % and Portobelo 37 / 57 / 74 % with 0 / 2 /
  4 companies of ours aboard (the AI's armies there by then vary a lot:
  the preview shows the odds). Random-choice bots on the formula end in
  the Legend most often (the sandbox's nations take an ungarrisoned
  Tortuga), sometimes the Pardon.
- **Checked**: `tests/story_test.gd` PASS (step 1's checks; step 2's
  effects one by one; the three scripted paths reach their endings,
  twice the same and through JSON every turn, seven fates each; 8 seeds
  x 45 turns of random choices end in one of the three), campaign_test,
  pack_test, campaign_sim hashes unchanged, online_e2e (Rome, West), go
  test, check_scripts. Open: co-op (the crew vote), portraits, the story
  online, a real-time playtest of the finale.

**As built, step 3 (2026-10-16): co-op crew vote, the story online, portraits.**
- **Two captains** (`CStory.new_story(name, seed, settings, key, coop)`): the
  lead is the Brethren (Tortuga's owner), the partner plays the **Miskito**
  faction (script `PARTNER`, `PARTNER_START`: "Captain Rook", a sloop
  "Mosquito Queen" with a company of warriors off Port Royal, the Cabo
  Gracias a Dios as his haven and a small garrison; peace with England,
  France and the Dutch, war with Spain; the West pack gets no new faction, so
  solo and sandbox hashes are untouched). Humans are allies (one team).
- **The vote** (pure, in `campaign/cstory.gd`): with two living captains a
  fired choice's pending entry carries `v: []` (votes `[captain, choice]`,
  in arrival order); solo entries have no `v` and are byte-identical to
  before. `answer(st, f, pid, k)` records f's vote (a captain votes once;
  `need` conditions apply per voter) and returns the state with the choice
  still open; the turn does not resolve (`blocked`). When every living
  captain has voted: **agree: it passes**; **disagree: Mercy calls it by
  weight** (`vote_weight`: 10 per point of the captain's best fame, 1 per
  10 % of each ship's crew, 1 per 10 men aboard or in his armies; **a tie goes
  to the lead**), the heavier side's choice carries, the flag `crew_split` is
  set and the **loser's crew grumbles** (-6 % crew and men). Effects apply to
  the lead captain (the script is written for one "you": Tortuga, gold,
  units); crew, hull, fame and infamy effects apply to the partner too. The log
  entry keeps `v` (both votes) and `w` (the winner's faction, -1 when they
  agreed); the story log, the vote result dialog and the epilogue read it. A
  vote whose last captain falls is settled by the other's (`settle_ready`,
  run by `check`). The order of the votes does not change the result.
- **View** (`story_view.gd`): the choice shows "Your vote, <captain>" and the
  other captain's vote once it is in; hot seat hands the device to whoever
  has not voted (`--story-nohand` skips it for screenshots); after the last
  vote a result dialog shows both votes with their portraits, Mercy's word
  (one mind / split, who carried it) and the winner's reply. Online, a voted
  captain sees "Waiting for <captain>"; the read markers live in the seat's
  session.
- **Online** (`game/net/online_campaign.gd` `answer_story`; server kind
  `"story"`): the client runs `CStory.answer` and uploads the state with the
  version it came from (compare-and-swap; on a conflict the answer is
  re-applied to the newer state while it still applies); the server checks
  only that the turn did not change, no pending battle vanished, the hash
  changed and the seat is alive, stores `{f, pid, k}` as the inputs, and
  reads `story.pending` for notifications ("the crew is voting" mentions the
  captain still owed an answer, `StateMeta.StoryWaiting`). Other clients
  re-run each vote from its parent (`verify`); `resolve_now` and the
  auto-resolve refuse while a choice is open. New campaign screen: "Two
  captains (hot seat)" and, online, "The Brethren's Due: two captains".
  `statemeta` needed only the `story` block (no faction change: battles are
  read from armies and fleets as before).
- **Portraits** (`game/story_portrait.gd`, vector like the faction emblems):
  Mercy, Lindo, Vane, Mendoza, Ashby, Le Boucher, Jeremy, Hesketh, the crew,
  the Captain and Captain Rook; `tests/portrait_gallery.gd` renders the contact
  sheet at 96 and 48 px. Shown next to every spoken line, in the vote
  dialogs and on the choice cards (the portrait of whoever answers in the
  choice's `say`). A character without a portrait shows its faction's mark
  (`CHARS` `mark`), else the coloured initial.
- **Format**: `CState.VERSION` is **not** bumped: the new keys (`v` on a
  pending entry, `v` / `w` on log entries, a second captain in `cap`) only
  appear in a co-op story, which did not exist; every earlier state means
  what it did. The rules hash changes (online clients must reload).
- **Tests**: `story_test.gd` (the vote: one vote leaves it open and the turn
  held, agree, split by weight, tie to the lead, order independence, JSON,
  45 turns of votes twice the same and through JSON every turn),
  `tests/story_online_e2e.py` (two captains through a scratch server: 14 votes
  through compare-and-swap, one simultaneous conflict re-applied, the split
  vote settled by weight, B re-ran all 23 steps with no mismatch, a refused
  empty answer, the Discord mention), Go `TestParseStateStoryWaiting`.
- **Tortuga on random paths, and the haven shield (2026-10-16)**: random-choice
  bots (30 seeds, 45 turns) lost Tortuga by turn 20 in 21 of 30 runs (27 by
  turn 45): the sandbox's Spain, France and Tierra Firme besieged a 3-company
  haven. Rule (`CStory.shielded`, gated on `st.has("story")`, read by
  `cai.gd` `_shield` and `cai_fleet.gd`): the AI of a nation does not march
  on, siege, assault, raid, hunt in, land against or blockade a captain's
  haven (the script's HAVEN, and the partner's `PARTNER_START` regions) unless
  provoked: the Spanish nations (`SPANISH`) when the captains' attention is
  at the Armada's hunt threshold (35) or more; any nation for 8 turns after
  a captain sacked or blockaded one of its ports (`prov`, recorded by
  `_tally`; a blockade still on counts). England is released by the Treaty;
  the Legend ending lifts the shield, the Republic and the Pardon keep it.
  The story's own attacks (reprisal, hunters, finale, blockade) are effects
  and ignore it; fleets at sea still fight. Reprisal data: ignored warning
  three Spanish companies, heeded warning two (the fort sinks boats).
  Result, 30 seeds: lost by turn 20 21 -> 4, by turn 45 27 -> 9; while the
  story runs 9 (five ignored the warning, two lost the finale, one sold out
  at the Treaty, one provoked Spain). Sandbox hashes unchanged.
- **Provocation taught (2026-10-16)**: Mercy explains the shield in her own voice
  (data `story_brethren.gd`): at attention 20 ("Mendoza keeps a ledger ... page one"),
  at 35 ("The Armada ... weighed anchor"), before a sack (the `SACK_TIP` line on a
  port's card in the overworld), once per nation after the first sack or blockade
  ("{nation} will remember that for a season") and when it cools after 8 turns,
  and the Treaty ("England has leave to come for Tortuga"). Events can be about a
  nation: scheduled entries carry a third item (the faction), the log entry and
  pending entry an `x`, and the view fills `{nation}` / `{adj}`; `act: -1` means the
  current act. `prov` entries are `{f, t, w, r, n}`. **Grudges**: `CStory.grudges`
  lists provoked nations (why, port, turns left) and the attention toward Spain;
  the story log has a Grudges block (attention bar with the 35 mark "the Armada
  sails", one row per nation with its emblem) and a haven's city card says
  "Shielded: no nation holds a grudge" or "At risk: <nations>". **Punitive
  landing**: the first sack of a nation's port schedules a warning line ("Sails off
  the cape") and, 3-5 turns later (moved clear of the turn-10 reprisal by 3 turns),
  two companies of that nation's line troops (`PUNITIVE`) storm the haven (an
  effect, so the shield does not stop it); once per nation, later provocations
  lift the shield as before. No ship is sent (the landing is a raid effect).
  Measured with the 30-seed probe (a sack of a Spanish port forced at turn 14 in
  every seed, since random bots never sack): the landing came in 24 seeds, won
  by the garrison in all but 4 (2 of them where other Spanish troops had joined
  it); with the sack by France 7 landings, 1 lost. Without a forced sack the
  rates are the shield's (4 by turn 20, 9 by 45).
- **Open**: the partner is the Miskito (a story-specific faction would need a
  pack change); effects other than crew, hull, fame and infamy go to the lead
  only; a divided ending (one captain takes the Pardon, the other fights on)
  is not built; no phone look at the vote dialogs.

### Movement (continuous overworld, as built October 2026, state format 6)

- Armies stand on cells and march 8-connected paths to a destination cell
  (A*, ties by cell index) within movement points a turn by their slowest
  arm (foot 200, cavalry only 300, with artillery 150; a cell costs 10 on
  open ground, 15 hills, 20 ridges, +5 in heavy woods, diagonals 14/10);
  marches continue on later turns. Rome to Tarentum: two turns on foot, one
  for cavalry. Sea lanes join port cells (a full turn's points).
- Relief shading (view only, 2026-10-10): the map bakes once an elevation
  field from the grid (ridge 2, hill 1, else 0), blurs it over about 4 cells,
  lights it from the north-west and draws it as one bilinear texture over the
  land, under borders, rivers, roads and armies; slopes facing the light are
  pale and warm, the others dark. The hill hatch marks stay, lighter. No state
  or rules change.
- Zones of control: every army in the field holds a circle of 2 cells
  (fortified 3); paths keep out of enemy zones unless that army is the
  target. An army stepping next to an enemy army attacks it: a field battle
  on that cell. Moves resolve in rounds (one step per army, by id), so
  armies meet where they plausibly meet.
- Moving onto a hostile settlement lays siege from its ring (or storms it
  on arrival); onto your own settlement goes inside the walls; an army
  inside moving onto a besieger sallies; marching on your own besieged city
  relieves it.
- Stances: default, forced march (+50% points, cannot attack, fights badly
  if caught), fortify (immobile, wider zone, longer support reach, a
  defender's bonus), raiding (-30% points, takes half the income of the
  enemy region it stands in).
- Friendly armies within 4 cells (fortified 6) of a battle join it and
  deploy on the map edge facing where they stand. The view shows the reach
  area, zones, support (yellow) and attack (red) lines, paths with this
  turn's end marked, and replays the turn's steps. Details: CAMPAIGN.md
  "The continuous overworld".
- **(2026-11-01) Two armies attacking one.** The owner (West, a native
  faction): "I can't attack when multiple armies attack an army at once. I
  had to back one army off and reattack to get the battle to start", and
  again with three armies on two enemy armies close together. Headless
  probe `tests/multi_attack_probe.gd` (West, the Miskito against Tierra
  Firme; each order through `CTurn.preview` as the view's `set_move6`,
  then `resolve_turn`). Five causes in `campaign/crules.gd`, all silent:
  1. *A battle across a region border vanished.* The battle stands on the
     target's cell, in the target's region; an attacker next to it may stand
     in the neighbouring region. `check_eliminations` (run at the end of the
     turn and after every battle applied) kept a battle only while an
     attacker stood in the battle's region (a rule of the region-hop
     formats), so the battle was dropped and every army freed: no battle.
     Attacking again from a cell in the target's region worked, which reads
     as "back one army off and reattack". On the grid an attacker in the
     battle counts wherever it stands. The AI was hit too: an AI battle
     across a border was dropped when another battle was applied first.
  2. *A second attacker that starts next to the target stood idle.* It
     never steps, so `_step6`'s join does not see it, and `_arrive6`
     skipped a target already busy; support leaves out armies inside a
     settlement and on a siege ring (field armies came in as `reinf` on a
     map edge). `_arrive6` now joins the battle started this turn that a
     target next to it fights in (`_new_battle_of`, `_join6`; a refusal is
     a `move_failed` event). A joiner that does not move records its own
     `from` in the battle (as an attacker of `start_field_battle`) and
     leaves a siege's record alone.
  3. *One battle a region left the attacked army out.* `_contact6` puts an
     army that runs into a free enemy army into the battle already started
     in that region this turn; the army it attacked stayed out (ordered
     1 + 2, the two on X fought Y's battle and X was never fought).
     `_pull_in` now brings the army it ran into, with its side's free
     armies next to it, into that battle on the other side (not for a
     relief, whose battle is the siege's). Enemy armies in adjacent regions
     get a battle each, as before.
  4. *A path went over a target's own cell.* `plan_path` takes the zones of
     the target and its side's armies out of the zone mask, cells included,
     so a march on X could step onto Y's cell (two armies on one cell; with
     cause 1 the battle then vanished). The targets' own cells stay out.
  5. *The zone-of-control lock.* `CGrid.find_path` never entered a zone
     cell, even in the zone the army started in, though `_step6` stops a
     step only on a zone entered from outside: an army next to (or within
     two cells of) enemy army Y could neither march clear nor attack another
     army X ("no route"). `held_zones` takes the zones the army already
     stands in out of the mask for `plan_path` and `reach6` (the reach
     shading), keeping the cells next to that army in (a step there is
     contact) and other armies' zones whole; if a path still fails the
     refusal reads "held in <faction>'s zone of control: attack them or
     march clear of them".
  campaign_test `_grid_two_army_attacks` checks two field attackers, two in
  a town, field and town, two besiegers (the siege's record untouched), two
  targets in one region either order, an attack across a region border, an
  attack on X from next to Y, and marching clear of Y without stepping next
  to it (9 of them FAIL on HEAD). campaign_input_test's merge-glyph set-up
  moved its army out of the enemy's zone (from inside it the merge is now
  allowed). Causes 1, 4 and 5 change the AI's play: the pins move (STATUS).
- **(2026-11-02) The AI reckons with the zones it stands in.** The owner:
  "Let's update the AI's distance estimates", the open item of the bullet
  above. The campaign AI picks two kinds of cells against the side's enemy
  zone mask (`cx["zone"]`, every enemy zone closed): `_toward`'s waypoint
  (about a turn down the destination's distance field, the farthest trail
  cell outside every zone) and `_fall_back`'s refuge (Skilled: a friendly
  field cell or one of our armies, outside every zone). For an army inside
  an enemy zone that mask still read the old lock: a cell in the zone it
  stands in was refused although `plan_path` now lets the march go there.
  Both now take the army's own mask, `CAI._zm_of`: the side's cached mask,
  or for an army inside a zone a copy opened by `CRules.held_zones`, exactly
  as `plan_path` opens it (the zones it stands in passable, the cells next
  to that enemy army and every other army's zone closed). The gathering
  point of an attack (`_attack6`, the lead's trail) keeps the side's mask:
  every gathering army must be able to end its march there, not only the
  lead. `CRules._move_targets6` (the targets list of the view's move menu
  and the test bots) used the plain mask while `reach6` and `plan_path`
  used `held_zones`; it now does too. Nothing else in the AI read the lock:
  its turn estimates (`eta`, `site_dist`, the octile hunt and rally ranges)
  never counted zones, and attack, hunt and siege orders aim at settlements
  and enemy armies, whose zones `plan_path` opens for the march. The case
  is rare: a free AI field army stands in an enemy zone at planning time in
  about 1 army-turn of 1,000 (21 in 6 + 6 seeds), and the changed pick
  showed in 1 seed of 288 (72 seeds x Rome / West x formats 6 / 10); no pin
  moved. Test: campaign_test (the zone set-up of `_grid_two_army_attacks`:
  the AI's mask opens the cell two from Y, keeps the cells next to it).

### Fog of war on the overworld (as built 2026-10-17, state format 8)

Owner's decisions: a player sees, Rome 2 style, its own regions and their
land neighbours, 1 cell round its armies (2 from a hill or ridge), fleets (5 cells round a fleet at sea, 2026-10-23: a masthead lookout; 3 before)
and agents in a city, 2 round its cities (their waters too), and (2026-10-22) the sea
within 2 cells of the coast of each coastal region of its own, 3 for a region with a
harbour or walls 3; a team shares its sight. Out of sight the map shows the **last known** owner and faded
markers of the armies and fleets last seen there (with the turn), never
the live pieces, and no list, panel, battle, raid warning or chronicle
line tells of what is unseen. The AI sees everything. Rules half:
`campaign/csight.gd` computes sight from the state every time (never
stored) and keeps each faction's memory in the state (`factions[f].mem`:
last-known owner and turn per region, at most 400 last-seen markers),
written at the end of each turn and after each battle; the rules never
read sight, so the play is exactly the format 7 play. A campaign option
`fog` (on by default) lets the view show everything (the sandbox, tests).
Details: CAMPAIGN.md "Fog of war".

**The view (as built 2026-10-17, `game/campaign/fog_view.gd`, `fog_layer.gd`).** The sight of the planner's team is
computed once per sight change (a new state, another planner, the setting; `FogView.update`, never per tap) and read
through `FogView` helpers. The fog is one grid-sized texture over the map, trees and towns and under the overlay: a
dark blue-grey wash (66 % at most) where nothing is seen, a one-cell soft edge (3x3 blur, bilinear), the sea beyond the
map's edge fogged too. Region fill and the owner band use the owner as last seen (never-seen land: neutral, no border,
no name; its settlement a grey dot). Armies, fleets, sieges, blockades, wrecks and battle swords are drawn only when
seen, so an unseen piece cannot be tapped; last-seen markers (`CSight.markers`) are faded dashed shields / hulls with
the count and "tN", a tap says "last seen on turn N". Enemy zones, attack links, raid lines and the replay only cover
seen armies. A region out of sight opens a short panel and bar card (owner as last seen, the turn). Diplomacy shows
regions as last seen and the army as far as seen, the chronicle uses `CSight.event_seen`, the Battles list the visible
battles, Goals the key cities as last seen. Creation: "Fog of war: on / off" button beside the other options
(`settings.fog`); testing aid `--all-seeing`. Not covered: the town models' buildings (TownPlan) still follow the true
state.

### The campaign AI's odds as win chances (as built 2026-10-22)

The campaign AI (format 6) decides attacks, sieges, sallies, landings, screens and retreats on the auto-resolve
formula's predicted win chance (`CBattle.odds_of`, the pack's `WIN_EXP` curve) rather than on strength ratios, so the
thresholds keep their meaning whenever the formula is refitted: Easy / Average / Skilled attack at 45 / 55 / 65 % and
retreat (lift a siege, fall back, give up a screen, shelter) below 20 / 30 / 35 %; armies are committed until the chance
reaches 85 / 90 % (Average / Skilled), a siege is preferred to a storm on arrival short of that, and below the threshold
the AI gathers or musters instead. The campaign's AI aggression setting shifts every threshold by 10 points (Calm +10,
Aggressive -10). Skilled never shelters inside the walls. Measured with `tests/ai_odds_probe.gd`; numbers, tables and
the head-to-head in docs/AI.md 12.1.

### The shown odds are the auto-resolve's own (as built, 2026-11-02)

The owner (West, playing the natives): "Sometimes the auto resolve fails against a city, even when it says 100 % victory,
I'm not sure why" and "It seems to happen the most with the natives". **Why.** A battle with a player in it auto-resolves
through the battle sim (`game/campaign/auto_resolve.gd`, AI against AI from the battle's own seed), while every odds box
showed the formula (`CBattle.odds` / `battle_odds`), which knows strengths, walls and ground but none of the sim's hard
rules; and the formula's 999 per mille rounded to "100 %". Two hard rules decide such battles whatever the strengths:
(1) the West towns of the European plan (`MapGen.is_west`: walls 1-2, not a native founder's) have a fort with an
inside and an open town round it; the battle AI storms the fort only with a ram, ladders, poles or guns of its own and at
`FORT_STORM_ODDS` 250 % of the defenders' men x cost (or with the fort holding 35 % of them; `sim/siege_ai.gd`
`_fort_choice`), else it takes the town and leaves the fort be; measured, a ram, ladders or poles without guns never got
into the fort before the town fell (0 of 32 at walls 1, natives and English). A won battle with the fort holding
(`fort_holds`) takes nothing: the siege goes on (`CRules.apply_outcome`). The natives have no guns at all. (2) Stone ring walls (level 2+, any other town: the native towns, Rome) cannot be passed without
ladders, poles, a ram, a tower, guns, gate batterers, grenades or fire (walls-2 gates are not hackable,
`BattleSim.gate_hackable`): the attackers never get in and the time limit gives the battle to the defenders. The plan
previews also passed kit 0 (no siege turns, no poles) where the stored battle uses `kit_of`.

Headless (`odds_probe.gd` in the session scratchpad: the battle built and run as the auto-resolve does, battle seeds
1000 + 77 n, a Miskito / Itza / English army of nine units against the town's own garrison at 100 %):

| attacker | town, walls | kit | shown before | sim battles won | town taken |
|---|---|---|---|---|---|
| Miskito (warriors, War Band, poisoned bowmen, canoe raiders, Cimarron Veterans, chief) | Cumana 1 | none | 100 % | 16 / 16 | 0 / 16 (fort held 16) |
| Itza (warriors, War Band, Holcan, fire bowmen, atlatl, slingers, chief) | Cumana 1 | none | 100 % | 16 / 16 | 1 / 16 |
| Miskito | Cumana 2 | none / poles / ladders, ram, tower | 88 % | 16 / 16 each | 2 / 16 each |
| Itza | Cumana 2 | none | 86 % | 16 / 16 | 2 / 16 |
| English foot (no guns) | Cumana 1 / 2 | none; ladders + ram (2 turns) | 100 / 99 % | 16 / 16 | 0 / 16 |
| Miskito x 2 (5 x the garrison) | Cumana 1 | poles; ladders + ram | 100 % | 8 / 8 each | 0 / 8 each |
| English with a light and a field gun | Cumana 1 / 2 / 2 (army x 2) | none | 100 / 99 / 100 % | 8 / 8 each | 6 / 8, 0 / 8, 8 / 8 |
| Miskito | Cumana 0 (open) | none | 100 % | 16 / 16 | 16 / 16 |
| English foot | Tayasal 2 (stone ring) / 1 (palisade) | none | 100 % | 0 / 16 (all by time) / 8 / 8 | 0 / 16 / 8 / 8 |
| Rome (legion mix, no artillery) | Zeugitana 2 (Rome) | none / ladders, ram, tower | 100 % | 0 / 16 by time / 8 / 8 | 0 / 16 / 8 / 8 |

**Built (view and one pure helper; the resolution, the formula and the AI's odds unchanged).** `CBattle.shown_odds(st, b)`
(the pending battle, or `CBattle.preview_battle(st, attackers, defenders, r)`: the assault a plan would start, with the
siege's kit by now and the attackers' poles, as `start_siege_battle` would store it) = `battle_odds` plus `shown` (the
attackers' chance as a whole %, clamped to 1-99: the formula keeps a roll and the sim can always go either way, so never
100 % or 0 %), and `capture_block` (`block` "fort" / "walls", `no_way` its sentence, `take` the chance of taking the town).
"walls": `shown` 1 % and the band "decisive defeat", "No way through the walls: ...". "fort": `shown` stays the battle's
chance, the box says "Your chance of winning the battle 99 %" with "The fort will hold: with no ram, ladders or guns the
attackers take the town round it and leave the fort be, so even their victory does not take Cumana (the siege goes on).
Bring guns, or starve it out." ("without guns the town round it falls before the attackers' ladders, poles or ram get
into the fort" when they have kit; "The fort will likely hold: the attackers storm it only at 250 % of the defenders'
strength (they have 212 %) ..." with guns and too small an edge), and `take` 1 % (measured: 5 of 112 battles without
guns took the town). The English rows above match the rule seed for seed in kind (212 %: 0 / 8; 4 x: 6 / 8; x 2: 8 / 8). `CBattle.with_shown` caps the field previews (sally, relief, an army in the field) and the sea screen. Every
odds box (`Kit.odds_view`, `Kit.shown_pct`) and the march toasts read `shown`; the plan previews' titles say "if nothing
changes" (the garrison regrows and armies move before the turn resolves); the battle screen's title says the auto-resolve
fights it out with the battle AI. `CBattle.odds` / `odds_of` / `formula` and every AI call are untouched, so no AI
decision, pin or golden moves.

**Open.** The formula (AI against AI) knows neither rule: an AI native army takes a Spanish walled town on arrival by the
formula where the player's could not, and a Rome army storms walls 2 on arrival by the formula where the sim never gets in
(a resolution change would move the pins: the owner's call). The fort's 35 % share is not seen by the campaign (the
battle map places the fort's companies), so with guns and under 250 % a fort holding a third of the defenders may still be
stormed. Natives can take a Spanish walled town only by starving it (no guns in their rosters): a design question for the
owner (let poles or a ram storm the fort in the siege AI, or give the natives the town without its fort). The natives' weights against the fought battles: the native walls measure of 2026-10-31 (equal price, the six
walled native towns, the West set defending) had the Itza at 58 / 4 % at walls 1 / 2 and the Miskito at 18 / 5 %, where
the formula's walls row (fitted to European kit-1 sieges at 39.8 / 33.6 %) predicts about a third; a refit would run
`tools/balance/measure.py tools/balance/plans/native_walls_itza.json` / `native_walls_miskito.json` and the open-field
`tests/asym_probe.gd`, then `tests/campaign_battles.gd --only=fit` with a native row (not done here; no weights changed).
(2026-11-05: both rules and the refit are built, the natives' storm of the fort with poles or a ram too: "The formula
knows the fort and the walls, and the natives' weights refit (as built, 2026-11-05)" below.)

### The formula knows the fort and the walls, and the natives' weights refit (as built, 2026-11-05)

The owner: "I like poles and ram, that fits our actual use case and will match what the player would be doing" (the
battle side: docs/design/siege_and_towns.md "Poles and a ram storm the fort (as built, 2026-11-05)"; the AI: docs/AI.md
58). The open of "The shown odds are the auto-resolve's own": the formula used for AI-against-AI battles knew neither
hard rule, so AI natives took Spanish walled towns on arrival and Rome armies stormed walls 2 on arrival, which the
player's auto-resolve (the battle sim) never could.

- **The fort town** (`CBattle.fort_storm`, read by `capture_block`, `shown_odds` and `formula`). A West town of the
  European plan at walls 1-2 changes hands only when its attackers would storm the fort: a way in (guns of their own;
  a ram, or a gate batterer or fire missiles against a walls-1 fort's timber gate; ladders or scaling poles) and the
  edge that kit needs, the battle AI's own knobs (`AP.row` of the attackers' lead faction's battle skill and style; a
  player's side Average / Balanced as the auto-resolve fights it): 120 / 150 / 180 % of the fort's garrison, counted
  as `FORT_SHARE_PCT` 35 % of the defenders' men x cost (garrison and armies), since the battle AI weighs the storm
  again against the fort's garrison alone when the town falls and goes on with it. Easy attackers (no press) storm
  only with guns at 250 % of all the defenders (the 2026-11-02 rule). Otherwise a won battle ends with the fort
  holding (`fort_holds` in the formula's outcome, as the sim's): the town does not change hands, the garrison is
  kept at 10 % and the siege goes on (`CRules.apply_outcome`).
- **Stone walls with no way in** (`CBattle.walls_shut`: walls 2+, not a fort town, no breach, no ladders, poles, ram
  or tower, no unit that opens a gate on its own): the formula's assault is a repulse whatever the strengths (the
  defenders win; `NO_WAY_KILL_ATT` 12 % of the attackers and `NO_WAY_KILL_DEF` 2 % of the defenders killed, none
  routed; the RNG draws as before). The campaign AI reads it (docs/AI.md 60): no storm on arrival, a siege instead.
- **The texts** (`capture_block`): "The fort will hold: with no poles, ladders, ram or guns the attackers take the town
  round it and leave the fort be, so even their victory does not take Cumana (the siege goes on). Bring poles, a ram or
  guns (ladders come after a turn of siege, a ram after two; scaling poles with a War lodge 2), or starve it out.";
  short of the edge "The fort will likely hold: with a ram the attackers storm it only at 150 % of the fort's
  garrison's strength (they have 120 %) ..."; the walls' sentence names poles. The 99 % cap stays.
- **The natives' weights** (`NATIVE_WALLS_PCT`, `native_walls_pct`): an assault by the Itza or the Miskito on a ring
  of walls (not a fort town) counts the defenders' strength this % more by wall level, on top of `WALLS_PCT_WEST`;
  refit with `tests/campaign_battles.gd --only=fit`, whose native rows are the fought `native_walls_itza` /
  `native_walls_miskito` (the six walled native towns, walls 1-2, 16 seeds, poles, the West set at about equal
  price; the fort storm does not touch these ring towns):

| cell (attacker win %, fought / formula) | fought | formula before | formula after |
|---|---|---|---|
| Itza walls 1 | 36.5 (loss ratio 1.16) | 36.0 (-0.5) | 36.0 (-0.5) |
| Itza walls 2 | 5.2 (1.30) | 32.2 (+27.0) | 5.0 (-0.2) |
| Miskito walls 1 | 9.4 (1.94) | 35.2 (+25.8) | 11.0 (+1.6) |
| Miskito walls 2 | 8.3 (1.91) | 31.0 (+22.7) | 8.5 (+0.2) |

  `NATIVE_WALLS_PCT` Itza 100 / 100 / 136 / 136, Miskito 100 / 127 / 126 / 126 (walls 0-3; walls 3 not measured,
  the walls 2 value). The fought rows moved since 2026-10-31 (Itza walls 1 58 -> 36.5 %, the Miskito 18 / 5 -> 9.4 /
  8.3 %: the builds since, the guns on their towers among them). The 13 European siege and field cells are unchanged
  (within 5 points, the fit PASS); the natives' loss ratio stays informational (the formula's 1.86-2.99 against the
  fought 1.16-1.94: its loss model is shared, not refit). In the open field nothing was refit: `tests/asym_probe.gd
  --scen=asym_field` (24 seeds, equal cost) natives 15 / Spanish 9, against the formula's field defender's edge
  (`FIELD_DEF_PCT` 110: 64.5 % for whoever stands) with no native term; left for a field pass.

- **Measured** (campaign_sim, 72 seeds x 60 turns a pack and format, seeds 1000 + 77 n; HEAD, which the Part A
  build matches seed for seed (the campaign never fights the sim), against this build):

| | Rome f6 | Rome f10 | West f6 | West f10 |
|---|---|---|---|---|
| eliminations | 162 -> 163 | 146 -> 145 | 40 -> 33 | 44 -> 37 |
| battles a seed | 45.9 -> 44.8 | 38.5 -> 38.3 | 57.7 -> 57.2 | 44.7 -> 45.1 |
| sieges started | 227 -> 246 | 194 -> 207 | 314 -> 312 | 268 -> 292 |
| assaults after a siege (won) | 205 (155) -> 223 (168) | 176 (135) -> 186 (148) | 280 (194) -> 277 (195) | 247 (179) -> 263 (193) |
| settlement battles (won) | 2885 (2695) -> 2820 (2627) | 2438 (2285) -> 2437 (2284) | 3747 (3272) -> 3733 (3260) | 2968 (2567) -> 2976 (2563) |
| towns taken by storm / starved | 2695 / 0 -> 2627 / 0 | 2285 / 2 -> 2284 / 1 | 3251 / 4 -> 3223 / 5 | 2562 / 0 -> 2552 / 0 |
| won with the fort holding | - | - | 0 -> 2 | 0 -> 3 |
| native assaults (won) / towns the natives took | - | - | 1033 (933) / 933 -> 1026 (933) / 933 | 588 (512) / 504 -> 577 (502) / 497 |
| Itza / Miskito alive at 60 (of 72) | - | - | 62 / 65 -> 65 / 65 | 54 / 67 -> 59 / 69 |

  Eliminations by faction, before -> after: Rome f6 Epirus 57 -> 59, Syracuse 29 -> 31, Macedon 28 -> 27, Gauls 19 ->
  18, Rome 12 -> 12, Carthage 10 -> 8, Iberians 5 -> 5, Greeks 2 -> 3; f10 Epirus 44 -> 45, Macedon 31 -> 31, Syracuse
  19 -> 21, Gauls 19 -> 18, Iberians 15 -> 13, Rome 7 -> 6, Carthage 5 -> 6, Greeks 6 -> 5; West f6 Brethren 14 -> 14,
  Itza 10 -> 7, Miskito 7 -> 7, Dutch 5 -> 3, England 3 -> 1, France 1 -> 1; f10 Brethren 18 -> 16, Itza 18 -> 13,
  Miskito 5 -> 3, England 1 -> 2, France 1 -> 2, Dutch 1 -> 1. Every European faction within the seeds' noise, no
  tuning round. The AI meets the new rules seldom: a fort holding after a won battle 2-3 times in 72 West campaigns
  (the AI's European armies carry guns at the edge, and a native army that has won the battle has nearly always the
  edge over the fort's share), more sieges begun (Rome +8 %, West f10 +9 %: the AI sits down before shut stone walls
  instead of storming); the West's fall in eliminations (40 -> 33, 44 -> 37) is mostly the Itza (10 -> 7, 18 -> 13),
  within its interval on either format, pooled at the edge of noise (28 -> 20 of 144); not tuned.

- **Pins.** Every campaign_sim row moved in some seeds (format 6 Rome 2, 5, 6, West 2, 3, 6; format 10 Rome 1, 5, West 1,
  5; format 8 Rome 2, 5, 6, West 2, 3, 6) and the AI goldens (57eedaff, rng 3275932353; Easy d3f33b3b, rng 656603057:
  the Rome AI no longer storms shut stone walls on arrival); ROME_20 and the "pack" hash unchanged; `pins.json`
  updated; the rules hash moves; no VERSION bump (no state key added: the formula's outcome carries `fort_holds` as the
  sim's did).
- **Tests.** campaign_test `_shown_odds` / `_fort_edges` (the knobs per level; climb and ram 8 points either side of
  the edge over the fort's share: stormed or not, shown take 1 % when not; the formula with a strong army: without a
  way in every win keeps the fort, with poles none does; Easy: ladders and a ram hold, guns at 260 % storm; the
  formula's repulse at Tayasal's stone walls: 0 of 200 won).
- **Known.** The fort's share is a constant (35 %), not the battle map's fort-first garrison; the formula's capture with poles or a
  ram is certain once the battle is won (measured 161 of 165 native wins), so the thresholds bite only for small
  armies; the natives' loss ratio and their field strength are not refit; the AI's odds do not read the fort rule (it
  storms a fort town it cannot take with guns or kit missing and wins the battle, the siege going on). (2026-11-14: it does now, and the rule
  reaches a storm on arrival: "A storm on arrival is an assault (as built, 2026-11-14)" below.)

### A storm on arrival is an assault (as built, 2026-11-14)

The owner (2026-11-14): "Let's give the walls teeth first", "They shouldn't just be a minor inconvenience". The
first step of the walls work (`~/.cache/sc_walls/options.md` C1 and C2; the garrison and the walls-1 gate wait for
the owner's answers). Two seams let every army walk through walls the battle sim holds.

- **The seam.** A storm on arrival (`CRules._assault6`, and `start_battle` without a siege) is a settlement battle
  with no `kind`; `siege_equipment` and `capture_block` acted only on `kind == "assault"` (a siege's assault). So on
  arrival the formula (AI against AI) never applied the fort rule or the stone-wall repulse, the natives' scaling
  poles were never handed out (in the formula or the battle sim, though "Native siege (as built)" says "on arrival
  too"), and a pending storm's odds box showed no block while the march preview did. Measured at HEAD (West, 72 x 60,
  format 10): 323 of 502 AI storms on arrival at a walls-1 fort town would have been blocked by the fort rule; they
  took the town 87 % of the time; England's 76 such storms were all taken.
- **The rule.** `CBattle.stormed(b)`: a settlement battle that is not a sea battle, of kind `"assault"` or none (a
  storm on arrival). Every wall rule reads it: `siege_equipment` (on arrival: the armies' own artillery and the
  natives' poles, `poles_of`, nothing else; a siege's kit only with a siege's assault), `capture_block` (the fort,
  `fort_storm`, and the stone walls, `walls_shut`), and through them the formula (`formula`: the repulse, `fort_holds`),
  `shown_odds` (the pending battle's box now shows "The fort will hold ..." / "No way through the walls ..." exactly
  as the preview did) and the battle sim's setup (`_build_settlement` passes the poles). No battle kind was added, no
  state key: no `CState.VERSION` bump.
- **Real gate-breakers** (`CBattle._opens_gate`, read by `walls_shut`, which tests stone walls only: walls 2-3, not
  a fort town, no breach): a stone gate is opened by wall-breaking artillery (`CBattle.wall_gun`, the campaign AI's
  siege-gun test moved here: artillery, not a wagon, lobbing (`m_kind` 2: Rome's stone throwers, the mortars) or a flat
  gun of `m_obj` 300+ (culverins 450, fort guns 300, heavy guns 700, naval and ship guns 550)), a gate batterer (the
  torch raiders), grenades (England's and the Brethren's grenadiers) or fire (fire missiles; a stone wall's gate
  burns, slower: `GATE_FIRE_CHIP`), and by ladders, poles, a ram or a tower as before. **Not** by bolt throwers
  (Rome's `bolt`), scorpions or falconets (`light_gun`, `m_obj` 200): their bolts and light shot do not bring a stone
  gate (2,700 hit points at walls 2) down in the battle's time (measured 2026-11-14, a West army with falconets only at
  the native stone ring: 0 of 24 got in at equal strength, the gate never down; at 2 : 1, 9 of 24 got in, 15 lost on
  time). Walls 1 (Rome's, the palisade) and the West forts are not "shut": foot hack a walls-1 gate, the fort rule
  decides a fort.
- **The campaign AI** (docs/AI.md 87) reads the same rule: `_odds_on` on arrival is 0 when `_arrival_block` (the
  `capture_block` of the battle `_assault6` would start) says fort or walls, so a lone army sits down to a siege
  instead (`shut`), and `_storm_win` in a siege is 0 while the assault's `capture_block` says fort or walls.
- **Measured** (`campaign_sim`, 72 seeds x 60 turns, format 10, seeds 1000 + 77 n; the new `--json` "wl" tallies:
  `CRules.tap` rows carry each settlement battle's walls, kit and block; before = this tree without the rule):

| West, before -> after | attacks a campaign | captured | attackers lost | defenders lost |
|---|---|---|---|---|
| fort walls 1: storm on arrival | 6.97 -> 2.29 | 87 -> 86 % | 33 -> 28 % | 89 -> 88 % |
| fort walls 1: a siege's assault | 1.68 -> 6.26 | 58 -> 84 % | 52 -> 36 % | 81 -> 88 % |
| fort walls 2: arrival / assault | 0.32 / 0.06 -> 0.24 / 0.11 | 91 / 75 -> 71 / 100 % | | |
| palisade (native walls 1) | 5.38 -> 4.90 | 85 -> 88 % | 33 -> 30 % | 91 -> 95 % |
| native stone ring (walls 2-3) | 0.08 -> 0.12 | 83 -> 100 % | | |

  West: sieges at walled towns 2.15 -> 6.86 a campaign (mean 3.3 -> 2.7 turns; starved 1 -> 0), walled towns captured
  860 -> 857, England's walled attacks stormed on arrival 99 -> 26 % (captured 103 -> 103), the Miskito's 95 -> 22 %,
  France's 61 -> 23 %; battles 45.6 -> 45.2 a campaign, eliminations 22 -> 26, first capital taken median turn 44 ->
  48; regions at turn 60 within the seeds' spread (New Spain 10.88 -> 10.61, Tierra Firme 11.54 -> 11.33, England
  4.96 -> 5.28, France 5.12 -> 5.69, the Dutch 6.76 -> 6.62, the Itza 4.40 -> 4.43, the Miskito 4.93 -> 4.62).
  Rome (no fort towns; the scorpions no longer count at stone walls): walls-2 storms on arrival 0.38 -> 0.25, sieges'
  assaults 0.19 -> 0.31 a campaign; walls 1 unchanged in kind (8.67 -> 7.79 attacks, captured 83 -> 92 %); battles
  43.4 -> 43.2, eliminations 127 -> 130, first capital median turn 11 -> 11. **What it does:** the AI no longer walks
  into a fort it cannot take; it sits down for a ram or brings guns and takes the same towns a turn or two later. The
  walls still fall about as often: the teeth (garrison by walls, the walls-1 gate) are the next step.
- **The sim** (`tests/town_balance.gd --kit= --att-x=`, 2 : 1, 3 towns x 8 seeds): the natives' poles on arrival
  now reach the battle; see siege_and_towns.md "A storm on arrival meets the walls (as built, 2026-11-14)" for the
  cells; formula and sim agree in direction in each (the fort holds without poles, falls with them).
- **Pins.** Every seed of every `campaign_sim` pin row moved (formats 6, 8, 10, both packs: format 6 and 8 states
  storm on arrival by the same code) and `pack_test`'s `ROME_20` (and its format 7 / 8 hashes); the AI goldens (format
  7, `old_walls`), the "pack" hash and the determinism goldens are unmoved; the rules hash moves.
- **Tests.** campaign_test `_arrival_storm` (the pending battle with no kind shows the preview's block; the formula
  on arrival keeps the fort 100 of 100; no poles without a War lodge 2, two sets with one, no ladders on arrival; the
  stone ring on arrival 0 of 100; falconets and scorpions do not open a stone gate, culverins, heavy guns, mortars,
  grenadiers and torch raiders do; `wall_gun`).
- **Known.** About 0.2 storms on arrival a campaign (West) still meet a fort block: the AI plans against the armies it
  sees, and defenders that arrive or regrow before the battle can lift the fort's edge out of reach; such a battle is
  won with the fort holding (the siege goes on). In a siege, the AI reads the fort rule only for the kit built so far;
  its "siege first" estimate counts the full kit without the fort rule. Easy (`ASSAULT_ALWAYS`) still makes its
  bad-odds mistake. The palisade and Rome's walls 1 are unchanged: bare foot at 2 : 1 take them (C5 of the options).

### Walls with teeth (as built, 2026-11-15)

The owner: "They shouldn't just be a minor inconvenience". His answers (on the main session's recommendation): no
storm of stone walls without kit, the palisade stormable at a cost; bigger garrisons, no extra upkeep; the
besieger's camp loses men each turn; the pace may slow to a first capital about turn 15-20 in Rome. Built in a
worktree, measured in three passes, accepted by the owner as it stands (Rome's first capital about turn 25 accepted;
Rome's own faction stalling is an AI pass to follow) and landed 2026-11-15.
Options C3-C7 of `~/.cache/sc_walls/options.md`; tables in `~/.cache/sc_walls2/` (`camp_table4.md`, `cells_table.md`,
the second pass's `v2camp/`, `v2cells/`).

Five switches in `CData` (static vars; 1 = the rule, 0 = the rules before it exactly; `campaign_sim --teeth=GKSAF`,
`--starve-turn=N`). With all five at 0 every campaign pin of main matches (formats 6, 8 and 10, both packs; measured
on the second pass's code).

- **G, garrison by walls** (`TEETH_GAR`, `CRules.garrison`): a walled town's garrison has `WALL_GARRISON_UNITS`
  [0, 2, 3, 4] units for walls 0-3 (was one a level), those at full size (the others stay at `GARRISON_SIZE_PCT`
  60 %). Rows as before: the owner's roster in the order spear, missile, melee (`_garrison_type`). A Rome town at
  walls 1: 216 -> 316 men (level 1), 252 -> 376 (level 2); a walls-3 city 372 -> 576; an English walls-1 town 228 ->
  488. A West palisade (`CRules.palisade`: walls 1, a native founder's town) gets one walls unit at full size
  (`PALISADE_GAR` 1; the table's two left Europeans no way in at all). No upkeep. Measured only: `TEETH_GAR` 2 (one
  unit a level at full size), 3 (one at walls 1, the table above); `PALISADE_GAR` 0 (two) and 2 (one at 60 %).
- **K, no storm without kit from walls 1** (`TEETH_KIT`, `CBattle.shut_from`): `walls_shut` from walls 1 (Rome's
  walls 1, a West stone ring), the palisade excepted. In the sim a walls-1 gate is hacked at 3 % a swing
  (`BattleSim.GATE_HACK_BY_WALLS` [25, 3, 1, 1]), under `gate_hackable`'s 5, so foot never hack it; a West palisade
  (`BattleSim.city_timber`: a West town at walls 1 that is not of the European plan) has its own
  `GATE_HACK_PALISADE` 5, so it is stormable bare. A fort town is left to the fort rule.
- **S, starving costs the besiegers** (`TEETH_STARVE`): the stores last `SIEGE_SUPPLY` + the walls level
  (`CState.siege_supply`), and while they last the besiegers' camp loses `SIEGE_CAMP_PCT` 2 % of each unit a turn
  (`CRules._camp_loss`; then `SIEGE_BESIEGER_PCT` 5 % as before; land besiegers only). No state key; `CRules.siege_info`
  gives the panel {stores, camp_pct, camp_men, starve_turns, held}. No VERSION bump: a siege in progress keeps the
  stores it started with.
- **A, the AI starves when it is cheaper** (`TEETH_AI`; docs/AI.md 88): a starving town with no army inside is held
  to the end; a storm is put off when starving costs fewer men (`CAI._starve_cheaper`, `STARVE_TURN_PCT` 5 % a turn
  for the time).
- **F, the formula refit** (`TEETH_FIT`, C3; `CBattle.garrison_kit_pct`): a garrison alone behind stone (walls 2+,
  not a fort town) against a siege's kit counts `GARRISON_KIT_PCT` 65 % (Rome) / 85 % (West). Reference rows
  `tests/campaign_battles.gd` `FIT_WALLS` (the town's own garrison fought through `CBattle.build`, `--only=walls`):
  11 of 13 within 10 points; out: the fort town at walls 1 with no kit (the battle 72 % fought, 40 % formula; the
  fort holds either way) and at walls 2 with the kit (11 % against 37 %). The equal-army rows are unchanged and pass.
  A bare storm of a palisade by attackers who are not natives counts the defenders `PALISADE_BARE_PCT` 135 %
  (`palisade_bare_pct`; kit 0): fought 6 / 100 % at 1 : 1 / 2 : 1, formula 7 / 92 %; the Itza fought 100 %, formula
  99 %. Out (third pass): the palisade with ladders and a ram at 1 : 1, fought 78 %, formula 38 %.

**Measured** (72 seeds x 60 turns, format 10; before = all switches 0 = main; the package with `STARVE_TURN_PCT` 5):

| | Rome before -> package | West before -> package |
|---|---|---|
| walled attacks a campaign (stormed on arrival) | 8.35 (7.25) -> 6.19 (2.32) | 13.93 (7.24) -> 10.78 (5.71) |
| taken per walled attack | 92 -> 90 % | 86 -> 89 % |
| attackers' men lost per walled attack | 29 -> 28 % | 32 -> 34 % |
| sieges at walls a campaign (mean length) | 1.14 (2.4 turns) -> 4.88 (3.5) | 6.86 (2.7) -> 6.00 (3.0) |
| walled towns starved out | 0 -> 12 % | 0 -> 7 % |
| battles a campaign | 43.2 -> 41.7 | 45.2 -> 45.5 |
| eliminations (72 campaigns) | 130 -> 128 | 26 -> 36 |
| first capital taken (median turn) | 11 -> 25 | 48 -> 41 |
| Rome's own faction taking no town in 60 turns | 4 -> 18 campaigns | |

The starve price: at 6 % a turn starving falls to 3 % (Rome) and 4 % (West), under the 5-15 % band; at 5, 12 and 5
%; at 3 (the first pass, the palisade shut), 16 and 24 %. Each switch apart (first capital turn, Rome / West, first
pass): G 20 / 47, K 24 / 48, S 11 / 46, A 11 / 48. Rome's pace, measured on the second pass: the ram (and full ladders)
after one siege turn at walls 1 changes nothing in AI play (the formula's walls-1 kit columns are equal: 25, the same
campaigns); with the lighter walls-1 garrison too 24 (Rome's faction taking no town in 15 campaigns); no cheap path in
`cai.gd` to bring kit with the first arrival (a lone blocked army already sits down and storms with the ladders a turn
later).

**The battles a player fights** (the town's own garrison, `--only=walls`, 18 battles a cell, taken %, today ->
package): Rome walls 1 with no kit 0 / 94 % at 1 : 1 / 2 : 1 -> 0 / 0 %, with the full kit 44 / 100 -> 56 / 100 %;
the palisade (its own garrison: one walls unit at full size) with no kit, Europeans 11 / 100 -> 6 / 100 % (their
losses 41 / 45 %), the Itza at 2 : 1 100 -> 100 %, with ladders and a ram 72 / 100 -> 78 / 100 %. (With the table's two
units Europeans took none at any gate value, 5-25 %: the garrison decided it; with one unit at 60 %, 0 / 94 %; at 2 : 1
every variant with one unit gave 94-100 %, the 40-60 % aimed at is not reached.) a West fort at walls 1 with no guns 0 / 0 -> 6 / 11 % (the battle won, the fort
holds), with a siege's kit and a culverin 11 / 78 -> 22 / 100 %; Rome walls 2 with the full kit 94 / 100 %. Ratios are
of the town's new garrison: 2 : 1 of today's walls-1 garrison is about 1.4 : 1 of the new one.

**Misses.** Rome's first capital at turn 25 (the bar 15-20: 5 turns over) and Rome's faction taking no town in 18 of
72 campaigns (the bar under 10). The palisade without kit, Europeans at 2 : 1: 100 % (the bar 40-60 %: 40 over; at
1 : 1 6 %, inside 0-15). The palisade with ladders and a ram at 1 : 1: the formula 38 % against the sim's 78 %.
Prepared at 2 : 1 still wins nearly always (waits for the melee work in battle_sim.gd). West's first capital at 41 (the
bar 45-50; 48 and 51 in the earlier runs of the package: seed noise of about 5 turns).

**Pins and goldens moved** (2026-11-15): every `campaign_sim` pin row, both packs, formats 6, 8 and 10 (STATUS,
`tools/balance/pins.json`; the old rows in docs/history/2026-11.md); `pack_test` `ROME_20` `e46e0192` (as format 7
`64889aa8`, 8 `2bee4e89`); the campaign_test AI goldens (`1a070bef`, rng 2843325009; Easy `5992a8b2`, rng
1206756149). The determinism goldens are unmoved; its walls-1 gate runs (reach, cit_ops) now play a West palisade
(siege_and_towns.md "The walls-1 gate").

### Amphibious armies (2026-10-23)

A per-type unit trait `amphib` (`sim/unit_types.gd` DEFAULTS, 0 / 1; no row has it yet, the Miskito canoe raiders of the
Caribbean roster batch 1 will be the first). `CRules.amphibious(st, a)`: every unit of army `a` has `amphib` 1 and the
pack has ships; an army with any other unit is not amphibious, and a general's row is left at 0 on purpose, so a general
in the army makes it land-bound. Pack-agnostic rules; in a pack without ships (Rome) nothing changes.

- **Movement.** An amphibious army may step onto the coastal sea (`CFleet.is_sea` cells with `CFleet.coast_dist` <= 1,
  the same water a coastal fleet keeps to; `CFleet.ensure` hands the mask to `CGrid.set_wet`) at foot pace: a water step
  costs `CGrid.WATER_STEP` (20 since 2026-10-27, was 10; x 14 / 10 on a diagonal; the ridge cost, so an army wades only where no land path of lower cost exists), a landing the land cell's own cost. The
  planner is the same: `CGrid.find_path` / `CGrid.reach` take `water` (the neighbour tables `_nbw` / `_nbcw`, built on
  first use, nothing stored in the state), `CRules.plan_path` / `reach6` / `_move_targets6` pass `amphibious`, the march
  preview and the stored `dest_x` / `dest_y` work unchanged. The water is not crossed wider than two cells of coast
  (cells within one cell of land only), so a strait is crossed where the coastal strips meet (Cumana to Port of Spain,
  Cartagena to Darien); the detour rule is not applied to a water march. No zone of control stops an army stepping onto
  water, and an army afloat has none.
- **Afloat.** An army may end its turn on a coastal sea cell; its cell is just a cell (`a["r"]` keeps the region it left).
  Afloat it cannot be attacked by a land army (contact and zones skip it) and cannot attack (a step onto water starts no
  contact; landing on a cell beside an enemy army is the normal contact). It keeps its stored march. Entering or ending
  next to a hostile settlement from the water follows the normal ring / siege / assault rules (a ring cell on the water
  counts as the ring).
- **Fleets.** An afloat army never fights a fleet. An enemy (at war) fleet whose voyage steps within `FLEET_ZONE` (2) of an
  afloat army not in a battle captures it at once: the army is destroyed, event `canoes_sunk` {f, by, army, men, x, y}
  (no sea battle, no RNG; `CFleet.sink_afloat`, called for every step of every voyage in fleet-id order, armies in index
  order). Its own side's fleets, and fleets at peace, do not. A fleet that stays put does not sink an army that paddles
  by (only voyage steps do).
- **AI.** The AI plans marches through the same planner, so an amphibious army ordered across water gets the wide
  passability. Since 2026-10-23 (docs/AI.md 34) its distance estimates for an amphibious army use the water too
  (`CGrid.field(src, sea, water)` and `CGrid.downhill(..., water)`, memoised apart from the land fields; `CAI._sf_of`),
  so it picks targets, raids and staging points the water reaches; its canoe raiders muster as their own band.
- **Auto-merge** (2026-10-23): the end-of-turn merge of idle armies on a settlement (`CRules._auto_merge6`) never
  merges an amphibious army with a land-bound one (the band would lose its trait); a player merges them by order.
- **View.** An afloat army's banner is drawn on its sea cell with a small canoe under it; the hint for a selected
  amphibious army says it may paddle along the coast; fog sees it as an army (by its cell).
- **Old saves / pins.** Nothing stored, no unit has the trait: no `CState.VERSION` bump, every pin unmoved. Tests:
  `tests/campaign_test.gd` `_amphibious`.

### Breached walls on the campaign (as built 2026-10-24, state format 9)

Design agreed by the main session (2026-10-24); the follow-up "repairs cost gold" of siege_and_towns.md
"Destruction: walls and buildings fall (plan)". Until now the walls stood whole again by the next turn.

- **The result.** `BattleSim.result()` carries `"breaches"`: the wall stretches down at the end of a battle on a town
  map (`breached_count()`, those it opened with included; absent when none). `CBattle.outcome_from_result` passes it
  on. The formula (auto-resolve without the sim) breaches nothing, so AI-only play never records one.
- **The state.** A fought settlement battle (an assault or a storm, not a sally, relief or field fight) at a town with
  walls sets the region's `"breach": n` to the result's count (version 9; a state of an older format records none and
  `CState.as_format(st, 8)` drops the key). Optional, absent = 0 (`CState.breach`); hashed as every key.
- **Mending.** At the end of each turn, after the money, each settlement with a breach (regions in index order) mends
  one stretch, its owner paying `CData.WALL_REPAIR` (150 a stretch in Rome, 120 in the West; `CData.wall_repair()`)
  when the treasury holds it, else it waits; an independent town mends one free; none while it is besieged or has a
  battle pending; walls gone (level 0) clear it; the key is erased at 0 (`CRules._mend_walls`).
- **The next battle.** While n > 0 the scenario of a battle at that town gets `"breaches": n` (`CBattle._build_settlement`),
  and `BattleSim._preset_breaches` opens the battle with the n stretches nearest the main gate (the first outer gate; a
  West fort's gate) already breached, as `_breach` leaves one (rubble ground, the breach's way through open), among the
  stretches the battering AI could pick (standing, not facing the sea, the outer wall's or the fort's, with a way
  through), nearest the gate's face first; at setup before any unit, so no man is lost, no RNG is drawn, no stat or
  event; a wall unit the scenario puts on such a stretch stands on the ground. A scenario without the key is the
  battle it always was (the goldens and every pinned run are unmoved).
- **Auto-resolve.** `CBattle.walls_pct` counts the walls one level lower while a breach stands, never more than the
  whole walls' value (Rome's fitted walls 1 row, 87 %, is under its walls 0 row, 93 %: a breach there changes nothing).
  The AI's odds read the same formula, so it sees a breached town as weaker.
- **View.** The region panel's garrison heading adds "walls breached (n)" and a note (what it means, the cost a
  stretch); the realm panel's treasury line adds "wall repairs -N" (`CRules.wall_repairs`).
- **Tests.** campaign_test `_breached_walls` (the outcome and the record, none from the formula or a format 8 state,
  the next scenario's key, walls_pct, one stretch a turn paid, waiting when poor, none while besieged, the end of turn,
  JSON round trip); determinism_test `_check_preset_breach` (`--only=destr`, the full run). Server `StateVersion` 9.

### The tutorial (plan, 2026-10-29; agreed with the owner)

The owner, 2026-10-28: "Does the single player campaign have a tutorial ...
I would like to assume they had never played a Rome style game before." It
has not: the story's prologue teaches sailing, plunder and havens through
events, the hint line and the Keys page explain controls, the sandbox
explains nothing. Three parts, built in this order; the first is the one a
new player meets before anything else.

**1. The guided first campaign** ("Your first command"; a card on the
Campaign page beside the story, and offered once on the first launch).
A scripted Caribbean scenario: England at Port Royal, a fixed seed, the
other factions at peace with the player while the tutorial runs (a campaign
setting `tutorial` 1 the campaign AI reads: no war on the tutorial's faction
while it is set; a new settings key, no format change), the Spanish town of
Sevilla la Nueva as the target. Ten turns, one objective a turn, a pointer
on the map (the overlay's pulse on the thing to tap), a short card at the
top of the screen in the story cards' frame saying what and why, and a gate:
End turn is held until the objective is met, with a "Skip the lesson"
button that completes it and a "Leave the tutorial" that drops into the
free sandbox from the same state. The objectives are view-side checks on
the state (`game/campaign/tutorial.gd`, reading `CState`, never writing it);
the turn resolves as any turn.

| turn | lesson | objective (the gate) |
|---|---|---|
| 1 | The map: regions, your town, the panel, pan and zoom | open Port Royal's panel, then end the turn |
| 2 | Recruiting: the slots a turn, what the buildings unlock | raise two musketeer companies into the garrison |
| 3 | Building: the chains, levels, the slot, growth | start a Range 1 |
| 4 | Moving: the army, movement points, the path, the stop | march the army to the camp outside Sevilla la Nueva |
| 5 | The siege: declare, the siege panel, starve or storm, the odds | lay siege |
| 6 | The battle (the battle tutorial, below) | storm and win |
| 7 | After: occupation, income, upkeep, the Realm page | open Realm, end the turn |
| 8 | Diplomacy: trust, trade, the gift, the alliance | propose a trade agreement to the Dutch |
| 9 | The sea: the fleet, boarding at a lit beach, a sea lane | board the sloop and sail to the Tortuga coast |
| 10 | Goals: the win conditions, the chronicle; then free play | open Goals; the tutorial ends, the campaign continues |

**The battle tutorial** is turn 6's battle with a scripted deployment and
six steps, each a card and a pointer, each gating the next: place the line
(drag the group into the zone), move it forward (tap the ground), fire at
will (the Fire chip, the first chip explained with its long-press
explanation opened for the player once), charge with the horse (tap an
enemy), hold a unit (Halt), and withdraw a broken one (Withdraw, the
confirmation). The AI defender plays Easy with the garrison scripted to
stand; the player's army is given the win by its make-up, not by a rule.

**2. First-time tips** in every mode (the sandbox, the story, online): a
short toast with a "Got it" the first time the player selects an army,
opens a town panel, lays a siege, enters a deployment, meets a chip, boards
a fleet, gets a diplomatic proposal; one sentence each, the same words the
tutorial's cards use; remembered per device (`user://tips.cfg`), reset from
Options ("Show the tips again"). No gate, no pointer.

**3. A "How to play" page** in the main menu and the in-game menu: eight
short sections (the map and the turn, towns and buildings, armies and
recruiting, movement and supply, sieges, battles and the chips, the sea,
diplomacy and goals), the same text the tutorial's cards and the tips draw
from, kept in one place (`game/campaign/howto.gd`) so the three never
disagree.

**Measured** by a playtest with someone who has not played the game, and by
`tests/tutorial_test.gd` driving the ten turns headless (each gate met by
the scripted order, the skip and the leave paths, the tips file written).

### The tutorial (as built, 2026-10-29)

All three parts of the plan are built; every one is view only except the one rules line (the campaign AI's shield).
No `CState.VERSION` bump, no pin moved (`== sim:` / `== simw:` equal `tools/balance/pins.json`: the setting is absent in the
campaign sims).

**One text source (`game/campaign/howto.gd`).** A static table `T` (key to text) with the eight How to play sections
(`SECTIONS`: id, title, three line keys each), the ten lessons (`lesson_<n>_title`, `lesson_<n>`, `lesson_<n>_obj`), the battle
tutorial (`step_1` .. `step_6`, `step_1b`, `step_win`) and the eight tips (`tip_<key>`), plus the cards' button words (`ui_*`).
Every other file reads from it (`tests/tutorial_test.gd` checks they all exist, and that a tip is one sentence).

**The How to play page.** `howto_page.gd` fills any VBox with the eight sections (heading, three lines, a rule). Three homes: the
title menu's page `howto` (entry `home_howto`, between Battles and Options; heading and the kit's trim panel, scrolling like the
Options page; `menu_test` checks it at 886x409, 844x390 and 1280x720), and the in-game Menu of the campaign and of the battle
(entry `menu_howto`, page `howto` in the column, Back returns to the entries).

**First-time tips (`tips.gd`).** `Tips.show(key)` shows the sentence in a toast with a "Got it" the first time a key fires and
remembers it in `user://tips.cfg` (`[seen]`, one key each); keys `army_selected`, `town_opened`, `siege_laid`, `deployment`,
`first_chip`, `fleet_boarded`, `proposal_received`, `battle_won`. A screen registers a presenter (`Tips.presenter`: the campaign
screen's toast, the battle's card at the top left); with none, nothing is shown and nothing is used up. Wired in
`campaign_screen.gd` (`select_army`, `select_region`, `tip_scan()` from `_refresh`: a siege of ours, a fleet carrying an army, a
proposal made to us; the win in `_apply_battle`), `online_ui.gd` (`tip_scan()` after `step()`, so a proposal reaches an online
seat) and `battle.gd` (`_refresh_deploy`: the deployment, `_refresh_actions`: the first selection in the battle, campaign
battles only). Options: "Show the tips again" (`<prefix>_tips_reset`, in the Help row of the title's Options and a Tips row of
the in-game ones) deletes the file. Test mode: a scripted run (Saves' test-run rule) keeps its file in the tests folder
(`user://campaigns/<test folder>/tips.cfg`) and shows no tips unless `Tips.in_tests` is set (`tutorial_test` sets it), so a
tip toast never covers a toast another test waits for. While the tutorial runs `Tips.suppress` is on (its cards say the same).

**The guided first campaign.**
- *Entry.* The Campaign page's first card `card_tutorial` ("Your first command"); `NewCampaign.tutorial_only` (with
  `story_only`) is a setup with a Name row and one Difficulty row (the campaign AI's skill, default Easy; the seed row is hidden,
  the seed is `Tutorial.SEED` 1670); Start makes the state with `Tutorial.make_state` and saves it under a new slot (a second run
  keeps the first save). The first-launch offer is built (follow-ups below).
- *The state* (`Tutorial.make_state`, made once, before the campaign exists): `new_campaign` for England on the West with
  `settings` `tutorial` 1, `tutorial_turns` 10, `ai_battle_skill` 0 (Easy: the tutorial battle is always easy), the chosen
  `ai_campaign_skill`, `deploy_time` -1 (deployment waits for the player). The West start has Sevilla la Nueva (the region
  `sevilla_jamaica`, Santiago de la Vega) English, so the tutorial hands it to New Spain (with Belize: a far English region that
  a Spanish raid would turn into a battle in turn 2), removes England's second army and shapes the one at Port Royal to a pike,
  two musketeers, a horse and the general (the lesson 2 recruits make the four musketeer companies); England starts with 3000
  gold. England and Spain are at war from the West start, and Port Royal's army stands on the ring of Sevilla (two cells away).
- *The rules line.* `cai.gd` `tutorial_shield(st, g)`: `settings.tutorial` is set, `g` is human and `turn < tutorial_turns`.
  The three places the campaign AI declares a war on its own (the opportunistic war, the pirates', the "unwise war" mistake) skip
  such a `g`. The trespass war and the call to arms are shielded too (follow-ups below), and since 2026-10-30 so are the
  attacks under the war that already exists ("The shield covers attacks" below). A 9-turn passive run of the tutorial state gives England no new war and no battle (the test runs it).
- *The lessons* (`game/campaign/tutorial.gd`, a view object of the campaign screen; the card is `tutor_card.gd`, the pointer
  `tutor_pointer.gd`). Where the player is lives in the save's session, key `tutorial` (`n` the lesson 1..10, 11 the closing card,
  `turn` the turn it was last looked at, `done` its objective held when the turn was sent, `region`, `realm`, `goals` the pages
  opened, `left`, `off`); `CState` is never written. Each turn the lesson of `n` is a card at the top left (title "Lesson n of 10:
  ...", the words, the objective, Skip the lesson, Leave the tutorial; a dialog or a battle hides it), a pointer, and a gate:
  `holds_end()` disables the End turn button (tip "Finish the lesson first" with the objective; `end_turn()` also refuses with a
  toast). The lesson advances on the next turn when `done` was set at End turn; lesson 6 advances when Sevilla is English.

| n | lesson | the gate (the objective's check on the plan being made) | the pointer |
|---|---|---|---|
| 1 | The map | Port Royal's panel was opened (`select_region`) | Port Royal |
| 2 | Recruiting | two `recruit` orders for `musketeers*` at Port Royal | the army, then Recruit, then the + button |
| 3 | Building | a `build` order for the Range chain at Port Royal (the town has Range 1: the order is the upgrade to 2) | Port Royal, then Build |
| 4 | Moving | a `move` order ending at `CGrid.camp(sevilla)` | the army, then the camp cell |
| 5 | The siege | a siege laid or a `siege` order, or a `move` to Sevilla's own cell (laying siege on arrival) | the army, then the town |
| 6 | The battle | an `assault` order on Sevilla (or Sevilla already English); the battle tutorial runs in the battle | Assault |
| 7 | After | the Realm page was opened (`show_faction`) | the Realm button |
| 8 | Diplomacy | a `propose` `trade` order to the Dutch | the Diplomacy button |
| 9 | The sea | the army boarded the fleet (a `move` with `fleet`, an `embark` order, or already aboard) and an `fmove` of that fleet ending within 6 cells of Port de Paix's harbour | the army, the fleet, then the sea off Tortuga |
| 10 | Landing | an `fmove` (or `land`) of the fleet to a land cell of the profile's `raid` region (Oriente, Santiago de Cuba), or the army already ashore there | the fleet, then the lit beach nearest Santiago de Cuba's town |
| 11 | Raiding at sea | an `fraid` order of the fleet (a fleet that lies on an enemy lane already raids it, so only the order counts) | the fleet, then its Raid action (`act_raid`) |
| 12 | Raiding on land | a `stance` order to 4 (Raid) for the army, or the army already on a raid | the region's town, then Raid (`act_raid`) |
| 13 | Goals | the Goals page was opened (`show_objectives`) | the Goals button |

  Once the objective holds the pointer goes to End turn. After lesson 13 the card says the lessons are over; "Got it" ends it
  and the campaign is the free sandbox. "Skip the lesson" does the lesson's order for the player (`add_order`, `set_move6`,
  `set_board` + `set_fmove`; for the page lessons it sets the flag), which opens the gate; the player still presses End turn
  (it does not end the turn itself). "Leave the tutorial" sets `left` and the cards stop: the rules have no settings order, so
  `tutorial` stays in the state and the AI's peace runs out by itself at turn 10.
- *The battle tutorial* (`tutorial_battle.gd`, handed to `battle.gd` as `battle.tutorial` by `fight()` when lesson 6 is current
  and the battle is Sevilla's; `battle.gd` calls `tutorial.seen(order)` for every order it queues and `tutorial.update()` with its
  card timer). Six steps, each a card at the top left (Skip, Leave the tutorial) and a pointer on the HUD control or the map spot,
  each gating the next: 1 place the line (a place order in the deployment; then a second card for Start battle), 2 move
  forward (a move order in the battle), 3 fire at will, 4 charge with the horse (an attack order by the cavalry unit that is not
  the general's guard), 5 hold (Halt), 6 withdraw a unit (Withdraw, its confirmation), then a closing card. Step 3: the Fire chip is
  a multi-state chip (a press opens At will / Hold) and the musketeers start at will, so the tutorial selects the musketeers, queues
  a hold-fire order for them (its own order, not counted) and opens the chip's long-press explanation once for the player; the
  step ends when the player's own order has put them back at will. The defender is the village garrison at Easy (the siege AI has
  no `hold` flag for scripted defenders, so Easy alone); the player's four musketeer companies, pike and horse win it in the
  test with every unit attacking.

**What differs from the plan, and why.** The pointer is a control drawn over the interface (`tutor_pointer.gd`, a ring that follows
a Callable answering a screen point: a map cell through `overlay.to_screen`, a button's rectangle), not a `MapOverlay.pulse_at`:
one class serves the map, the interface and the battle HUD, and the overlay is redrawn in parts. The plan's "start a Range 1" is the
upgrade to Range 2 (Port Royal starts with Range 1 and no free slot). Sevilla la Nueva is English in the West data and made Spanish
by the tutorial state, not by a seed (a seed does not change ownership); the camp outside it is three cells from the town, so
lesson 5 lays siege by tapping the town, which the move to the town's cell does. Lesson 9 says "fleet" (the English fleet is two
frigates and two sloops; only the whole fleet carries the army's seven units). "Leave the tutorial" cannot clear the setting (no
rules order for it). Tips also wait during the test runs (above).

**Open.** A playtest with someone who has never played such a game (the measure the plan names); the
battle tutorial's pointer on the long-press explanation of the other chips; the AI's peace after turn 10 (a Spanish attack under the existing war is possible earlier, with Easy the odds are low).

**Follow-ups (as built, 2026-10-29): the first-launch offer, hot seat, online, the whole shield.** View and menu only, apart from
two guards in `cdip.gd`; no `CState.VERSION` bump, no pin moved.
- *The first-launch offer.* `Tips.first_launch_due()`: no `user://first_launch_done` marker, no `user://tips.cfg`, no saved
  campaign. `main.gd` `_first_launch_offer()` (deferred from `_ready`) then shows a card in the lesson cards' frame over the home
  page, "New here? Your first command walks you through a campaign in ten turns." with "Start the tutorial" (opens the tutorial's
  setup, as the Campaign page's card does) and "Not now"; either sets the marker (`Tips.first_launch_done()`). "Show the tips
  again" only forgets the tips, the marker stays. Never in a scripted run (any command-line argument, the tests folder).
  The Campaign page's card is unchanged.
- *Hot seat.* The tutorial setup has a Players row (One / Two on this device). Two humans are England (Port Royal against Sevilla
  la Nueva) and France (Leogane, the region Saint-Domingue, against Cibao, `santiago_caballeros`, which the state hands to Spain at
  war with France, with New Orleans ceded as Belize is). `Tutorial.PROFILES` holds a seat's home, target, trade partner, sail
  town and the words replaced in the lesson text; the lessons, objectives, pointer and skip all read the seat whose turn it is
  (`seat()`), and each human has its own lesson state in the session (`tutorial` for the first, `tutorial<seat>` for the other).
  The battle script goes to whichever human of the battle is on lesson 6 at its own target. A nine-turn passive run gives
  neither human a war or a battle (tested).
- *Online.* The Host screen has a Tutorial toggle (one human picked, West): the state is `Tutorial.make_state` (England, the
  fixed seed, the Host screen's turn timeout), `settings.tutorial` 1. The cards and the End turn gate run on the host's client;
  the lesson state is kept in the online seat's session blob (`online.session["tutorial"]`, sent with the plan). The tutorial runs
  only while the campaign has exactly one human: a second human ends the cards for both (the setting stays, as with Leave).
- *The shield, whole.* `CAI.tutorial_shield(st, g)` is also read by `CDip.end_turn` (the trespass war is not declared on a
  shielded human; the regard still pays for the trespass) and by `CDip._call_allies` / `_answered` (no ally is called to, or joins,
  a war on a shielded human). Tested in `campaign_test` (`_dip_shield`).
- *Open still.* A playtest; the two-player lessons share the tutorial battle but France's board has not been played through by a
  person; a second human cannot join a one-human online campaign today, so that ending is a guard, not a flow.


**(2026-10-30) The shield covers attacks.** The owner's tutorial run had Spain attack the emptied Sevilla la Nueva at the
end of lesson 11's turn (England's only army had sailed to Cuba for the landing and raiding lessons): the pending battle hid
the lesson card and a newcomer would lose the town they had just taken. Now, while `CAI.tutorial_shield(st, g)` holds for a
human `g`, an AI faction at war with `g` plans no move against it: no siege, assault or attack on its settlements, no hunt of
its armies, no landing, no blockade, no raid on its regions, no attack or sortie on its fleets, no raid on a lane that ends
at its port. The AI still garrisons, recruits, fights everyone else, and fights a battle the player brings to it. Where it
is checked: `cai.gd` `_shield(st, f, r)` (the region filter the story havens already used) is also true for a region of a
shielded human, so the attack targets of `_move_grid` (and the idle armies' fair chance, which reads the same list),
`_hunt` (also by the army's owner), `_raid6` (the free army's raid, the amphibious bands' raids, raiders staying on),
`_sieges_grid` (an own siege of a shielded region neither storms nor takes joiners), the older formats' `_move`,
`_move_sieges`, `_move_free` and `_raid`, and in `cai_fleet.gd` `_landing`, `_blockade` and `_stranded` (an army whose
only enemy regions on its land are shielded counts as having nothing to do there) skip it; `cai_fleet.gd` `_prey` and
`_sorties` skip a shielded human's fleets; `_raid` skips a lane `CLanes._tutorial_spared` names. Two rules lines catch what
an AI fleet does by passing: `CSea.update_blockades` sets no blockade by an AI faction on a shielded human's port
(`CSea._tutorial_spared`) and `CLanes.raiders` counts no AI fleet as raiding a lane that ends at one. Every check is
false at once without `settings.tutorial`, so other campaigns play as before (the four pin sets are unchanged); no new
state, no `CState.VERSION` bump; the rules hash moves (online players reload between turns). The Belize / New Orleans
cession of `make_state` stays (saved tutorials keep their state). Tested: `campaign_test` `_dip_shield_attacks` (the
tutorial state with Sevilla English, England's army and ships gone and a strong Spanish army in Sevilla's field: twelve AI
turns at Easy and Skilled bring no battle, siege, raid, blockade or lane raid against England; without the setting Spain
attacks), `tutorial_test` (the lesson-12 settle of a Spanish battle at Sevilla no longer happens). (2026-10-31) Sea contact too: a fleet's
voyage still met any fleet at war within `FLEET_ZONE` of a step, so an AI fleet passing a shielded human's (or lesson 9's
sail, lesson 11's lane station passing an AI fleet) made a sea battle nobody planned. `CFleet.spared(st, a, b)` (the
shield holds and exactly one of the two is human) now keeps such a pair apart: neither fleet's zone blocks the other's
path or turns a voyage ending in it into an attack (`block_mask`, `zone_owner`), a step into it or lying in it at the
turn's end is no sea battle (`execute_moves`' foes, `sea_battle`'s defenders, `end_of_turn`'s pass), and no afloat army
of the other is sunk (`sink_afloat`); a human's own attack order on an AI fleet (the voyage's target) still fights. Off
without the setting and from `tutorial_turns` (the pins unchanged); no state, no VERSION bump, the rules hash moves.
Tested: `campaign_test` `_shield_sea`.

**Lessons inside a popup (2026-10-30, view only).** The owner: recruiting should highlight the unit and then say to end the turn.
Lessons 2 (the army's Recruit list), 3 (the Build list) and 8 (Diplomacy) are done inside a dialog, and the card and ring used to
vanish while it was open. Now `Tutorial.popup_lesson()` keeps them: the card becomes a compact **strip** (`TutorCard.set_strip`:
title and objective line only, no body or buttons, above the dialog's dim) under the top bar, and `show_dialog` / `_fit_dialog`
leave its height free (`Tutorial.reserve_top()`: the room shrinks by it and the dialog is centred below it; no overlap at 1280 x 720
and 844 x 390). `show_dialog` and `close_dialog` call `tutorial.refresh()` so the strip follows the dialog. The ring: lesson 2 on
the + of Musketeers (`recruit_musketeers`), lesson 3 on the Range row (`build_range`), lesson 8 on the partner's header
(`dip_press_<key>`, the key from the seat's profile) and, once it is open, on its Offer trade button (`dip_trade_<key>`); a target
below the fold is scrolled into view (`_dialog_button`, a few tries) and no ring shows while it is clipped. Once the objective holds
the ring moves to the dialog's Close button (`dlg_Close`) and the strip reads "Done: ... Close the list, then press End turn"
(howto `lesson_N_open`); after the dialog closes the card is whole again and the ring is on End turn. **The battle choice:** with the
lesson-6 battle pending (`is_lesson_battle`) the Pending battles dialog keeps the strip ("Press Fight. We walk through the battle
step by step."), the ring is on `fight_<id>`, Auto-resolve is disabled with a tip, and the setting "always auto-resolve" does not
skip the dialog for that battle (`_next_step`). Lesson 9's words say the army boards at the end of the turn and the fleet waits for
it (the rule is another change) and its met line reads "The army boards when the turn ends, then the fleet sails." Tests:
`tests/tutorial_test.gd` plays lessons 2, 3 and 8 and the battle choice through the real buttons; `tests/tutorial_shots.gd` takes
the pictures.
### The native way (as built, 2026-10-31)

The owner, 2026-10-31: "A tutorial on the canoe raiders and poison arrows may be good. Using fire arrows to bring down a gate
or tower also." A second guided battle, standalone (no campaign), view and scenario data only: no sim rule, no state, no battle hash (the rules hash moves: `sim/scenarios.gd` is in it).

- *The scenario* `tutorial_native` (`sim/scenarios.gd` `native_lesson`, title "The native way"): the player (side 0) storms a
  Spanish palisade village, the ring plan at level 0 with walls 1 (city seed 1671, flat green ground): a timber palisade with
  two wooden gates, which fire arrows burn down (`GATE_FIRE_CHIP` walls 1). The West's own walls-1 town is an open town beside
  a harbour fort whose gate is the sim's walls 2 and need not be taken, so it cannot teach the gate. The war party: two native
  bowmen companies of 80 with poisoned arrows, one of 80 with fire arrows (the special kind is the scenario unit's `"ak"`, an
  `UnitTypes.AMMO` row riding on the bow's arrows; any bowmen row can carry either: in the campaign `AMMO_AVAIL` gives poison
  to the Miskito and fire to the Itza at Range 2, so the lesson's party is a Miskito one with an Itza fire company and Holcan),
  two canoe raiders of 60, two warriors of 100 and the Holcan 60 (620 men). The garrison: musketeers 80, colonial militia 80,
  pikemen 60, no guns; the battle AI on Easy (`ai_skill` [0, 0], side 1 only); deployment waits for the player
  (`deploy_time` -1). Measured with the battle AI playing the war party (`tests/native_lesson_probe.gd`, seeds 7000-7007):
  Average 7 of 8 won (the loss at 629 s), Easy 8 of 8; battles of 5 to 7 minutes.
- *The script* `game/campaign/tutorial_native.gd` extends the battle tutorial (`tutorial_battle.gd`, unchanged) and keeps its
  card, pointer, attach and helpers; six steps, words `nstep_1` .. `nstep_6`, `nstep_1b`, `nstep_win`, title
  `nstep_title` "Native lesson %d of 6" (`Howto.nstep(n)`, `Howto.NSTEPS`): 1 place the war party, then Start battle; 2 poisoned
  arrows (the Ammo order to the special kind for a poison company, then a shot: a poison company's arrows spent or a Spaniard
  poisoned, `u_poisoned`); 3 fire arrows on the gate (done when a gate burns or is broken, `g_burn` / `GATE_BROKEN`; the bow
  shoots a gate only from within range, so the pointer marks a spot at 60 % of the fire kind's range before the gate until the
  company is in range or walking there, then the gate); 4 canoe raiders (a run order and a move or attack by a raiders unit);
  5 the storm (attacks by a warriors company and by the Holcan); 6 beat the garrison (no Skip), and on the win the closing card
  with "Back to the menu" (`ui_menu`, which leaves the battle), placed under the Victory banner. Skip and Leave the tutorial as in the first. Pointers: the
  company's card, the Ammo chip and its special row, the Run chip, the gate (the outer gate nearest the war party), the garrison.
- *Entry points.* The Story Campaign page's second card `card_native` "The native way" ("One battle as the Miskito: poisoned
  arrows, fire on the gate, the raiders and the storm."), which starts the scenario through `main.gd` `_start`, and
  `--scenario=tutorial_native` / `?scenario=tutorial_native` the same way; `_start_with` attaches the script, fixes the seed at
  1671 unless `--seed=`, keeps the scenario's map and skill, switches to the West's pack for the names (the Miskito against New
  Spain, put back at the end) and sets `Tips.suppress` until the battle ends. How to play's "Three ways to play" `ways_3` ends
  "The native way, on the Campaign page, is one battle that shows them." Not in the sandbox's test list (`Scenarios.IDS`).
- *Test* `tests/tutorial_native_test.gd`: the words, the scenario's army and kinds, each step driven by the player's orders
  through the HUD calls (the Ammo chip's options, the gate tap, Run), each card's words and pointer, the battle fought out to
  the win and the closing card, Back to the menu, and a second battle for Skip and Leave; `--shots=DIR` in a window saves each
  card. `menu_test` expects three Campaign cards. A card set before its label had wrapped stood screen-tall (both battle
  scripts' step 1): `tutor_card.gd` `setup` now resizes once more after the layout.

**The native lesson's village (as built, 2026-11-01).** The owner: "take a shot at the native lesson's village look". The
village was the antiquity ring with Roman-era houses on a block grid, a cobbled plaza and orchards, and the soldiers wore
the fallback side colours. Now the scenario's city has `"wring": 1`: `MapGen._city_ring` keeps its palisade, two wooden
gates (step 3's fire arrows still burn one), ring road, streets and plaza, and its random draws, so the gates, the fields
and the deployment are where they were; `_wr_fill` fills the inside with the West's building records: a chapel (the
shrine slot), the alcalde's house, a tavern and a store facing the plaza, a guardhouse inside the main gate, houses and a
shop along the two streets, then houses and shacks in the back lots facing the plaza, thinning and poorer toward the
palisade, with wings, lean-tos, yard walls, barrels, crates and carts; the plaza is packed earth, the fields outside garden
plots, the trees palms (seed 1671: 21 buildings, 7 props, 3 yard walls). The view draws them with the West's kit in the
Spanish manner (flat roofs and hips). The sim keeps the ring's rules (no "west": no cover by material, no street give-up,
no house garrisons); the houses are obstacles and the props and yard walls low cover, so the fight inside changes a
little. Measured with the battle AI playing the war party (`tests/native_lesson_probe.gd`, seeds 7000-7007): before,
Average 7 of 8 (the loss at 629 s), Easy 8 of 8; after, Average 7 of 8 (the same seed lost, at 549 s), Easy 8 of 8;
battles of 4.6 to 8.5 minutes; the fire company now sets some houses alight. The soldiers wear their factions' colours:
`Scenarios.west_factions` adds `"unit_faction"` (the campaign faction index per sim unit, `WEST_SIDES`: the Miskito and
New Spain here, also for `west_harbour_assault` and Tayasal's New Spain and Itza) when the West pack is active;
`main.gd` switches to the West pack for those three ids and `battle.gd` copies the key into `Battle.unit_faction`
(view only: the sim never reads it). The mechanism: siege_and_towns.md "The native lesson's village (as built,
2026-11-01)".

### Native siege, and the natives' buildings (plan, 2026-10-29; agreed with the owner 2026-10-28)

The owner: "It's crazy hard to assault cities as the miskito. They have no
siege and no fire units." and "Why can the miskito make stables?" and the
Workshop's cannon icon on a faction with no cannon. The two natives are
different armies (the Itza the jungle kingdom: Holcan, atlatl, fire arrows,
a lake capital; the Miskito the coastal raiders: canoe raiders, maroons,
English muskets, poison arrows, the English alliance) and the walls flatten
them into one problem; the fix splits along their identities. Campaign
rules, sim rows and AI: the West pins move; no state format change.

**Buildings a faction can use (first).** A chain level is offered to a
faction only when a roster row of that faction needs it (`CRules.needs`,
`UNIT_NEEDS`, `AMMO_AVAIL`) or the level is marked for everyone (`FARM`,
`MARKET`, `WALLS`, the port, the `SHIPYARD` at a port, and every chain's
level 1 where a row needs a higher level of it). The list is derived once
at data load per faction (`CData.chain_levels(f)`); `build_info` refuses a
level not in it ("nothing of yours needs it"), the build panel lists only
the levels in it and says what the next level unlocks for this faction, the
campaign AI's build order reads the same list. Natives therefore see no
Stables and no Range 3; the Workshop stays for the wagon and the poles.

**Names and icons per culture.** As the units have per-faction names
(`UNIT_NAMES`), the chains get per-culture names and icons in `west.gd`
(`CHAIN_NAMES` by culture; the default the chain's own): natives: Barracks
"War lodge", Range "Hunting ground", Workshop "Canoe yard", Market "Trading
post", Walls "Palisade" (the walls' kit pieces are already palisade at
level 1), Farm "Milpa" (Itza) / "Gardens" (Miskito). The build panel, the
town plan's kit pieces (`build.py` pieces already pick by culture), the
build icons (`ui_icons.gd`: a lodge, a bow, a canoe, a post) and the unit
book's "needs" texts read the culture's names; Rome and the Europeans
unchanged.

**The Itza: escalade and fire.** *Scaling poles*: a siege equipment row
(the ladders' rules: `Scenarios` equipment, the escalade `_escalade`,
`ST_LADDER`) made at the War lodge 2 rather than a Workshop, carried by any
foot unit of the natives, two per party, climbing at 70 % of a ladder
party's rate and planted in half the time; cost 60 % of ladders. The Holcan
(tier 2 heavy) are the AI's storming party by `_solidity`. Fire arrows stay
at Range 2 (Hunting ground 2).

**The Miskito: the back door.** *Torch raiders*: a new West row in the
`siege` line in place of the wagon (the Miskito keep no wagon: they forage;
`"siege": ["torch_raiders", "", ""]`), tier 1, War lodge 2: 60 light shock
foot with axes and torches, speed as warriors, poor in the open (melee
below warriors, no armour); abilities: *batter* on a gate or a palisade
stretch (the siege guns' batter order, `AB_BATTER`, given a melee form: the
unit at the gate strikes it for `m_obj` 120 a round, a palisade stretch
`m_obj` 80, stone walls nothing), and *fire pots* (`AB_GRENADE`'s path with
the fire kind: thrown at a held house or a shut gate within 20 m, lighting
it at once under the burning-buildings rule; 2 pots a man). The AI's storm
reads torch raiders as a ram (docs/AI.md 3.11 `_assign_equip`: the gate's
party) and as grenadiers for the held houses (AI.md 39). English guns come
through the alliance's call to arms as they do now.

**Measured.** `tests/defend_probe.gd` and `west_walls` with a Miskito and an
Itza attacker added to the plan (today the plan has none); the West
campaign sim on 72 seeds (the natives' eliminations and the towns they
take). Open after: the harbour assault (canoe raiders landing at the quay
inside a port's walls during an assault: a town-map scenario change) and
the lake of Tayasal (its land assault a boat landing, as in 1697).

### Buildings a faction can use, and the natives' buildings (as built, 2026-10-29)

**The rule.** `CData.chain_levels(f)` (cached per faction, cleared by `use_pack_script`) is the highest level of
each chain faction f can build. A level L of chain c is offered when a roster row of f needs `[c, L' >= L]`
(`CData.needs_all(key)`: every `UNIT_NEEDS` entry of the row, else its line's chain at its tier or `ART_LEVEL`,
the same numbers as `CRules.needs`), when a character f may raise needs it (`CHAR_NEEDS` with `CHAR_FACTIONS`:
the natives' shaman, Barracks 1) or an `AMMO_AVAIL` row for f does; the Farm, Market, Walls and the Shipyard are
offered at every level to everyone (the Shipyard still only at a port) and level 1 of a chain is reachable
wherever a higher level is. `build_info` refuses a level above the cap with `{"why": "nothing of yours needs
it", "max": 1}` (after "fully built", before the slot / money checks) and carries `"unlocks"` for the next
level (`CData.chain_unlocks(f, c, level)`): the unit rows and characters of f whose requirement on the chain is
exactly that level, then `"ammo:<kind>"` for each ammunition row. Iterated in `LINE_ORDER` and roster order, no
Dictionary iteration in rules code; no state change. **Which factions:** the cap applies to the factions a pack
lists in `CHAIN_CAP_FACTIONS` (west.gd: `itza`, `miskito`). Applied to everyone the derived caps are not full for
Rome (Rome's Stables 2 of 3 and Range 2 of 3 for factions without elephants / the tier-3 range) nor for the West's
Europeans (Barracks 3 only for England's grenadiers, Range and Stables 2): the owner wanted the natives cut, not
the others, so every other faction, the Brethren and all of Rome keep every level (Rome's pins do not move). The
campaign AI reads the same list: a build-up goal (`_buildup`) for a chain the faction has no use for is skipped,
and a level above the cap is clamped to it, so a capped goal never holds the later goals (Workshop, heroes);
the `want` lists already skip what `build_info` refuses.

| Faction | Barracks | Range | Stables | Workshop | Farm, Market, Walls, Shipyard |
|---|---|---|---|---|---|
| Itza | 2 (Holcan) | 2 (fire arrows) | 0 | 1 (the wagon) | 3 |
| Miskito | 1 (a Barracks 2 comes with the torch raiders) | 2 (poison arrows) | 0 | 1 (the wagon) | 3 |
| every other faction, Rome | full | full | full | full | full |

The caps stop new building only: a building a faction starts with or takes stays (a captured Barracks 2 shows
as "(full)" in the panel).

**Names and icons.** `CHAIN_NAMES` in west.gd (culture -> chain key -> [name, short, icon]; the natives'
culture is `CELTIC`) and `CHAIN_NAMES_F` (faction key over it: the Itza's Milpa, the Miskito's Gardens);
`CData.chain_name(c, f)`, `chain_short`, `chain_icon` fall back to the chain's own (so Rome, the Europeans, the
Brethren and independents are unchanged). War lodge / Lodge (icon `lodge`), Hunting ground / Hunting (`hunting`),
Canoe yard / Canoes (`canoe_yard`), Trading post / Post (`trading_post`), Palisade (`palisade`, the existing
stakes glyph), Milpa / Gardens (`farm`). Read by the build popup, the settlement panel's building list and
tooltips, the city card's chips (short name while building), the "built" event, the unit book's "needs" line and
the ammunition's "who, building level" line (`unit_entry.gd`), the recruit rows' "needs ..." reasons
(`CData.local_text(why, f)`; the rules keep the chains' own words in `recruit_check`) and the roster page's
"Tier n (Building n)" lines. How to play names "barracks (the natives' war lodge)" once.

**The build popup says what a level unlocks.** Under each row: "Unlocks: Musketeers, poisoned arrows" (the
faction's `unit_name`s and the ammunition's names) from `info["unlocks"]`; a level that unlocks nothing says its
effect ("Effect: faster replenishment" for the four military chains, else the first clause of the chain's text:
income, growth, the walls); a row at the cap reads "(full)" and "Nothing of yours needs a higher level". The
button's tooltip is the chain's text plus that line. A chain with no level for the faction and none built is
not listed (the Miskito see no Stables).

**Measured** (West campaign sim, 72 seeds x 60 turns, base 28f5253 against after):

| | format 6 before | format 6 after | format 10 before | format 10 after |
|---|---|---|---|---|
| eliminations (per seed) | 51 (0.71) | 53 (0.74) | 59 (0.82) | 59 (0.82) |
| battles (per seed) | 4035 (56.0) | 4040 (56.1) | 3413 (47.4) | 3413 (47.4) |
| by faction: Brethren / Miskito / Itza / Dutch / English / French | 16 / 19 / 5 / 6 / 3 / 2 | 17 / 19 / 6 / 6 / 3 / 2 | 24 / 18 / 12 / 1 / 1 / 3 | same |
| natives alive with Stables / Range 3 | 0 / 0 (Itza 1 seed of 72 at f10) | 0 / 0 | same | same |
| Miskito alive with Barracks 2 (seeds) | 10 | 4 | 12 | 3 |
| Miskito / Itza Workshop 1+ (seeds alive) | 38 of 53 / 48 of 67 | 38 of 53 / 47 of 66 | 40 of 54 / 46 of 60 | same |

The AI never built Stables or a Range 3 for the natives (their mixes have no horse, the Range build-up goal is
2); the cap is for the player, and the AI's change is the Miskito's Barracks 2 (the ordinary want list upgraded it, now refused). Format 6 pins: unchanged. Format 10: seed 2 moves (`e5625ecc` -> `a89c63d6`); the other
five are as before. Rome `== sim:` and `== sim10:` equal the pins. Another agent's terrain pass moves the West
pins again; re-pin on the merged tree.

### Native siege (as built, 2026-10-29)

The plan's "The Itza: escalade and fire" and "The Miskito: the back door" (the sim rules: docs/design/siege_and_towns.md
"Native siege: scaling poles and the melee batter (as built)"; the row: docs/design/battle_sim.md "Native siege: the torch
raiders (as built)"; the AI: docs/AI.md 45). No state format change.

**Scaling poles.** `CBattle.siege_equipment` adds `"poles": POLE_SETS` (2) to an assault on walls (level 1+) by a faction of
`CData.POLE_FACTIONS` (west.gd: `itza`, `miskito`) that holds a building of `CData.POLE_NEEDS` (`[BARRACKS, 2]`, the War
lodge 2) in any region (`CBattle.poles_of`), on arrival too (no siege needed), beside the ladders, the ram, the mantlets
and the towers a siege builds as for anyone. Where the plan was silent or could not apply: ladders cost nothing in the
campaign (they come with siege turns; the plan took them for a Workshop item), so the poles' "60 % of the ladders' cost"
has nothing to scale; they are what a native army cuts on the march, hence "on arrival". "Two per party" is two poles to
a set (a ladder set has five), the party's climb at 70 % of a ladder party's rate. The natives keep the ladders and the
ram a siege builds (they had them before; poles are taken up after them). The formula's kit (`kit_of`) counts poles as
ladders: WALLS_PCT_WEST's kit 0 and kit 1 columns are equal, so the auto-resolve does not move. The siege panel's line
adds "Scaling poles: 2 sets (from the war lodge)"; the battle screen lists them; the unit book's Settlements page has a
paragraph; the custom battle has a Poles toggle (the West).

**Torch raiders.** The Miskito's `siege` line is `["torch_raiders", "", ""]` (the wagon gone: they forage), the row
needs `[BARRACKS, 2]` (`UNIT_NEEDS`), so `CData.chain_levels` gives the Miskito Barracks 2 (was 1) and no Workshop (was
1: the wagon was the only row that needed it; a Canoe yard a region already has stays). The Itza keep the wagon and
cannot raise torch raiders (not in their roster). `UNIT_NAMES`: "Torch Raiders" / "Torches". Mix: `siege` 5 (light 44 ->
39). The campaign AI's wagon rule takes only a wagon from a siege line (the Miskito's would have been the torch raiders).

**Measured.** West campaign sim, 72 seeds x 60 turns (seeds 1000 + 77 n), d963579 against this build (the natives'
captures from the turn events: "captured" with the native the new owner):

| | format 6 before | format 6 after | format 10 before | format 10 after |
|---|---|---|---|---|
| eliminations (per seed) | 53 (0.74) | 49 (0.68) | 59 (0.82) | 63 (0.88) |
| battles (per seed) | 4040 (56.1) | 4120 (57.2) | 3413 (47.4) | 3548 (49.3) |
| by faction: Brethren / Miskito / Itza / Dutch / English / French | 17 / 19 / 6 / 6 / 3 / 2 | 17 / 18 / 5 / 2 / 4 / 3 | 24 / 18 / 12 / 1 / 1 / 3 | 27 / 21 / 12 / 1 / 2 / 0 |
| towns taken by the Itza / the Miskito | 606 / 250 | 593 / 232 | 371 / 178 | 360 / 179 |
| towns the Itza / the Miskito lost | 256 / 202 | 232 / 190 | 183 / 133 | 181 / 142 |
| native assaults (won): Itza / Miskito | 78 (59) / 44 (28) | 81 (60) / 30 (19) | 88 (64) / 22 (17) | 88 (59) / 27 (19) |
| Miskito alive with a War lodge 2 / a Canoe yard (seeds) | 4 / 38 of 53 | 7 / 4 of 54 | 3 / 40 of 54 | 8 / 6 of 51 |
| torch raider units at the end (seeds with any) | 0 | 13 (5) | 0 | 13 (5) |

Within the seeds' noise everywhere: the campaign never fights the sim (the auto-resolve reads the rows' strength and the
kit, which the poles do not move), and the Miskito AI rarely builds the War lodge 2 that unlocks the torch raiders (7 of
54 seeds); the Workshop it no longer builds is the clear change.

Battles (tools/balance `native_walls_itza` / `native_walls_miskito`: the 16 Spanish towns of west_walls x walls 0-2 x 16
seeds, `tests/town_balance.gd --att=itza|miskito`, the West set defending): **unfinished.** Itza before (d963579, storming
bare): 668 of 768 battles, attacker won walls 0 / 1 / 2 89 % (202 / 228) / 82 % (183 / 224) / 37 % (80 / 216). After: 24
battles (Havana walls 0-1), identical to before on those seeds. The Miskito plan was not run. On these plan towns walls 1-2
have no outer wall (the fort is left be in these sets), so the poles cannot bite; the torch raiders' pots (held houses) can.
To finish: `measure.py` both plans on this tree and on d963579 (the probe file copied there).

**(2026-10-31) The walls measure finished, and a stretch battered.** Both plans now target the six walled native towns
(Tayasal, Cabo Gracias, Natchez, Choctaw, Valladolid, Darien; their oppidum plan has an outer wall, a timber palisade at
walls 1, stone at walls 2) x walls 1-2 x 16 seeds, the West set defending. Itza (poles, no ram): walls 1 / 2 58 / 4 %
attacker wins, 4.7-10.5 / 11.8-15 min to decide, the gate never down at walls 2 (they climb or fail). Miskito (poles
and two torch raider units): 16 / 5 % before the AI change, 18 / 5 % after it (docs/AI.md 51: a second torch raider
unit, or one beside a ram or a burning gate or idle 40 s at the gate, batters the nearest free palisade stretch; a
breach in 16 of 96 walls-1 battles, each before the gate; within the interval). The Miskito storm is weak against the
equal-price Spanish set (Darien 62 %, Natchez 0 %); the campaign never fights it (auto-resolve), so this is a reading
for the owner, not a lever pulled.

**Canoe yard moved to the Shipyard (2026-10-29, owner: "If we have nothing to build in the Workshop then it should go away ... it should come with what we need for Canoes").** The natives' Shipyard is the Canoe yard (the war canoes already launch from it); the Workshop, which only the Itza keep for the wagon, is the Craft house. Data only (`CHAIN_NAMES`); no rule or pin moves.

**Native vessels (as built, 2026-11-01; owner: "There is no need for level 2 and 3 shipyards for the natives, unless we can come up with some heavy vessels for them", then: build them, with the naming fix).** Before, the natives built only the war canoe (yard 0) and the Miskito the sloop (yard 1); the Canoe yard 2 and 3 gave them faster repairs alone. Now (`campaign/data/west_ships.gd` ROWS, `sim/sea_types.gd` rows appended after the corbita so every older row keeps its index):

| Hull | Who | Cost / upkeep | Guns / hull / crew | Pace | Carries | Yard | Storm % | Launch | Power |
|---|---|---|---|---|---|---|---|---|---|
| Piragua (the Kalinago sailing dugout) | Itza, Miskito | 260 / 10 | 1 (a swivel) / 22 / 60 | 330 | 4 | 2 | 30 | 2 | 44 (formula) |
| Great canoe (the Maya trader of 1502) | Itza | 420 / 15 | 0 / 30 / 80 | 300 | 6 | 3 | 35 | 1 | 140 (row) |
| Fire canoe | Itza, Miskito | 90 / 4 | 0 / 8 / 10 | 320 | 0 | 2 | 45 | 2 | 80 (row) |
| Brigantine (the existing row) | + Miskito | 500 / 25 | 14 / 45 / 90 | 370 | 2 | Miskito 3 (`yard_f`), the rest 1 | 12 | 1 | 203 |

(2026-11-02) The Carries column: piragua 4, great canoe 6, war canoe 3 (was 1, 2, 1; docs/design/sea.md "Native vessels carry more").

All three dugouts are coastal and rowed. Sea sim: piragua len 18, beam 3, vmax 100, turn 110, 1 gun of 3 at 120 m, hull 180,
crew 60, board 160; great canoe len 24, vmax 92, turn 100, hull 260, crew 80, board 150, no gun; fire canoe the fire ship's
numbers in a dugout (len 13, beam 3, rowed, crew 10, hull 60, `fire` 1; irons, tack and rig 0 as every rowed row, where the brief
said "as the fire ship's": a rowed boat has no no-go zone). Boarding uses the crews table (`SEA_CREWS`: the Itza 115 %, the
Miskito 120 %) as for the war canoe.
- *The ally condition.* A ship row may carry `"ally"`: faction key -> faction keys; that faction builds the hull only while it
  trades with or is allied to one of them alive (`CDip.ship_why`, the treaty lines' own test `_trades_with`, shared with
  `line_why`); the row's other factions are not bound. The brigantine's is `{"miskito": ["england"]}` (the Miskito start allied to
  England). Checked at order time (`CFleet.ship_check` after "your people do not build these": "needs a trade agreement or
  alliance with England"), in `CFleet.buildable` (the AI's list) and in the AI's yard raise. Before format 10 (no treaties)
  nothing is refused, as for the treaty lines. `"yard_f"` (faction key -> level, `CData.ship_yard`) gives the Miskito's
  brigantine the Canoe yard 3 while England's stays at the Shipyard 1.
- *Batches.* A queue is one kind: `ship_check` now treats a different key in the queue as limit 1 (two piraguas a turn, but a fire
  canoe behind them waits a turn; before, a mixed queue of two multi-launch kinds would have passed the smallest batch).
- *The sea sim.* `ST.is_galley` excludes rows with `"canoe"` (the four dugouts: rowed, no gun or one, but never Rome's war galleys:
  no cruise stroke, no galley AI or orders bar), so the great canoe and the fire canoe sail and fight as the war canoe always did.
  The fire canoe is a fire ship by her `fire` flag (`ST.is_fire`, which the sim and its AI already read); a rowed fire ship is
  lit at 80 m and abandoned at 25 m (`FS_LIGHT_OARS_M`, `FS_ABANDON_OARS_M`; sea.md "Native vessels"). The one hull-key compare
  in the sim, `_masts` (the deck melee's mast cells: "sloop" one mast, "brigantine" or "fire_ship" two), is now the row's
  optional `"masts"` (`ST.masts`: 1, 2, default 3, rowed 0); it meant the rig (one, two or three masts), not a class of hull.
  The view's rig drawing reads the same (the fire ship now draws her two masts, as the sim always counted them).
- *Names (view only).* The natives' Workshop is the Craft lodge (short Craft, the Workshop's icon); their Shipyard stays the Canoe
  yard (short Canoes, `canoe_yard`) with its own text through `CData.chain_desc` (a fourth field of a `CHAIN_NAMES` entry): what
  each level builds. The Shipyard texts on the panels (the ship dialog's title, tab and line, the section head, the ship rows' sub
  line, the "needs Shipyard n" refusals through `local_text`, the command bar's action) read `chain_name`; the command bar's
  building chips read `chain_short` ("Canoes 2", "Craft 1"), and the shorts still wider than the 52 px chip a chip word
  (`CommandBar.CHIP_SHORT`: Shipyard "Yard", Workshop "Works", Barracks "Barr.", Hunting "Hunt", Palisade "Stakes"; measured: "Shipyard 2"
  56 px, "Workshop 1" 64, "Barracks 2" 56, "Hunting 2" 52, "Palisade 2" 54 against 50 of room), the tip keeps the full name; the build dialog's
  Shipyard row says "Unlocks: Piragua, Fire canoe" (the faction's rows needing that level, a treaty condition named); a ship row
  with an `ally` for the buyer says "while trading with or allied to England". How to play's Three ways line names the new hulls.
- *Power* (`CFleet.ship_power` at full strength): war canoe 38 < piragua 44 < sloop 122 < great canoe 140 < brigantine 203;
  fire canoe 80.
- *AI* (docs/AI.md 52): the natives value warships by that power (piragua over the war canoe), transports by places (the great
  canoe); their best port's yard goes up a level when a better hull needs it (`AI_YARD_UP`; paid from the treasury above half
  the reserve); fire canoes are never bought by
  the campaign AI (as fire ships) and are sailed at a mark by the battle AI through the flag.
- *The Canoe yard needs no town (owner, 2026-11-01: "a dugout yard is a beach and a shed").* `CRules.build_info` skips the
  settlement-level rule (a level n building needs a settlement of level n - 1) for the Shipyard of a faction in
  `west_ships.gd` `YARD_ANY_LEVEL` (the Itza and the Miskito; `CData.yard_any_level`): a native village port raises its Canoe
  yard to 3. Everyone else's Shipyard, and every other chain, keeps the rule.
- *Measured* (`tests/campaign_sim.gd`, West, 72 seeds x 60 turns; format 6 / format 10; before the native vessels -> as built):

| | before | as built |
|---|---|---|
| Itza alive at 60 | 65 / 60 | 62 / 63 |
| Miskito alive at 60 | 60 / 65 | 66 / 63 |
| Itza best Canoe yard 0/1/2/3 at the end (alive) | 36/6/23/0 and 41/2/17/0 | 20/1/26/15 and 30/1/17/15 |
| Miskito best Canoe yard 0/1/2/3 | 5/54/1/0 and 1/61/3/0 | 4/8/46/8 and 2/11/46/4 |
| Itza launched: war canoe / piragua / great canoe | 790/0/0 and 540/0/0 | 388/41/8 and 349/41/10 |
| Miskito launched: war canoe / sloop / piragua / brigantine | 405/378/0/0 and 376/340/0/0 | 410/348/15/6 and 345/281/15/2 |
| Sea battles a seed | 26.7 / 24.8 | 26.9 / 24.8 |

  An intermediate build (yard raise paid from the whole treasury) had the Miskito alive 50 of 72 at format 6; paid from the
  treasury above half the reserve (as built) 66. The West pins move (the natives' purchases); Rome's are unchanged. The rules
  hash moves; no state shape changes (a ship is its key), no `CState.VERSION` bump.


**The raiding lessons and "Three ways to play" (2026-10-30, view and words; `Tutorial.TURNS` 13 is the one value the rules read).** The
owner: "We should teach raiding stances for the army and the ships, we should also have a section that talks about Asymmetry and the
benefits of the nations. I think Pirate vs Native vs European should mostly suffice."
- *Three lessons after the sail, Goals is lesson 13* (`Howto.LESSONS` 13, `Tutorial.DONE_STAGE` 14, the AI's shield 13 turns, "Lesson n of 13").
  **The order is landing, raid at sea, raid on land**, not the plan's raid first: a fleet that raids sails onto a lane and holds it, far
  from any beach, so a raid ordered first would leave the army aboard with no landing in reach; a landing first leaves the fleet empty
  beside the coast and the army ashore, and then both raids can be ordered. The lesson 9 sail waits a turn for the army to board (the
  fleet-waits rule), so lesson 10 begins with the fleet still in port and the army aboard; every coast of the profiles' `raid` region is
  within one turn of both seats' ports (probed: reach turn 0 from Port Royal and from Leogane), so one tap on a lit beach replaces the
  stored voyage with a voyage to a land cell, which lands the troops on arrival (`CFleet.plan` with `landing`; it is an `fmove`, not a
  `land` order, which needs the fleet beside the beach already). `Tutorial.landing_cell()` is that beach: of the raid region's `MapView`
  beach cells that are `land_ok` and touch a sea cell of this turn's reach (`CFleet.reach` 0), the one nearest the town.
- *The raid region.* `PROFILES[i]["raid"]` = `santiago_de_cuba` (the region Oriente, Spanish in the West start; New Spain is at war
  with both seats). Not Tortuga Coast (`port_de_paix`, the Brethren's), not Cibao (unowned for England alone, France's target in the hot
  seat, taken at lesson 6) and not Santo Domingo (unowned in the West start). The lane lessons need nothing from the profile: lanes 28,
  29 and 37 to Santiago de Cuba are hostile to both seats and in reach, and `best_raid(fleet)` picks the richest.
- *Objectives* (table above). Lesson 11 counts only an `fraid` order: after the landing the fleet already lies on a hostile lane, and
  `CLanes.raiders` would make the lesson met before the player did anything. Lesson 12 reads the stance order (`{"t": "stance", "a", "s": 4}`)
  or `CState.stance(a) == 4`. `skip()` does each: `set_fmove` to the landing cell, `set_station(fleet, best_raid(fleet), -1)`,
  `panels._set_stance6(army, 4)`; lesson 9's skip now embarks at once for an army in port (it only knew the march to the beach).
  Words: `lesson_10` .. `lesson_12`, `lesson_10_done` (the met line); the closing card gains "Every nation plays its own way: see Three
  ways to play in How to play."
- *A battle may arrive.* The tutorial's shield covers declared wars only; in the test run Spain attacks the empty Sevilla la Nueva (English since lesson 6)
  at the end of lesson 11's turn, a pending battle that hides the card until it is fought or auto-resolved (the test auto-resolves it).
- *Three ways to play* (the ninth How to play section, `SECTIONS` id `ways`, lines `ways_1` Europeans, `ways_2` Pirates, `ways_3` Natives; the
  title menu, the campaign Menu and the battle Menu all list `SECTIONS`). Every claim is a rule as built: the Europeans (no building cap,
  `chain_levels` full; frigates for all, ships of the line for England and the Dutch only, Spain's galleons carry six, `west_ships.gd`; the
  natives have no gun rows); the Brethren (`CSea`: lane raid `LANE_RAID_TAKE`, sack by policy: `SACK_TURNS` 3 of a nation's town's income (8 for a town with no owner, `SACK_TURNS_FREE`, since 2026-11-19 (corrected 2026-11-30 to match the data)) and
  `SACK_TREASURY_PCT` of the owner's gold, every building a level down, haven crews `HAVEN_PCT` 20 % cheaper up to 45 % with infamy, `INFAMY_SACK`
  12 a sack, `MARQUE_TURNS` 12 and `MARQUE_BONUS_PCT` 50, "pirates live on while they have a ship"); the Itza and the Miskito (cover on their
  rows, `CHAIN_CAP_FACTIONS`: no Stables, War lodge and Range level 2, `POLE_FACTIONS` scaling poles from a War lodge 2, the Itza's Holcan and fire
  arrows, the Miskito's torch raiders and poison arrows, war canoes land a war party on any beach, `TREATY_LINES` the Miskito musket line).
- *Tips.* `tip_raid` (an army of ours that can raid is selected, or its region is: the Raid action is offered) and `tip_lane_raid` (a
  fleet of ours with a lane to raid is selected), `TIP_KEYS` ten; both wait while the tutorial runs, like the rest.
- *Tests.* `tests/tutorial_test.gd` plays lessons 1 to 13 for England (10: the pointer on the fleet and then the lit beach, the landing;
  11: the pointer on the fleet's Raid button, pressed; 12: the region's Raid button, pressed), a skip run for lessons 9 to 12 from lesson 9,
  France's three objectives on its own orders, nine sections and the `ways_*` lines. `menu_test` expects nine sections.

### Ambush battles (as built, 2026-11-01)

The owner, on a phone: "during an ambush we need to work on the spawn points. One side looks like a bunch of squares and the
other shows placing units right on top of the enemy. We should be able to place in both sides of a narrow marching army with
ambushes." Two faults: `Scenarios.field_zones` gave every unit outside its side's band a box of its own (a flank group was a pile
of squares), and a flank group stood inside the other side's half, so the enemy could deploy onto it.

- **The rule** (`CBattle.is_ambush(st, b)`, a pure function of the state): a field battle (`kind` "field", not a settlement's, not
  a river crossing) whose lead defending army (`b["def"][0]`) is caught on the march: its stance is `ST_FORCED`, or it moved into
  this region this turn (`moved` set and `from` a region other than this one). `moved` and `from` are cleared in `end_turn`, so
  they are exact for the turn's battles; `dest` is not used (it is cleared on arrival). Forced-march morale
  (`FORCED_MORALE_PCT`) applies as before.
- **The column.** The map's axis is horizontal (`y = height / 2`). The defenders (reinforcement armies keep their edge
  placement) stand in column of march, `files` 4 for foot, 3 for cavalry, the engines and wagons as they are, 12 m between units
  (depth = ranks x rank spacing), facing along the axis, heading east unless the lead army came from the east
  (`CData.sector` of its `from` region 1-3: west). Order from the van: half the cavalry (one cavalry unit if there is one), the
  skirmishers, the line infantry, the wagons, the artillery and the general, the rear guard (the last line unit, the rest of the
  cavalry). Width = max(560, column + 2 x 120 m), no 960 m cap; height as before. 
- **The attackers** keep today's line (`_layout`, 100 m off the axis, missile screen 85 m) facing the column: north of it for an
  approach from the north (sectors 7, 0, 1), else south; from the east or west (sectors 2, 6) the line is split in two halves, the
  first half of the line units north and the second south, the cavalry and skirmishers all south.
- **Zones.** The scenario key `"ambush": <sim side>` names the defenders' side. `field_zones` gives that side one strip
  (`|y - height / 2| <= 40`, the whole width) and the attackers two bands, north and south, each from 70 m off the axis to the
  map edge (the player places on both sides of the column). In every battle, plain or ambush, `field_zones` now merges the
  padded (40 m) boxes of a side's units outside its band that touch into one box per group, and cuts each rect (band, strip,
  box) so it holds no enemy unit: the padded box of every enemy unit it reaches is taken out (left / right / above / below
  pieces, slivers under 40 m dropped). The rule is integer maths over arrays in unit order.
- **The sim.** `BattleSim._setup_deploy` does not let the battle AI deploy the ambushed side at tick 0 (its column stands as
  placed, as on settlement maps); a human on that side may still place units inside the strip. The key is read only there.
- **Not changed.** No `CState.VERSION` bump (the state's meaning is unchanged), the rules hash moves (`campaign/` changed),
  scenarios without the key hash as before; auto-resolved battles (the formula) never build the layout.
- Tests: `tests/ambush_test.gd`; shots `tests/amb_shot.gd` (top and oblique deployment views).

### A landing is contested, and a fleet puts to sea when its port falls (as built, 2026-11-02)

The owner (phone, West, as the Miskito): "One of my big groups of ships off the coast of my city just disappeared when
Tierra Firme landed and took the city. I didn't get a chance to fight with my fleet, I didn't even see them land and
their ship is gone already. I'm not sure how they even got to my city." Diagnosed in the rules (headless probe, the
session scratchpad `port/diagnosis.md`): a docked fleet had no zone and fought nothing, so a transport sailed to the beach
one cell from it and landed with no battle; an undocked guard only blocked the voyage ("no way there by sea"), it never
fought it; when the town fell `CFleet.take_docked` handed every ship docked there to the captor as a prize (troops
aboard destroyed); the transport came from beyond sight in one turn (24-40 cells a turn against 3 cells of coastal sight)
and dropped out of sight again with the town, whose coast had been the player's only sight there; the report said only
"An army landed in Bluefields Lagoon."

- **The contested landing** (`campaign/cfleet.gd`). Troops landing in a region whose port holds a docked fleet at war
  with them (`landing_defenders`: docked in the landing cell's region, reaching the transport this turn at its pace, not
  busy, not the flota nor a story fleet, not spared by the tutorial's shield) meet it first (`_contest`, after the
  voyage, in `execute_moves`, and for a `land` order beside the beach): the defenders cast off and fight the transport
  and the friendly fleets in its zone at the transport's cell, with the port's guns (`PORT_DEF_PCT` + walls) as any
  defender in its own port. With a human on either side the battle is the fleets' usual pending sea battle (fought or
  auto-resolved; co-op as any sea battle) carrying the landing (`"land": [fleet, cell, army, the last cell of the voyage]`
  on the battle record); `apply_sea` lands the troops when the landing side won (or nobody is left to stop it), beside
  the fleet, free to march next turn; lost, they stay aboard. AI-only it resolves at once and the troops land the same
  turn when the landing side won. An AI defender stays behind the mole unless its power there is at least the sortie's
  odds of the landing side's (`CAIFleet.fights_landing`, docs/AI.md 57); a human defender always comes out. A voyage
  whose every way to the beach lies in the zone of a fleet guarding it (within `FLEET_ZONE` + 1 of the beach) is no longer
  refused: `plan` opens those zones (`block_mask` `land_at`, `contest` 1) and the step into the zone is the sea battle,
  which carries the landing the same way (won at once: the fleet sails on to the voyage's last cell and lands). The
  AI's own landings are unchanged: they already avoid guarded beaches (`_approach`) and stronger fleets near the route,
  docked ones included (`_ferry_safe`); the Rome navy uses the same code.
- **The port falls** (`take_docked`, called by `CRules._capture`). A fleet docked there that is not friendly to the
  captor puts to sea: cast off onto the open sea cell nearest its dock within `PORT_CELLS` of it that lies in no zone
  of a fleet at war with it (`put_to_sea_cell`; along the coast for canoes), ships, crews and troops aboard kept (event
  `fleet_to_sea`: "Your fleet at Bluefields (4 ships) put to sea when the town fell to Tierra Firme."). Only a fleet with
  no such cell (penned in by enemy ships) is taken as before (prizes at `TAKEN_PCT`, the troops lost; `fleet_taken`
  with `why` "penned": "... they could not get out").
- **The seen landing.** `land()` marks the fleet `lw` [turn, the region's owner, its cell] when it lands troops in a
  region not friendly to it; `CSight.compute` shows the owner's team that cell while the fleet lies on it, the turn it
  lands and the next (so it stays in sight when the town falls that next turn); `CFleet.end_of_turn` drops the mark at
  the second turn's end or when the fleet sails off (the AI may sail the empty transport away the next turn as before).
  A landing after a pending battle counts from the turn just resolved.
- **The report.** `landed` carries the units (`n`), the region's owner (`to`: the defender is always told, whatever the
  fog), the fleet's ships and its captain: "Tierra Firme landed 7 units at Bluefields Lagoon from the sea (two Tierra
  Firme galleons and a Tierra Firme frigate)."; `landing_contested` (how: withdrew / pending / won / lost) says the
  port's fleet came out or stayed in; a `captured` by troops that landed in the region in the last two turns has `sea`:
  "Tierra Firme took Bluefields from Miskito with the troops it landed from the sea." Old events read as before.
- **State.** New optional keys only (the battle's `land`, the fleet's `lw`, event keys), read with defaults: no
  `CState.VERSION` bump; the rules hash moves.
- **Measured** (`campaign_sim` 72 seeds x 60 turns, all AI Average, HEAD -> after; a seed's mean, eliminations of 72):

| | Rome f6 | Rome f10 | West f6 | West f10 |
|---|---|---|---|---|
| eliminations (total) | 154 -> 162 | 131 -> 146 | 39 -> 37 | 38 -> 48 |
| battles | 47.2 -> 45.9 | 38.2 -> 38.5 | 57.7 -> 59.4 | 48.3 -> 47.3 |
| sea battles | 8.5 -> 9.3 | 6.7 -> 7.9 | 26.8 -> 28.1 | 22.5 -> 23.4 |
| landings (armies landed) | 8.4 -> 7.9 | 7.2 -> 7.3 | 21.9 -> 22.3 | 21.6 -> 19.3 |
| landings contested | 0 -> 0.62 | 0 -> 0.36 | 0 -> 2.12 | 0 -> 2.00 |
| fleets put to sea / taken in port | 0 / 4.53 -> 4.26 / 0.21 | 0 / 2.78 -> 3.08 / 0.22 | 0 / 4.11 -> 4.79 / 0.04 | 0 / 3.49 -> 3.54 / 0.12 |

  Per faction (eliminated in N of 72): Rome f6 Carthage 9 -> 10, Epirus 57 -> 57, Gauls 17 -> 19, Greeks 5 -> 2,
  Iberians 4 -> 5, Macedon 28 -> 28, Rome 13 -> 12, Syracuse 21 -> 29; Rome f10 Carthage 4 -> 5, Epirus 41 -> 44, Gauls
  16 -> 19, Greeks 4 -> 6, Iberians 10 -> 15, Macedon 26 -> 31, Rome 9 -> 7, Syracuse 21 -> 19; West f6 Brethren 16 ->
  15, Dutch 6 -> 2, England 3 -> 2, France 0 -> 1, Itza 4 -> 10, Miskito 10 -> 7; West f10 Brethren 22 -> 18, Dutch 1 ->
  2, England 0 -> 4, France 2 -> 4, Itza 8 -> 16, Miskito 5 -> 4. No cell is beyond the two 95 % intervals combined, but
  the Itza double in both formats (pooled 12 -> 26 of 144, beyond the pooled interval). The cause (an Itza probe over
  the same 72 West f10 seeds): every AI contest was a withdrawal (the landing AI never lands where the defenders
  outgun it, so the 110 % sortie odds are never met), and the ships the captors used to seize in fallen ports, 251 ->
  9 (New Spain's 78 -> 0, the Brethren's 64 -> 5), now put to sea: the Itza, who take Spanish ports often (336 ->
  324 towns), no longer get their galleons, and the Spanish fleets that escape carry troops back (the Itza lost 152
  -> 197 towns, 62 of them now by troops landed from the sea). Not tuned: the rule is the decided design; open for the
  main session.

### The defender's choice at a landing: fight at sea, stand off, support the shore (as built, 2026-11-05; the stand-off only)

The owner, after the contested landing: "Yeah we should figure out a decline option, but we should also allow the ships
to either fire on the land, or land their boat to contribute warriors to the fight." The main session's design gives
the defender three choices on the pending contested landing: fight at sea (the sea battle of 2026-11-02), stand off
(decline: no battle, the landing goes ahead) and support the shore (the landing goes ahead and the fleet takes part in
the land battle for the region: its guns as shore batteries, its crews landing by boat). Built: the first two. The
third needs more than the harbour assault's amphibious machinery, so the build stopped there by the brief's rule; its
design and cost are battle_sim.md "A fleet at the shore (design and cost, 2026-11-05; not built)".

- **Stand off** (`campaign/cfleet.gd`). A pending sea battle that carries a landing (`"land"`) may be stood off when a
  human faction holds a fleet on its defending side (`CFleet.can_stand_off`; an AI defender chose already when the
  landing met it: `CAIFleet.fights_landing`, docs/AI.md 57 and 58). The choice is the battle's outcome: mode
  `CFleet.STAND_OFF` ("standoff"), applied by `CTurn.apply_battle` as any outcome (online: claimed as an auto-resolve
  and uploaded, so the co-op peers and the server's compare-and-swap see one input). `apply_sea` then: no sea battle
  (not counted in `stats.sea_battles`, no `sea_battle` event, no diplomatic "fought side by side"), nobody hurt; the
  fleets that cast off from the port to meet the landing lie in it again (`_contest` keeps them on the battle record,
  `"dock"` [[fleet, region]], restored where the fleet may still dock there; a guard met at sea on the way in stays
  where it is); the troops land beside the transport as after a won battle (`_land_after`, free to march next turn),
  the fleet seen by the region's owner as any landing. A stand-off outcome on a battle that is not a landing, or with
  no human defender, is ignored (the formula decides, as for any outcome mode but "fought" / "forfeit").
- **The dialog** (`game/campaign/sea_screen.gd`, the pending battle card, and `online_ui.gd`'s card): a contested
  landing's card says "Tierra Firme is landing 4 units at Bluefields." and, to the defender, "Fight at sea (Fight or
  Auto-resolve): the troops land only if their ships win. Stand off: your ships stay in port, nobody is hurt, and the
  troops land unopposed."; a Stand off button stands before Auto-resolve and Fight (the attacker sees the line without
  the choice). The result is the plain result dialog with the report lines.
- **The report.** `landing_contested` with how `stood_off`: "Miskito's ships at Bluefields Lagoon stood off and let the
  landing go: Tierra Firme put the troops ashore unopposed.", then the usual `landed` line.
- **The AI.** Its choice is unchanged: the sortie's odds (`SORTIE_ODDS_PCT`) decide fight or stay behind the mole,
  which is the stand-off (docs/AI.md 58). No new knob.
- **State.** New optional battle key `"dock"`, the outcome mode and the event's how; no `CState.VERSION` bump; the rules
  hash moves. AI-only games never meet a pending battle, so `campaign_sim`, the pins, ROME_20 and the AI goldens are
  unchanged.

Open: support the shore (designed, not built; built the same day: "Support the shore (as built, 2026-11-05)" below);
the attacker's transports supporting the shore (built there too); the stand-off for a human attacker (the attacker
cannot decline the sea battle; he may withdraw only by forfeiting it).

### Support the shore (as built, 2026-11-05)

The owner: "let's do the full build of the shore and landing." The third choice at a contested landing and the
attacker's transports alike: a fleet off a port town takes part in the land battle for it, its hulls on the water of
the town's battle map (their guns firing as shore batteries, a quarter of each crew ready to land by boat: battle_sim.md
"A fleet at the shore (as built, 2026-11-05)"). West pack only (`west_ships.gd` `SHORE_SUPPORT` 1; Rome's ships script
has none, so Rome plays and hashes as before).

- **The choice** (`campaign/cfleet.gd`, fleet key `"sh"` [region, the turn]): kept the turn it is made and the next
  (dropped at the end of that next turn, `end_of_turn`; kept on while a siege of the town goes on and the fleet lies off
  it (`_shore_siege`), so it reaches the assault that ends the siege; dropped when the fleet moves (`place` to another
  cell) and when the battle it took part in is applied). Made: (1) by a human defender at a contested landing, the
  outcome mode `CFleet.SUPPORT` ("support") on the pending sea battle (the card's Support the shore button beside Stand
  off, Auto-resolve and Fight; online claimed as an auto-resolve and uploaded as the stand-off): the landing goes ahead,
  the fleets lie in their port again with `sh` from the landing's turn (`_stand_off(..., support)`, event
  `landing_contested` how `supported`); (2) by an AI defender whose docked fleets stay behind the mole (below the
  sortie's odds) when `SHORE_DEF` (how `support`); (3) by an AI attacker's transport that has landed troops on an
  enemy's port (`CFleet.land`, `SHORE_ATT`); (4) by any player's fleet with the order `fshore {fleet, on}` (the fleet
  card's Shore / Leave action): its own fleet, not in a pending battle, not the flota or a story fleet, within
  `SHORE_CELLS` (4) of a port town (`CData.is_port`: the towns whose battle map has the sea) that is its own, a
  friend's or an enemy's at war (`shore_check`). Event `shore_set`.
- **The battle** (`mark_shore`, in `resolve_turn` with the new battles' reinforcements): a settlement battle of region r
  records `"shore"` [[fleet, ship index, ship key, campaign side]]: the ships of the fleets supporting r, within
  `SHORE_CELLS` of its town, friendly to its attackers (side 0) or its defenders (side 1), in fleet id and ship order, at
  most `SHORE_MAX` (6) a side. A battle away from the water (a sally, a relief, an interception, a town that is no
  port) takes none and tells the fleet (`shore_inland`), which keeps its choice. `CBattle.build` adds the ships to the
  scenario (`_shore_ships`: `Scenarios.ship_entry` with the ship's guns x hull %, the crew aboard x 25 %, the native
  vessels' parties as canoe raiders; `ctl` by the units' controller rule, `f` for the view) and `built["shore"]`
  maps the sim's ships back; the pre-battle card says "At sea: ..." (`BattleScreen.shore_line`).
- **The auto-resolve** (`CBattle.side_strengths`, so the formula, `battle_odds` and the shown odds alike): a side's
  supporting ships add `CFleet.shore_strength` (a gun pair `SHORE_GUN_STR` 200, the landed naval guns' price a gun;
  the landing party its men x its row's cost a man: marines 7, canoe raiders 4), capped at `SHORE_CAP_PCT` 10 % of the
  side's own strength (a frigate's 4 guns and 50 marines are 1,150, a sloop's 305: the cap binds for any fleet against
  an army of any size). The formula's outcome lands every party and takes its side's killed share from it (no RNG
  drawn: the same draws as before), no shots, no guns silenced. The 10 % cap is the design's, kept against the probe: battle_sim.md "A fleet at the shore (as built)" measured a
defenders' navy at 7 -> 5 of 8 attacker wins and an attackers' navy at 7 -> 8 of 8, while 10 % of a side's strength
moves the formula's chance (`WIN_EXP` 7) from 87.5 % to about 78 % and 93 %: smaller than the probe's swings, but
within its intervals at 8 seeds (about +-30 points), so the cap stands until a larger probe says otherwise.
- **The losses** (`CFleet.apply_shore`, called first by `CRules.apply_outcome` for a land battle): outcome `"shore"`
  [[fleet, ship index, ship key, crew lost (her gunners and her party's killed), the gun deck's hits %, shots, men
  landed, kills, silenced, side]] (`CBattle._shore_outcome` from the sim's result, or the formula's rows): each ship
  loses the crew lost as % of her row's crew and `SHORE_HULL_PCT` (40) % of hull per 100 % of her gun deck's hits,
  neither below `SHORE_FLOOR` (5): a hull is never sunk from the shore. Every fleet that was in the battle stops
  supporting and is told (`shore_support`).
- **The report.** `shore_support`: "Your fleet at Bluefields supported the shore: 50 men landed, 18 lost, the guns fired 9
  times; 1 ship silenced." (`none` 1: "could not join the battle: the town's map has no water for the ships"); `shore_set`
  (own faction): "Your fleet lies off X to support the shore in the battle for it (this turn and next)."; `shore_inland`;
  `landing_contested` how `supported` / `support`: "Miskito's ships at Bluefields Lagoon let the landing go to support
  the shore: Tierra Firme put the troops ashore, and the ships will fight in the battle for the town."
- **The AI** (docs/AI.md 63): `SHORE_DEF` and `SHORE_ATT` (cai_profile.gd, ids `SK_SUPPORT + 57` / `+ 58`): Easy 0,
  Average and Skilled 1; a fleet supporting the shore holds its place (`CAIFleet.act`: before every other job but a
  hurricane's run).
- **State.** New optional keys (the fleet's `sh`, the battle's `shore`, events), read with defaults: no
  `CState.VERSION` bump; the rules hash moves.

**Measured** (campaign_sim, West, 72 seeds (indices 0-71) x 60 turns, all AI Average; before = HEAD 431d224):

| West, 72 x 60 | f6 before | f6 after | f10 before | f10 after |
|---|---|---|---|---|
| Landings (`landed`) | 1,593 | 1,631 | 1,487 | 1,434 |
| Contested landings | 146 | 158 | 148 | 143 |
| ... the docked fleet stayed in port / supported the shore / came out and lost | 144 / 0 / 2 | 0 / 155 / 3 | 148 / 0 / 0 | 0 / 142 / 1 |
| Supports chosen (`shore_set`: defenders' and transports') | 0 | 522 | 0 | 402 |
| Battles a supporting fleet took part in (`shore_support`) | 0 | 256 | 0 | 161 |
| ... men landed / lost (the formula's) | - | 28,158 / 6,386 | - | 17,267 / 3,998 |
| Supports that met a battle away from the water (`shore_inland`) | 0 | 113 | 0 | 131 |
| Battles | 3,970 | 4,006 | 3,210 | 3,264 |
| Eliminated: Brethren / Itza / Miskito | 12 / 4 / 6 | 12 / 4 / 8 | 16 / 5 / 4 | 22 / 9 / 2 |
| Eliminated: England / France / Dutch | 1 / 1 / 1 | 2 / 3 / 2 | 1 / 2 / 1 | 1 / 1 / 1 |

New Spain and Tierra Firme were never eliminated. No faction moved beyond the two 95 % intervals combined (the largest:
the Brethren at f10, 16 -> 22 of 72, 22 -> 31 %, the combined half-width about 14 points; the Itza at f10 5 -> 9). An
AI-only campaign meets no human choice; the AI's defender almost never comes out at a landing (note 57's odds), so
nearly every contested landing is now a support. Rome: the pack has no `SHORE_SUPPORT`; its campaign_sim f6 / f8 /
f10 pins are seed for seed identical, and so are its 72 x 60 runs at f6 and f10 (all 144 final hashes equal).
### The Itza after the sea rules (as built, 2026-11-05)

The owner, on the Itza dying about twice as often after the 2026-11-02 sea rules (the contested landing and the
native vessels' places): "Yeah the natives are extremely under gunned in the water. And crossing takes time to set up
and execute properly." So the tribes cannot contest the sea, and their survival has to come from elsewhere.

**Measured first** (a native probe equal to `campaign_sim`, the session scratchpad `itza/native_probe.gd`: 144 seeds,
seed indices 0-71 and 100-171, x 60 turns, all AI Average, West formats 6 and 10; "before" is this tree with
18aeb7c's and 729622b's campaign changes reverted, which reproduces both commits' "before" counts exactly):

| Eliminated of 144 | before f6 | HEAD f6 | before f10 | HEAD f10 |
|---|---|---|---|---|
| Itza | 9 | 18 | 26 | 31 |
| Miskito | 24 | 19 | 15 | 8 |
| England / France / Dutch | 12 / 1 / 17 | 5 / 3 / 9 | 1 / 5 / 1 | 2 / 4 / 2 |
| Brethren | 33 | 25 | 38 | 33 |

- **Who ends the Itza.** The Miskito, the other tribal AI: they took the Itza's last town in 10 of 18 deaths at
  format 6 (1 of 9 before) and 16 of 31 at format 10 (14 of 26 before); New Spain 5 / 9, England 3 / 5. At format 10
  a Miskito war preceded 24 of the 31 deaths (declared by the Miskito: 38 such wars in 144 campaigns; no call to arms);
  at format 6 the Itza start the fight (85 wars on the Miskito) and lose it. The Itza sit on four villages with 35-40
  units and about 2,000 gold for 30 turns (a village recruits one unit a turn), then one war takes Valladolid,
  Tabasco and Orizaba and Tayasal overland in 8-10 turns. Tayasal fell to the Miskito in 14 (f6) / 22 (f10) campaigns,
  by land.
- **What the sea rules changed.** The Itza no longer seize the Spanish galleons in the ports they take (prizes 2.21 ->
  0 ships a campaign at f6; their fleet at turn 60 6.0 -> 3.0 ships), and the Spanish fleets that put to sea from a
  fallen port carry their troops back: 163 (f6) / 109 (f10) of the Itza's towns lost were taken by troops landed from
  the sea, mostly Valladolid to New Spain. And the Miskito, needing fewer hulls with the canoes' new places (10.4 ->
  7.7 hulls a campaign at f6, 9.3 -> 5.3 at f10), put the money into troops (35.9 -> 37.8 units at turn 60, f6) and win
  the tribes' war more often (Itza towns lost to the Miskito 98 -> 152 at f6, 82 -> 106 at f10).
- **The cause in a sentence.** Without the prize galleons and against a Miskito that spends less on canoes, the Itza
  lose the war between the two tribal AIs (a war the Itza and the Miskito, 500 km apart with Spanish lands between,
  never fought), and the Spanish landings finish the rest.

**Change** (docs/AI.md 59, behaviour only, no bonus, no new state): the West's tribes are one AI kin group (`west.gd`
`AI_KIN`); an opportunistic war on kin needs `KIN_WAR_PCT` (Average and Skilled 200, Easy 100 as before) % of the
usual war ratio, so a tribe fights the other only when it is twice as strong as it would need to be against anyone
else. A player of either tribe may still make war on the other. Two rounds: never (`KIN_WAR_PCT` 0), then 200 (kept:
a tribe overwhelming the other may still take it, and Easy keeps its old wars).

| Eliminated of 144 | HEAD f6 | never f6 | as built f6 | HEAD f10 | never f10 | as built f10 |
|---|---|---|---|---|---|---|
| Itza | 18 | 3 | 4 | 31 | 12 | 12 |
| Miskito | 19 | 3 | 5 | 8 | 5 | 6 |
| England / France / Dutch | 5 / 3 / 9 | 10 / 3 / 11 | 9 / 3 / 7 | 2 / 4 / 2 | 2 / 4 / 2 | 2 / 4 / 2 |
| Brethren | 25 | 22 | 18 | 33 | 37 | 38 |

As built: Itza 4 + 12 of 288 (2 and 6 of 72 a format; the earlier spread 4-9 of 72), Miskito 5 + 6 (2.5 and 3 of 72);
New Spain and Tierra Firme 0 throughout; no European faction nor the Brethren beyond the two 95 % intervals combined.
Kin wars: the Miskito on the Itza 31 -> 3 (f6) and 38 -> 3 (f10), the Itza on the Miskito 85 -> 11 and 5 -> 0. The
Itza's towns at turns 20 / 40 / 60: f6 5.0 / 5.9 / 6.2 -> 5.2 / 6.7 / 7.6, f10 4.2 / 4.2 / 3.9 -> 4.3 / 4.5 / 4.4; units
at turn 60 f6 51 -> 65, f10 39 -> 45; their treasury still piles up (2,250 -> 3,200 gold at turn 60, f6). The Itza's
remaining deaths are New Spain's and England's (8 and 4 of 16 last towns), many by landings at Valladolid.

**Pins.** The AI's war choices are in the state hash: West format 6 seeds 1, 2, 4, 5, 6, format 8 the same five and
format 10 seeds 1, 3, 5 moved; Rome, `ROME_20` and the AI goldens unchanged. Test: `campaign_test` `_ai_kin`.

**Open.** The tribes are now below their earlier spread at format 6 (the Itza 2, the Miskito 2.5 of 72), safer than
before the sea rules there; the Itza still hoard about 2,000-3,000 gold (village recruiting); they build few canoes
(1.1 war canoes and 1.8 piraguas a campaign) and land almost never (0.1 a campaign), so New Spain's landings at
Valladolid go unanswered; the AI's tribal landings and a home garrison counting the new places were not changed.

### The tribes' ambitions (as built, 2026-11-05)

The owner: "can we give the tendency for the tribes to strike a treaty and desire to move north along the coast? While
the Miskito want to move south to push out the Terra Firma?" This is an ambition layer for the campaign AI, driven by
data, so any pack or faction can get one; docs/AI.md 61. It is behaviour and data only: no bonus to strength, no new
state, no format bump. Easy runs none of it (its knobs are 0). Rome has no ambitions, so its pins, `ROME_20` and the AI
goldens did not move.

**Data** (`west.gd` `AI_AMBITION`, read through `CData.ambition_regions(f)`, which gives region indices in the list's
order, and `CData.ambition_treaty(f)`). Each row is `[faction, treaty, regions]`, with the first region wanted most.
Each list follows the land routes outward from the tribe's start.

- **The Itza** (Tayasal lies south of the Yucatan towns), north up the coast: **Belize** (next to Tayasal and
  Valladolid), **Valladolid** (their own at the start: while held it is skipped), **Merida** (Valladolid's neighbour),
  **Campeche** (Merida's), then **Tabasco** at the Gulf's foot.
- **The Miskito**, south against Spain (Tierra Firme until 2026-11-30): **Bluefields** and **Talamanca** (their own), **Granada** (inland off
  Bluefields), **Veraguas** (next to Talamanca), **Portobelo** (Spain's since 2026-11-30), the **Darien**, then **Cartagena** (by
  sea from Portobelo).

Both rows ask for the treaty "kin".

**Rules** (`campaign/cai.gd`; knobs in `cai_profile.gd`, ids 132-135):

| Knob | Easy | Average | Skilled | What it does |
|---|---|---|---|---|
| `AMB_TREATY` | 0 | 25 | 25 | From turn 1 the AI proposes a **trade agreement**, never an alliance, to its kin every turn while at peace (a human kin is asked on turns 1, 11, 21, ...). The kin accepts without the strength test, with the trust floor lowered by 25. |
| `AMB_TARGET_PCT` | 0 | 100 | 100 | An attack target on the list is worth +100 % for the first region, scaled down by position (the Itza's five: +100 / 80 / 60 / 40 / 20 %). The idle armies' pick uses it too. Free armies march to the frontier region that faces the first list region not friendly, when one is in reach. |
| `AMB_WAR_PCT` | 0 | 150 | 150 | The opportunistic war on the holder of the next region (the first on the list that is not ours, not independent, not kin and not friendly) is tried first, at 150 % of the chance. The war ratio, the pacing, the cover and the kin rule apply as to any war. |
| `AMB_SPEND_PCT` | 0 | 50 | 50 | While the list has a region not ours: a War lodge 2 at the first centre with a Barracks, once it is a town (the poles of the native assault, the tier-2 rows); then, when the next region lies on a landmass where the faction holds nothing, a Canoe yard 2 at its first port. Paid from the treasury down to half the reserve. |

Why trade and not an alliance: the first build used an alliance at format 10. That took the Miskito out of their
English ally's side: an alliance takes a faction out of the war sums (`bloc_strength`) and out of the calls to arms
(`_call_allies`) against its other ally. So the Itza's war on Belize opened, and England was eliminated in 11 of 144
campaigns against 2. Under a trade agreement the kin rule of AI.md 59 (`KIN_WAR_PCT`) stays what stops the kin wars.

Defence keeps its place. The attack plans come after the sieges and the hunts. The holds (`_hold`: the threat and the
landing threat) and `needed_home` still keep an army at home, and an army already on a frontier region does not move
for the ambition. The recruit-slot rule is unchanged. The test switch `CAI.no_amb_march` turns the frontier march off
for the probe; nothing else reads it.

**The hoard, read again.** The Itza's 2,000-3,000 gold at turn 30 is the AI's reserve: one turn of upkeep
(`RESERVE_TURNS` 1; at format 6 a treasury of 2,159 against an upkeep of 2,256 at HEAD). Recruiting stops at the upkeep
share and building at the budget above the reserve, so the money is kept, not idle. What it never bought was the War
lodge 2 (Itza 0.18 a campaign at format 6, Miskito 0.03): the build-up asks the natives only for a Barracks 1, for the
shaman. The spend buys it.

**Measured** with the native probe, which plays exactly as `campaign_sim` (session scratchpad `amb/native_probe.gd`):
144 seeds (indices 0-71 and 100-171) x 60 turns, all AI Average. "Before" is HEAD e04824f. Earlier rounds used the
alliance, with `AMB_WAR_PCT` at 300, 150 and 100.

| Eliminated of 144, f6 / f10 | Before | Alliance, war 150 | As built (trade) |
|---|---|---|---|
| Itza | 4 / 12 | 6 / 4 | 6 / 2 |
| Miskito | 5 / 6 | 8 / 0 | 8 / 3 |
| England | 9 / 2 | 10 / 11 | 10 / 1 |
| France / Dutch | 3 / 4, 7 / 2 | 2 / 0, 9 / 1 | 2 / 3, 9 / 0 |
| Brethren | 18 / 38 | 29 / 32 | 29 / 24 |
| New Spain, Tierra Firme | 0 | 0 | 0 |

As built, before -> after (format 6 / format 10):

- **Treaty and kin wars:**
  - The kin trade is struck in 144 / 144 campaigns, on turn 3. Before, a trade came in 120 / 125 campaigns, at a mean
    turn of 11.8 / 15.0.
  - Kin wars declared: Itza 11 -> 8 / 0 -> 0; Miskito 3 -> 3 / 3 -> 1.
- **The Itza:**
  - Towns at turns 20 / 40 / 60: f6 5.2 / 6.7 / 7.6 -> 5.3 / 6.7 / 7.3; f10 4.3 / 4.5 / 4.4 -> 4.8 / 5.0 / 5.0.
  - List captures at f6: Belize 112 -> 97, Merida 125 -> 135, Campeche 103 -> 101.
  - List captures at f10 did not move: Belize 15 -> 13, Merida 24 -> 25.
  - Wars on England: 83 -> 95 / 3 -> 2.
- **The Miskito:**
  - List towns held at turn 60: 3.19 -> 3.83 / 3.16 -> 3.77 a campaign.
  - Captures: Veraguas 63 -> 161 / 28 -> 124; Portobelo 39 -> 61 / 24 -> 41; the Darien 48 -> 67 / 22 -> 39.
  - Towns taken from Tierra Firme: 149 -> 185 / 88 -> 131.
  - Wars declared on Tierra Firme: 1 -> 3 / 0 -> 0.
- **The spend:**
  - War lodge 2 built a campaign: Itza 0.18 -> 1.10 / 0.14 -> 1.61; Miskito 0.03 -> 1.06 / 0.23 -> 1.17.
  - The Itza's treasury at turn 30 is still about one turn of upkeep: f6 2,248 against 2,452.

**The Brethren at format 6 (18 -> 29), each lever off** (144 seeds, format 6, from the build as it stands):

| Variant | Brethren | England | Dutch | Itza | Miskito | Miskito Veraguas captures | Itza Belize / Merida captures |
|---|---|---|---|---|---|---|---|
| As built | 29 | 10 | 9 | 6 | 8 | 161 | 97 / 135 |
| `AMB_TARGET_PCT` 0 | 21 | 5 | 13 | 9 | 7 | 67 | 90 / 125 |
| `AMB_SPEND_PCT` 0 | 28 | 7 | 10 | 6 | 7 | 169 | 117 / 123 |
| Frontier march off | 30 | 12 | 11 | 4 | 9 | 176 | 110 / 133 |
| `AMB_TARGET_PCT` 50 (f6 / f10) | 21 / 32 | 4 / 2 | 10 / 1 | 1 / 7 | 9 / 1 | 68 / 35 | 113 / 13 (Belize) |
| Before | 18 | 9 | 7 | 4 | 5 | 63 | 112 / 125 |

The lever is the target bonus itself. The spend and the frontier march do not move the Brethren. The same bonus drives
the Miskito south: at 50 their Veraguas and Portobelo gains vanish. So it stays at 100, and the Brethren at 29 of 144 at
format 6 is accepted: their range by commit has been 18-38.

**Pins.** The AI's choices are in the state hash: West formats 6, 8 and 10 moved (all six seeds each); Rome did not.
Tests: `campaign_test` `_ai_ambition` checks the data in order, the trade treaty at formats 10 and 6, the knob off, the
bonus by position, the foe and the next region, the war tried first, the War lodge 2 from the reserve and the Canoe yard
2 across water. `_ai_kin` now runs with `AMB_TREATY` 0, so it tests the war rule alone.

**Open.**
- The Itza's north does not show at format 10: England's alliance with the Miskito keeps England's side above the
  Itza's war ratio. One way: leave kin trade partners out of a defender's side.
- Both tribes sit under their earlier spread of 4-9 eliminations in 72 at format 10 (Itza 1, Miskito 1.5 of 72).
- The Brethren at format 6 are higher (accepted, see above).
- The Miskito never declare war on Tierra Firme (its strength is above their war ratio). The towns they take from it
  come when Tierra Firme is the one at war with them.
- The Itza still almost never land.

### Veterancy and Retrain (as built, 2026-11-06)

The owner: "veterancy that helps give the units better accuracy and reload speeds, better use of shields and higher
chance of landing attacks ... Lower tendency to flee ... not break the units by making them crazy overpowered", and
"Would it make sense to have a way to upgrade the units from tier 1 to tier 2 once they are seasoned? This should cost a
little resources, but it would allow you to bring in tier 2 bonuses like poison and fire arrows without having to
disband and recreate units". Built as the plan of 2026-11-06 with the owner's decisions (three levels, the softened
refill, the enemy sees it) plus Retrain. The battle side: battle_sim.md "Veterancy in battle (as built, 2026-11-06)";
the marks: ui.md "Veterancy marks and Retrain (as built, 2026-11-06)"; the AI: docs/AI.md 74.

- **The setting** `settings.vet` (`CRules.vet_on`: version 10 and the key): `CState.new_campaign` writes 1 unless the
  creation option "Veterancy" says Off (then no key); `as_format` below 10 drops it. Absent reads as off, so older saves,
  the legacy formats (6, 8) and their pins play exactly as before. No `CState.VERSION` bump: the new keys are optional
  and change no existing meaning (an online campaign of an older build is refused by the rules hash anyway).
- **The unit entry** gains `xp` (experience), `xb` (battles) and `xk` (enemies killed), optional, read as 0, the `ak`
  pattern (`CRules.new_unit` writes none). The level is computed, never stored: `CState.vet_level` (`VET_XP` 250 / 600 /
  1,000: Blooded, Seasoned, Hardened; `CRules.VET_NAMES`). A Retrain ordered this turn is the entry's `rt` [tier-2 key,
  region, price] until the end of the turn.
- **The numbers after the tuning round (2026-11-06):** fighting 60 (planned 50), winning +30 (25), kills up to +45
  (40), the cap 160 (140), the levels at **250 / 600 / 1,000** XP (300 / 700 / 1,200); the rest as below. A player's
  winning core army in a model of the rules (`vetb/mc.py`: 80 % won, losses 15-55 % won / 50-75 % lost, refilled
  between battles): Seasoned in 98 % after 10 battles, Hardened in 24 % after 15, 66 % after 20, 95 % after 30 (the
  planned numbers: 29 % Seasoned at 10, 1 % Hardened at 25).
- **XP of a battle** (`CRules._vet_accrue`, in `apply_outcome` after the losses, for every unit of an army on either
  side; never at sea, never for a garrison): 60 for fighting (a reserve that never reached the field, the outcome row's
  `absent` from the sim result's `reserve`, gets nothing), +30 if its side won (not for a unit that routed off the field:
  routed men and none remaining) or +10 for a draw, + kills x 100 / its full size up to 45 (a fought battle's own
  `kills`; a formula or auto battle shares its side's kills, the other side's `killed`, by the unit's men), + its men
  lost % / 10 up to 10, +15 for the defenders of a settlement battle that held or the attackers of a battle with ships at
  the shore (a landing); halved when the enemy's strength (armies, plus the garrison of a settlement battle) was under a
  third of its side's (`VET_WEAK_DIV`); at most 160 (`VET_CAP`). `xb` + 1, `xk` + kills.
- **Bled white:** a unit left alive below 25 % of its full size (`VET_BLED_PCT`) after the battle drops a level (its XP
  set to the threshold of the level below).
- **The refill** (end of turn, replenishment): `xp = xp x (n + 3/4 a) / (n + a)` for n men left and a added (integers:
  `xp x (100 n + 75 a) / (100 (n + a))`, `vet_refill`), never below the threshold of the level it holds.
- **Merge, exchange, split, gifts, the end-of-turn auto-merge** move whole unit entries, so a unit's XP, battles and
  kills go with it (no rule needed; tested).
- **The strength term:** `CState.strength` counts a levelled unit `VET_STR_PCT` % more a level, so the formula, the shown
  odds and every AI decision that reads strength see veterans. Planned at 5; the refit set it at **4** (+4 / +8 / +12 %):
  `tests/campaign_battles.gd --only=fitvet` fought the West field mix at equal men with the attackers Hardened (48 seeds:
  attackers win 52.1 %, loss ratio 0.904, against 33.3 % fresh), the fit's new cell (`FIT_VET`) gave the formula 59.0 %
  at +15 % (6.9 points out) and 52.0 % at +12 %; every old cell unchanged; fit PASS.
- **The battle sim** gets the level as the scenario unit's `"vet"` (`CBattle._entry` / `_unit_extras`).
- **Events:** the battle event's `vet` [[faction, army id, unit key, nth of its type in its army, level, was], ...]
  (levels gained and lost), "retrained" {f, r, a, from, t, nth}. The turn report: "Roma: the 2nd Heavy Swords retrained
  as Principes."; the battle line adds "The 2nd Musketeers earned a star: now Seasoned." / "... were cut to pieces and
  are Blooded again."
- **Retrain** (order `{"t": "retrain", "army": id, "unit": k}`, `CRules.retrain_info` / `_retrain`): a unit of level 2+
  (`RETRAIN_LEVEL`), whose type is its roster line's tier-1 row, in an army of the faction standing on or next to one of
  its settlements (`recruit_region`), not in a battle, the settlement not besieged and its buildings allowing the line's
  tier-2 row (`needs`, `CData.UNIT_NEEDS`, a treaty line: the recruiting gates), costs the price difference between the
  rows plus 25 % of the tier-2 price (`RETRAIN_FEE_PCT`; a pirate haven's discount applies to both), paid at once. The
  army is mustering that turn (`mustering`: it cannot march). The recruit slot is not used (a Retrain trains no new men,
  and the slot is the town's capacity to raise companies; using it would make Retrain compete with recruits the player
  is short of already). At the end of the turn (`_finish_retrains`, after the recruits) the unit becomes the tier-2 row
  with its men (capped at the row's size), experience and level, and the special ammunition kind the town gives that row
  (`ammo_for`, as a recruit's `ak`); if by then its army is in a battle, left the settlement or the town changed hands,
  the order lapses and the price is paid back. A tier-2 unit has no Retrain ("no higher tier").
- **Tests** (`campaign_test --only=vet`, also in the full run): the setting, the levels, a won field battle's XP per
  unit (fought, won, routed off, kills capped, a reserve, men lost), the loser's, the battle event, a landing halved
  against a weak enemy, a draw shared by men, a held assault, the refill and its floor, end-of-turn replenishment,
  split / exchange / merge, the strength term, the scenario's `vet`; Retrain refused below Seasoned and without the
  building, its cost, refused without the money, paid, mustering, not twice, the slot unused, the march refused, the
  result at the end of the turn, the event and its report line, the battle's result line, a lapse paid back, veterancy
  off; the AI's Retrain at Average and none at Easy.

**The measure** (campaign_sim, 72 seeds x 60 turns per pack, before = HEAD, after = this build with the tuning round):

| | West f10 before | after | Rome f10 before | after |
|---|---|---|---|---|
| Battles a seed | 43.3 | 43.5 | 38.3 | 38.4 |
| Field battles a seed | 2.8 | 2.6 | 4.2 | 4.6 |
| Itza / Miskito eliminated by turn 60 | 5 / 1 of 72 | 4 / 1 of 72 | - | - |
| Brethren eliminated | 14 of 72 | 15 of 72 | - | - |
| Gauls / Macedon / Rome eliminated | - | - | 18 / 31 / 6 | 13 / 26 / 9 |
| Units at level 1 / 2 / 3, turn 30 | - | 0.9 / 0 / 0 % (17,361 units) | - | 2.6 / 0 / 0 % (14,397) |
| Units at level 1 / 2 / 3, turn 60 | - | 3.8 / 0 / 0 % (18,747) | - | 10.2 / 0.25 / 0 % (13,965) |
| Retrains a campaign | - | 0.03 (2, the Miskito) | - | 0.10 (7: Carthage 5, Greeks 2) |

(The first build, before the tuning round: Blooded at turn 60 2.9 % West, 8.8 % Rome, no retrain.) Every faction's
eliminations stay within the 95 % interval. Level 1 by faction at turn 60: West France 7.6 %, Miskito 5.0 %, Dutch
4.8 %, Tierra Firme 3.5 %, Itza 3.4 %, New Spain 3.2 %, England 0.2 %, Brethren 0; Rome Carthage 18.0 %, Greeks 11.3 %,
Rome 10.6 % (0.53 % Seasoned), Gauls 8.4 %, Iberians 7.2 %, Syracuse 4.4 % (1.93 % Seasoned), Macedon 1.5 %, Epirus 0.
Format 6: 72 of 72 seeds of each pack hash as before.

What blocks Retrain for the AI (every Seasoned unit at the end of a turn, unit-turns, 72 seeds a pack, `rt_why`):
West: no tier-2 row in its line 41, needs a building 14, not at a settlement 3, could 7; Rome: not at a settlement 636,
needs a building 487, no tier-2 row 293, could 63. Never the treasury. The real gate is reaching Seasoned at all (0.25 %
of Rome's units, none in the West); among those, an army in the field and the town's buildings. Not opened further
(one measure).

Known: the AI still levels far less than the plan's model expected (about 1 in 6 Blooded by turn 60; the West has 1 in
26, Rome 1 in 10). An AI unit fights 2-3 battles in 60 turns, and diagnosis (8 West seeds, instrumented): 28 % of its
battles are halved against a weak enemy, it averages 35 % men lost a battle, and it is refilled about three times a
battle from low numbers, so a unit with 10 battles held 130-260 XP. The player's core army, which fights far more and is
refilled between battles, reaches the levels as intended. Further levers (the weak-enemy half, the refill's 75 %) are
the owner's call. The pins: `campaign_sim --format=10` Rome and West move (every seed), and the pins played at format 10
and hashed as an older format move with them (`ROME_20` and its V8 / V7, the AI goldens as format 7); format 6 and the
pack state hash stay; format 8 measured: unchanged (Rome `3d28ceda ...`, West `1db1f379 ...`, the 2026-11-05 pins).

### The Rome specials' names (as built, 2026-11-07)

The owner: "Rome needs unique names for the special units that make a difference, like the stone throwers with explosives for Syracuse." The Rome pack gains the West's `UNIT_NAMES` (`campaign/data/rome.gd`: faction key -> unit row key -> [name, short, what sets them apart]; view only, no row, stat, key or tier changed, no `CState.VERSION`): the rows that are shared by several factions but carry a special ammunition kind, engine shot or beast of one of them (`AMMO_AVAIL`: fire arrows for the Greek League, Syracuse and Carthage at Range 2; fire javelins for the Iberians and Gauls; lead bullets for Carthage and the Greeks; heavy bolts for Rome and Syracuse at Workshop 1; the explosive stones for Syracuse at Workshop 2; elephants, war dogs) read as that faction's own: Syracuse's stone throwers are the Archimedean Engines ("Archimedes' onagers: with the Workshop raised their stones are packed with pitch and sulphur and burst on landing"), its bolt throwers the Dionysian Catapults, its archers the Sicilian Toxotai; the Greek League's the Scythian Toxotai, Achaean Slingers and Laconian Hounds; Carthage's the Libyan Bowmen, Punic Slingers and Libyan War Elephants; Epirus' Pyrrhus' Elephants and Molossian Hounds; the Iberians' Falarica Throwers; the Gauls' Gaesatae and War Hounds; Rome's Ballistae and Mastiffs (21 rows, the list old -> new in `/home/ggiordano/.cache/sc_look/names.md`). The name is the faction's, not the ammunition's, so a unit without the building level has it too and "- fire arrows" follows when it has the shot. Tier 2 and 3 rows that were already unique (Sacred Band, Silver Shields, Companions, Chaonian Guard, Agema, Numidian Horse, Balearic Slingers, Gastraphetes, the camels ...) are unchanged. Shown by `CData.unit_name` / `unit_short` (the recruit dialog, the army bar tip, the unit rows, the battle HUD card, reports) and the new `CData.unit_desc` (the unit page and the unit book: the faction's line first, the row's own text after); the unit book now shows its faction picker for the Rome pack and lists a faction's renamed rows. Tests: pack_test, campaign_test, hud_fit_test (the new names fit the chit and the dialog), menu_test.

### Weather on the campaign (as built, 2026-11-09)

The rules half of the owner's weather plan ("lets tackle the weather rules"); the battle side is battle_sim.md "Weather in
battle (as built, 2026-11-09)", the words to the player ui.md "The weather chip and plate (as built, 2026-11-09)".

- **Decided by the rules, not the view.** When a pending battle is created (`CRules`: the assault, the field battle, the
  siege's assault or sally, the attack on a town from the grid; `CFleet`: a sea battle) `CWeather.set_on(st, b)` draws one
  `CState.rand(st, 100)` and stores `b["weather"]`, a string in game/weather.gd's token form, from the turn's season and
  the pack (`CWeather.for_turn`, the integer port of the view's former `Weather.for_campaign`): two turns a year, the even
  turns summer, the odd winter (`CStorm.season`). Rome: summer clear, a quarter overcast; winter snow 25 %, fog 8 %,
  overcast 17 %, snow lying with no snowfall 50 % (overcast or clear). The West (no snow): the summer turns the wet season,
  the heavy storm 5 %, the storm 7 %, rain 28 %, an overcast sky over a wet field 18 %, drizzle 22 %, overcast 20 %; the
  winter turns the dry, clear with a quarter overcast. The same on two clients (the state's RNG, index order).
- **No VERSION bump.** The key is optional: a pending battle without it (an older save) is a clear day (`CWeather.of`).
  Only the current rules (state version 10) draw it; the legacy formats' play (6, 8: campaign_sim's pinned rows, kept
  exact) makes none and draws nothing, and `as_format(st, < 10)` drops the key.
- **The fought battle** gets it as the scenario's `"weather"` (`CBattle.build`, `CSeaBattle.build`); the view reads the
  battle's weather from the state (`campaign_screen` `fight` and the live co-op battle: `CWeather.of(b)`), so both peers
  see and fight the same weather. The tutorial's lesson battle is fought with the key removed (a clear day: it teaches
  the orders).
- **Auto-resolve: no weather term** (decision: the fought battle is where it bites). The formula (AI against AI, the shown
  odds, the sea's auto-resolve) has none. A human's Auto-resolve of a land battle runs the real battle sim from the same
  scenario (game/campaign/auto_resolve.gd, "as honest as a fought battle"), so it is fought in the weather too, as the
  battle card says; the sea's Auto-resolve is the formula, as its card says.
- **Pins.** The extra RNG draw moves the format 10 play: campaign_sim format 10 Rome and West (every seed), the AI goldens,
  pack_test ROME_20 (STATUS "Verification pins"); format 6 and 8 rows unchanged. The rules hash moves (online players
  reload between turns).
- Tests: campaign_test (`_battles`: the key on a version 10 battle, the same on a second resolve, in the scenario; the
  season mapping; an older battle with no key fought on a clear day; version 8 makes none), pack_test.

### The overland retreat (as built, 2026-11-09)

The owner: "If my army runs into a defeat or a draw on the Cartagena or Santa Cruz de Mompox, they fall back to Yaviza,
which there is no land bridge to walk there. This shouldn't happen. Loading three 12 stack armies into boats was struggle
enough, having a draw and they teleport to Yaviza is not a fun experience."

- **The bug.** The version 6 retreat (`CRules._retreat6`) searched the cells within 5 of the beaten army over land steps,
  but `block_mask` still blocked the 3 x 3 ring of the battle being applied (it is in `st["battles"]` until
  `apply_outcome` ends). A beaten defender stands on the battle's cell, and an attacker beside it often has no step out
  of the ring, so the search found nothing. With `far` (a field battle, a broken siege, the owner's field armies beaten
  at the walls) it then fell back to `_nearest_friendly`, a breadth-first search over the region links,
  `CData.adjacent`, which holds the sea lanes as well as the land routes, and put the army on that region's field cell:
  from Cartagena by the Portobelo lane to the Darien (Yaviza), to Port Royal or Bluefields, from Sicily to Bruttium. A
  draw counted as the defender's win (`apply_outcome`'s header: "a draw counts as 1"), so a drawn attacker did the
  same. Its region and cell were always written together (`CState.place`); the "one army, two positions" the owner saw
  on the map is the grid's South American land at the head of the Gulf of Uraba: the cells x 100, y 115-117 belong to
  Cartagena and Mompox but lie on the painted Darien shore beside Yaviza, and a retreat that takes the farthest cell
  within 5 could end there, its march shading then starting on the Mompox side.
- **The rule (state version 10; formats 6 and 8 keep the old one exactly).** `CRules._retreat10`:
  1. The cells searched are the march's land steps (`CGrid.step_cost`: one landmass, rivers only at crossings, no sea
     lane, no water step even for an amphibious army) through cells its side may enter (`block_mask`, the battle being
     applied excepted: `block_mask(st, f, skip_cell)`), within `RETREAT_R` 5 (Chebyshev) of where it stands; a
     destination is never across water: the straight line from the army to it crosses no sea cell (`_line_dry`,
     integer Bresenham; a bay or the Gulf of Uraba is not jumped). The choice as before: at least 2 from the battle, in
     no enemy zone, not a settlement; farthest from the battle, friendly land +40, toward where an attacker came from +20.
  2. With `far` and no such cell: the nearest friendly region it can walk to (`_nearest_friendly_overland`, a flood
     over the same land steps from its cell, the first friendly field cell met), never by a sea lane.
  3. Still none: **the sea retreat.** A fleet of its own faction beside it (`CFleet.near_fleet`, not in a battle) with
     room for all its units takes it aboard (the first in the fleets' order). The fleet is not marked as moved: it
     sails next turn as it would have; the army has moved.
  4. Still none: with `far` it **holds its ground** where it fought (moved, no points left this turn; the state has no
     morale or "shaken" mark, so that is all); without `far` (an assault's attackers, a relief beaten off, the old
     side's armies in a captured city) it is destroyed, as before.
  The AI's armies follow the same rule. Event retreat gains `how`: `land`, `far`, `fleet` (with `fleet`), `held`; the
  report says "A English army fell back to Cartagena.", "... re-embarked on its fleet off Cartagena: no ground to fall
  back on overland.", "... held its ground in Cartagena: nowhere to fall back overland." The peace rule
  (`_check_trespass6`: armies left in lands at peace go home, by the region links) is not a beaten army's retreat and is
  unchanged; its event is marked `how` `home` ("left lands at peace and went home to ...").
- **A draw moves nobody** (version 10 on the grid). Nothing in the design said a draw sends the attacker back; it was
  the formula's "a draw counts as 1". Now both sides of a drawn field battle, assault, sally or relief stay where they
  fought (a drawn sortie already left the besiegers in place). The battle's own result is unchanged (the defender holds
  a settlement; the events, regard and veterancy read the draw as before). The battle screen's line: "Neither side
  broke: both armies stay where they fought." The formula (AI against AI) never draws; a fought battle or a human's
  auto-resolve (the real sim) can.
- **The repair.** `CRules.fix_positions` at the start of `resolve_turn` (version 10 on the grid; no RNG, armies in
  index order): an army whose cell lies in another region than its `r` gets the cell's region (the cell is where it
  stands, what the map draws and where its marches start); afloat armies (a sea cell) keep the region they left. Event
  `position_fixed` {f, army, r, was}, in the chronicle: "A English army's position was corrected to Magdalena, where it
  stands (was Darien)." Every writer of the position goes through `CState.place`, so it finds nothing in play today (0
  army-turns in the measure before and after); it is a guard for older saves and needs no ordering against the rule.
- No VERSION bump (no key's meaning changes). The rules hash moves (online players reload between turns).
- **Measure** (campaign_sim `--format=10`, 72 seeds x 60 turns each pack; the probe's `rt` tallies in its `--json`
  line; ~/.cache/sc_retreat/measure.md). Retreats that changed landmass (the teleport): West 112 -> 0, Rome 185 -> 0
  (the before counts include the peace homecomings, tagged `home` after: 684 / 618). Destroyed with nowhere to go
  308 -> 24, 531 -> 9: the battle's own ring had shut most beaten armies in. So more armies live and fight again:
  battles a campaign 44.4 -> 64.4 (West), 40.4 -> 59.6 (Rome); eliminations within the intervals except the Brethren's
  14 -> 38 % (Macedon 47 -> 35 and Syracuse 22 -> 32 at the edge). Re-embarked 1 (West) / 0, held 14 / 58. No army's
  cell lay outside its region, before or after. Armies on a landmass where their side owns nothing and no own fleet is
  beside them (ordinary sieges and landings, not stranded retreats): 1299 -> 2895 army-turns (longest 44 -> 48) West,
  1072 -> 3263 (37 -> 32) Rome, up with the armies no longer destroyed.
- **Pins.** campaign_sim format 10 Rome and West (every seed), the AI goldens, pack_test ROME_20 (STATUS "Verification
  pins"); format 6 and 8 rows unchanged (all 24 seeds re-run).
- Tests: campaign_test `_overland_retreat` (`-- --only=retreat`): no land step from Cartagena to the Darien; the old
  fallback names Yaviza; beaten at Cartagena and at Mompox the army falls back over land near where it fought; a draw
  moves nobody; a beachhead with its fleet beside re-embarks, without one holds; the repair once with its chronicle line;
  Rome, beaten on Sicily with no friendly land there, stays on Sicily (the old fallback named Bruttium).
- Open: the owner's follow-up: embarking three full armies onto fleets is a struggle, an "embark all" or a drag of
  several armies onto a fleet is wanted. The grid's land at the head of the Gulf of Uraba stays walkable as a march.
### Lanes trade by agreement (as built, 2026-11-09)

The owner: "Trade lines should only show ships moving along them when trade is active between the owners of the
regions." Until now a port lane paid both ends' owners whenever they were not at war (docs/CAMPAIGN.md "Lane trade,
raids and blockades"; the war rule of 2026-10-23), so two nations merely at peace traded along it.

- **The rule** (`campaign/clanes.gd` `trades`, `idle`, `lane_state`): a port lane between ports of two different owners
  pays, and carries the merchant sails on the map, only while the owners have a trade agreement or an alliance (dip
  TRADE or ALLIED) or are on one team. At mere peace it pays neither end (an *idle* lane, `CLanes.idle`); at war nothing,
  as before (`CLanes.at_war`; a lane is at war or idle, never both). One owner at both ends pays the whole value as
  before. Blockades, sieges, raids (a raid on a lane that pays nothing cuts nothing, as on a lane at war), the exit lanes
  and the flota are unchanged; every income and view reader goes through `lane_state`, so nothing else computes a
  lane's payment. The AI's raid valuation (`cai_fleet._lane_gold`, `CLanes.raid_state`) values an idle lane as if its
  owners traded (a raider holds a lane to deny its trade, and an idle lane may trade again the turn they sign): valued
  by the payment, the idle Carrera de Indias at the start (New Spain and Tierra Firme begin at mere peace) took the
  English raiders' targets away from turn 1 and moved the West's pacing (docs/AI.md 77).
- **Unowned ends.** An independent's town (owner -1) is unowned: never paid, and it does not stop the owned end's half
  (as before). The West's tribes (the Itza, the Miskito) and the Brethren are factions, so their ports need the
  agreement like anyone's (the Brethren seldom sign one: the pirates make no proposals; they may take one).
- **Formats.** The rule reads existing keys and is gated on the format 10 diplomacy (`CLanes.by_agreement`: the trust
  arrays, `CDip.on`): formats 6 and 8 (and older), where a trade agreement exists too but the AI's diplomacy is the old
  one, keep trading at mere peace, exactly as before (their campaign_sim pins unchanged). No `CState.VERSION` bump.
- **What a treaty opens** (`CLanes.treaty_value(st, f, g)`: [gold to f, gold to g, lanes]): the halves of every port
  lane between f's ports and g's at their value now, a blockaded or besieged end's half not counted, raids not. The
  Diplomacy row of a faction shows it ("A trade agreement opens 3 sea lanes: +12 a turn to us, +11 to them."; trading:
  "3 sea lanes trade with them: +12 a turn."; at war: "3 sea lanes idle while at war (+12 a turn with a trade
  agreement)."), beside the agreement's own trade income (`TRADE_BASE` 80 + 15 a region of the smaller partner, cap 260,
  unchanged).
- **Telling the player.** A tap on an idle lane with a port of the player's: "No trade agreement with Spain: the Havana -
  Veracruz lane pays nothing. Offer trade on the Diplomacy page (an alliance trades too)."; a port's "Sea lanes" note
  names the owners it lacks an agreement with ("... pay this port 12 a turn of 36 (no trade agreement with France)");
  How to play's Diplomacy line: "A sea lane between your port and another nation's pays, and carries ships, only while
  you trade with that nation or are allied." The sails: overworld_view.md "Lane traders".
- **The AI** (docs/AI.md 77): it proposes a trade agreement where the lanes between its ports and a faction's at mere
  peace would bring it `LANE_TREATY_MIN` gold a turn, neighbours or not, and takes one its own lanes pay for below the
  trust floor (`LANE_TREATY_TRUST`) and without the strength test.
- **Measured** (campaign_sim `--format=10`, 72 seeds x 60 turns a pack, every faction Average; the counters in the
  `--json` line's `lane` field; `--lanes-at-peace` plays the old rule exactly): the income the rule takes is small, 1-17
  gold a turn a faction (under 1 % of income); trade agreements standing rise (Rome 9.0 / 6.6 / 5.8 -> 9.0 / 8.0 / 6.6
  at turns 20 / 40 / 60, West 10.1 / 9.4 / 8.9 -> 10.8 / 10.0 / 10.0); the lane-living factions keep their trade (lane
  gold a turn: the Dutch 42 -> 41, Carthage 48 -> 44, Syracuse 22 -> 22, the Brethren 6 -> 5); eliminations (Rome 2.0 ->
  1.7, West 0.3 -> 0.4) and battles (40.4 -> 38.0, 44.4 -> 43.6) within their intervals; the West's England (income
  2,798 -> 2,901, regions at 60 5.0 -> 5.1), New Spain (10.8 -> 11.1) and the Miskito (eliminated 0 -> 1 of 72) as
  before. Open: Rome's Iberians a little poorer (regions at 60 6.2 -> 4.7, the intervals overlap).
- **Pins.** The format 10 play moves (campaign_sim format 10 Rome and West every seed, the AI goldens, pack_test ROME_20 /
  _V8 / _V7: STATUS "Verification pins"); format 6 and 8 rows unchanged. The rules hash moves (online players reload
  between turns).
- Tests: campaign_test `_lanes_by_agreement` (`--only=lanes`: one owner, mere peace, a treaty, an alliance, war, an
  unowned end, format 8, the sails, the diplomacy text, the AI's proposal and answer, no draw where no lane joins).

### Auto-resolve, fast and shown (as built, 2026-11-11)

**The owner's decision.** "The auto resolve takes quite a long time to calculate, and the dice roll is cool, but feels and looks
inconsequential." Kept: the real battle sim behind a human's land auto-resolve ("it reflects the map, the forces and the weather;
as much as I like the dice roll, it can be too unfair once you have larger forces and it ignores weather"). Changed: it is shown
instead of dice, and its stepping is tuned. The AI-against-AI formula (`CBattle.formula`) is separate and unchanged; a human's sea
battle still resolves by the fleets' formula at once (no card, no die).

**Result unchanged (hard requirement).** Nothing under `sim/`, `campaign/` or `game/net/` moved. `tests/auto_resolve_probe.gd` runs
`AutoResolve` on 12 fixed pending battles (a Rome field, a Rome walls-2 siege, a West town siege walls 1, a West storm field, each at about 600,
2,000 and 4,000 men; the 4,000 ones run at the 50 % fast scale as before) on this tree and on a `git archive HEAD` copy: the outcome
dictionary, the winner and `CState.state_hash` after `CTurn.apply_battle` are identical in all 12 (tables in the session's
`~/.cache/sc_auto/before.md`, `after.md`).

**Speed.** The old path already ran the sim with no view (a bare Node with a `BattleSim`; no battle scene, layers, 3D, audio or telemetry),
so there was no view cost to remove: the wall time is the sim. Per tick (headless, probe): 1.0-2.4 ms at 550-1,800 men on a small map, 2.1-3.9 ms
at 2,000, 2.9-5.1 ms for the scaled 4,000s; the AI think 8-12 % of a tick; the card's readouts 0.005 ms; building the scenario and `setup` 0.03-1.1 s
once (siege maps the dearest). Wall time 5-6 s (about 540-600 men, field or storm) to 19-24 s (2,000-4,000 men in a town): before -> after within
the machine's noise (+-15 %), as it must be. What changed is the slicing: the budget a frame is `TARGET_FRAME_MS` 33 minus the frame's other
cost, clamped to 12-26 ms (was a fixed 24), so the sim fills the frame the card leaves and the UI stays near 30 frames a second on desktop and
web alike. An early-end rule (stop at the sim's `decided_tick`, not the end of the pursuit) would save the 600-tick pursuit, 9-15 % of the ticks
(none in a time-limit draw); it would change the result (the pursuit's kills and routs), so it is NOT built.

**The card** (`game/campaign/auto_card.gd`, `auto_ticker.gd`; view only, read from the running sim, nothing written back): the weather icon and
its title ("Fought in: Rain, muddy ground."; the tip has every rule), both sides' men alive over started draining live (a bar and "537 / 610" per
side, ours first, in the faction colours), the battle clock against the time limit ("Battle clock 5:52 of 15:00" and a bar), a ticker of real
events (at most one new line a second, the first at once, the most important since the last line, three lines on screen): "The gate is broken",
"A wall is breached", "A tower falls", "Their 2nd Cretan Archers rout", "Our Musketeers are wiped out", "Their guns fall silent", "Our horse is
broken", "Their line is below half strength / nearly gone". Events are read once a time slice from the sim's own state (unit states, gate states, the
destruction events ring, men alive), so a unit that routs and rallies inside one slice is not reported. The result card opens with a gold cause line
from the same events ("Won: their line broke after the gate fell.", "Lost: our army was cut down.", "Drawn: the clock ran out with neither side
broken."), kept on the card's snapshot, never in the outcome (the outcome and what is uploaded are unchanged). The die is gone from the auto-resolve
(`die_roll.gd` and its test stay; nothing uses it).
**Fight it myself** is the dialog's own button (the bar that never scrolls; at 844 x 390 a button in the card fell below the fold). Allowed by the
rules: the auto-resolve has applied and uploaded nothing until it ends, and online the same seat re-claims the battle as "fight" (the server lets
the holder change the mode); the resolver is dropped and `fight()` opens the battle. Co-op: nothing about who runs the battle or what is uploaded changed.
**Tests**: `tests/battle_screen_test.gd` (the card shown, no die, the men bars drained, the clock moved, a ticker line, the button, the result's cause),
`campaign_input_test` (`_s_auto_wait` / `_s_auto_check`), `tests/auto_card_shots.gd` (windowed: both sizes on screen, Fight it myself drops the run and
the battle opens still pending). Open: the scenario build is one synchronous hitch (up to about 1 s on a siege) before the card appears; a cause names
the gate or the wall only when it fell before the first rout; no "horse breaks their left" line (no flank readout); the ticker misses events inside one
slice; no device check; a sea battle's card.

### Auto-resolve stops when the battle is decided (as built, 2026-11-12)

**The owner's decision.** The auto-resolve was still slow (the wait is the sim: 5-6 s at 600 men, 17-24 s at 2,000-4,000);
he approved that it may stop when the battle is decided. Only `game/campaign/auto_resolve.gd` changed (the campaign's
Auto-resolve of a land battle with a human in it) and one telemetry line in `campaign_screen.gd`; nothing under `sim/`,
`campaign/` or `game/net/`, so the rules hash, the AI-only formula (`CBattle.formula`), every campaign harness and every
pin are unchanged (the campaign AI and the harnesses resolve by the formula and never run this node;
`tests/campaign_solo.gd` runs its own sim loop to the end).

**Measured first** (`tests/auto_decide_probe.gd`, `tools/auto_decide.py`): 52 pending battles run to the sim's end with
the state sampled every sim second: 40 varied (Rome and West; field battles, walls 1 and 2, a West town and a West fort;
about 430 to 4,200 men at 35-235 % of full units; sides even, 100:75, 75:100, 100:55, 60:100, and 15 close fights;
horse-heavy, mixed and foot-only armies; clear, rain and storm) and, held out, `tests/auto_resolve_probe.gd`'s 12. The
battles turn late and fast: a side's unbroken men fall from parity to nothing within a minute or two, so a test strict
enough never to call the wrong winner fires only a little before the sim's own decision. Candidates (winner flips
against the full run):
- the sim's own decision (`winner` set: a side with no unbroken unit), stopping before the pursuit (up to 60 s):
  0 flips by definition, 8.6 % of a battle's wall time saved on average over the 52;
- the beaten side's unbroken men at most R % of the other's: on the 40, 0 flips only at R 25-40; at R 50 a field
  battle came back (e01: 172 unbroken against 387, its routers rallied and it won) and a siege stalled into a
  time-out draw (c03: the attackers held 3.6 times the defenders' unbroken men for 100 s and never took the town);
- with the men alive too at most A % of the other side's: the rally no longer fires (its routers count); with the
  beaten side also at most 75 % of its own starting men: an uneven battle (100:55) is no longer "decided" by the
  numbers at tick 100 before a blow (it was, twice, without it);
- R 50 A 50 for 10 s, the best on the 40 (0 flips), flipped one of the held-out 12 (`west_storm_3`, 3,668 men in a
  storm: called at 11:53, the beaten side held to the 15:00 time limit and drew);
- a stall test (both sides' losses under T % in W s: predict a time-out draw) fired in 5-21 battles that went on to a
  decision for every W 60-180 s and T 1-3 %: not used.

**The decided test** (`AutoResolve.decide()`, after every sim step): (a) the sim's own decision; or (b), checked every
sim second, a side's men in unbroken units (ready, not withdrawing, no fixed pieces; heroes and dog packs left out) at
most `DECIDE_READY_PCT` 40 % of the other side's, its men alive at most `DECIDE_ALIVE_PCT` 40 % of the other side's and
at most `DECIDE_OWN_PCT` 75 % of its own at the start, for `DECIDE_SECS` 10 s running, and not in the last
`DECIDE_LAST` 300 s before the time limit. In a settlement battle only the attackers can be called beaten by (b) (a
town falls by the sim's own rules: the plaza, the walls); no early stop while a West fort holds out after its town
fell (its storm decides the result's `fort`); a draw ends by itself. On the 52: 0 flips, and R 50 or A 50 alone also 0
(both at 50 flip the held-out storm); 44 stopped early (38 at the sim's decision, 6 by (b)), 8 ran to the end (6
time-out draws, 2 West towns whose fort held out after the town fell). Two runs of the same battle stop at the same
tick with the same outcome.

**The completion** (`AutoResolve.complete()`): the sim's result at the stop, the winner set, and each beaten unit's
men alive then given the share of killed / routed off / withdrawn that the rest of the battle gave them on average in
the 52 (per unit, integer %), by how the run stopped, what the unit was doing and whether the winners have horse
(mounted men at least 15 % of their men alive, as `CRules.ROUT_HORSE_SHARE`):

| stop | beaten unit | no horse: killed / routed off / withdrawn | horse |
|---|---|---|---|
| sim's decision | routing | 14 / 21 / 0 | 46 / 13 / 0 |
| sim's decision | leaving (withdrawing) | 5 / 0 / 39 | 16 / 5 / 51 |
| beaten (b) | routing | 30 / 6 / 0 | the same (one unit in the fit) |
| beaten (b) | still fighting | 28 / 0 / 34 | 39 / 0 / 34 |

On a (b) stop the winners lose `DONE_WIN_KILLED` 38 % of the beaten side's men still fighting, spread over their
unbroken units by men alive (the fit: 577 per 1,488); after the sim's decision they lose nothing more. The outcome's
`ticks` is the stop + 600 (the sim's pursuit), so rule (d) of the rout rules (an early withdrawal: under 10 % lost
within 3,000 ticks) reads the battle as the full run did: the same in all 44. A pure function of the sim at the stop,
itself a pure function of the battle's inputs. Online nothing in the path changed: the claiming client runs it and
uploads the outcome, the others apply it with `CTurn.apply_battle` (a client of an older build runs to the end; both
are valid outcomes).

**Full run against early stop** (the 44 stopped; men lost as the campaign counts them, killed + 30 % of the routed):
the winners' losses differ by -0.6 % of their men on average (mean absolute 1.4 %, worst -22.4 and +6.7), the
losers' by -1.6 % (mean absolute 4.8 %, worst -28.4 and +17.2); totals: winners 14,672 -> 14,578, losers 20,055 ->
19,903. The worst cases: a (b) stop long before the end (c09: stopped at 3:02 of a battle that went to 11:12, the
winners lost 355 in the full run, 225 early) and a routed army the pursuit wiped out whole (c06: 462 of 462, 331 early).

**Wall time.** The sim's time saved on the 52 (the probe's wall clock at the stop against the end): 8.6 % in all,
11.1 % a battle on average, median 8.2 %, up to 59 %; nothing for time-out draws. `tests/auto_resolve_probe.gd`'s 12 (before:
a `git archive` of 29e04b4; the four runs side by side on a shared machine under load, so the timings are rough), with
`--frame=6` (each frame 6 ms of other work and a 60 Hz vsync wait, as the card's frame in the game): 309 s -> 256 s in
all, 17 % less (about 600 men 13.4 -> 10.8 s a battle, about 2,000 32.4 -> 26.9 s, about 4,000 31.5 -> 26.2 s; the
4,000s run at half unit size); headless with no frame (the sim alone) 63,354 -> 57,073 ticks (10 % fewer) and
186 -> 181 s, inside the machine's noise. Winners the same in all 12 (two time-out draws ran to the end); the
outcomes are the same whether the run is sliced by `--frame` or not.

**The stepping** (cheap wins, no change to the result): the frame budget `TARGET_FRAME_MS` 33 -> 50 and
`SLICE_MAX_MS` 26 -> 44, so the sim fills about 88 % of a frame instead of about 79 % (the card redraws about 20
times a second, enough for bars and a clock; the ticker shows a line a second at most anyway). Looked at and left:
the card's readout and the ticker's scan (about 0.005 ms a frame); the AI think (the sim's own cost); the scenario
built twice above `FAST_ABOVE` (the first only counts the men: 0.1-0.7 s in all, a hitch before the card, not the
wait); the campaign map drawn behind the dialog (not measurable headless; no device numbers).

**Telemetry**: the `campaign_battle` auto event gains `stop` ("decided", "beaten", or "" ran to the end) and
`stop_tick`. **Open**: the completion's thin cells (one (b) stop routing unit with horse; a siege's defenders take the
winners' 38 % on a (b) stop although walls shelter them); a (b) stop long before the end can be off by a quarter of
an army's losses in one battle (not on average); time-out draws (6 of the 52, the longest runs) still run to 15:00; no
device check.

### The grid meets the painted map (as built, 2026-11-12)

The owner: a fleet standing on painted land east of Maracaibo's narrows (and another over the shore north of the town), and land at the head of
the Gulf of Uraba (cells x 100, y 115-117) that the grid gave to Cartagena / Mompox while the painting has the gulf's water and the Darien shore
there, so a retreat landed armies on it. Cause: `tools/campaign_grid.gd` took a cell as land when 2 of its 9 samples lay on a landmass polygon
(22 %), a different test from the picture (the triangulated land meshes the view draws) and from where a marker stands (the cell centre): a coast
cell was land with the painted water at its centre, a lake a few cells across, a narrows a cell wide and a gulf's head vanished or were bridged.
The audit (`tools/grid_audit.gd`, `tools/grid_audit_run.gd`; `godot --headless --script res://tools/grid_audit_run.gd -- --pack=west|rome`)
rasterises the painted land at 2 map px and compares it with the grid at every cell's centre.

**The rule now.** The painting is the truth: a cell is land when the painted map is land at its centre (islands the polygons leave out, the
decoration islands, are painted land too: unclaimed, impassable). The 3 x 3 samples only choose the landmass and the region, so the region
borders did not move (the audit finds 0 land cells of the West more than a cell from their region's painted territory; Rome's 64 are the corridors
below). Exceptions, all recorded in the grid data as `HELD` (cells where the grid differs from the painted centre on purpose): the cell holding a
settlement (the baked town plans are laid round it; no SITE moved), every cell a road runs through (a road is on dry ground), the cells beside
an authored river crossing (one; two for the Mississippi's four ferries), the shortest 4-connected chain that rejoins a region split in two
(`_reconnect`: Coro's peninsula, the Mississippi's bird's foot), the Rome corridors between land routes (Venetia - Illyria 35 cells, Numidia -
Mauretania 37: they cross painted water and stay, ROUTES asks for them; since 2026-11-13 the map draws them as ferry crossings, overworld_view.md "Ferry crossings", the cells stay ordinary land in the rules), slivers (a land component under 4 cells is now unclaimed land, was sea).
Ports: the port cell is a coast cell beside the open sea when the region has one (a gulf the painted coast turns into a lake no longer gets a
port with no sea to sail: New Orleans, Aetolia, Achaea); the camp is chosen by steps over the region's own cells (a penalty past 3 steps, so a raider at it can be attacked from the town in a turn).
Regenerate: `godot --headless --script res://tools/campaign_grid.gd [-- --pack=west]` (`--check` compares; `--dump=x0,y0,x1,y1` prints cells).

**Numbers (centre mismatches, before -> after; hard = a cell at least 50 % the other class).** West 375 -> 38 (hard 297 -> 32), Rome 305 ->
67 (hard 264 -> 64); the rest are `HELD`. Ports and lanes: no port lost its sea, no lane lost its route (West 43 lanes, Rome 14, all
valid before and after); ports that moved are listed in the pass's summary (West: Tampico, Campeche, Maracaibo, Coro, New Orleans; Rome: Etruria,
Bruttium, Massalia, Aetolia, Numidia; harbours and docks of 15 more shifted by a cell), lane routes changed in 20 of 43 (West) and 10 of 14 (Rome),
the mean West lane 36.6 -> 36.2 cells, Rome 27 -> 23.2. The decoration islands now block ships. Maracaibo: the lake is sea but
not open sea, the narrows' mouth is open sea, the town's cell is held as land (the narrows are narrower than a cell), the cells east are land as
painted. Uraba: the head of the gulf is sea at x 100, y 115, and the thin tip of Cartagena's painted land at y 116-117 is unclaimed land.

**Running campaigns (the repair).** `CRules.fix_positions` (start of `resolve_turn`, format 10, no RNG, no state key, no VERSION bump) first runs
`_fix_grid_classes`: a fleet on a cell that is not open sea (land, a lake, a cell that became unclaimed) moves to the nearest open-sea cell (squared
distance, ties by cell index); a docked fleet off its dock cell goes to the dock; a stored voyage to a cell the fleet could not sail to (not open sea,
and no landing flag with a land cell) is dropped (and any voyage of a fleet that was moved); an army on a cell that is not passable and not coastal
water (an amphibious army on a wet cell is afloat, as before) moves to the nearest land cell of its own region, failing that the nearest land, with its
`r` set and its stored march dropped; a stored march to a cell that is not land is dropped. Chronicle: `fleet_fixed` ("The 2nd Fleet's position was
corrected to the waters off Maracaibo", " (its voyage was dropped)"), `position_fixed` (armies, as before), `march_dropped`. On a campaign on the
current grid it does nothing (tested: three turns, no line). A campaign saved or online under the old grid keeps playing: the grid is static data
under `campaign/data/`, not in the state, so the state's meaning and `CState.VERSION` are unchanged; the new build repairs on its next turn, the same
way on every client. An online campaign's clients must all run the new build: the rules hash (SHA-1 of `campaign/` and `campaign/data/` and `sim/`)
changes, the server shows the mismatch as a warning and the determinism check would report an old client's divergence at the first turn; nothing on the
server changes (it never runs rules; it stores states and compares the clients' hashes).

**Pins.** Every campaign pin moved (STATUS "Pins before the grid met the painted map (2026-11-12)" in the archive): campaign_sim 6 x 60 formats 6, 8
and 10 both packs, `ROME_20` and its V7 / V8, the AI goldens. Pacing, format 10, 24 x 60, both packs, before -> after: Rome eliminations a campaign 1.79 -> 2.00 and battles 58.4 -> 60.4, West eliminations 0.17 -> 0.42 (4 -> 10 over the 24) and battles 67.0 -> 60.9: the pacing moves a little on the West (a thinner coast, the islands as barriers), not on Rome; the turn time is within the noise of a loaded machine.

Tests: `campaign_test` (`--only=grid`: the audit's mismatches are exactly `HELD`, `HELD` stays short, every port has open sea beside it, every lane runs
over open sea, Maracaibo's lake and Uraba as painted, the repair of a fleet on land / on a lake, a voyage to land, an army on open sea and on unclaimed
land, a march to the sea, deterministic, nothing repaired on a healthy campaign, and the new pins), `pack_test`, `sea_lanes_test`.
Open: the owner's fleet "1" in the Maracaibo screenshot (a yellow halo on dry ground 2 cells east of the narrows) is not reproduced: no grid-sea cell
lay on painted land within 10 cells of the town, and fleets and armies are drawn at their cell's centre (`tests/grid_anchor_probe.gd`: 963 coastal sea
cells, 0 drawn off their centre); fleets in a port in the miniatures style are drawn at the town plan's water spot (a view value from the baked coast
field, not the grid), where the "24" sat over the shore: not changed; the Venetia - Illyria and Numidia - Mauretania corridors cross painted water; an
army put on a coastal sea cell by an old grid stays afloat (the state cannot tell it from a canoe army).

### Rout losses, shattered armies, landless armies (as built, 2026-11-12)

The owner: "Once an army is sufficiently depleted, in Rome there is an animation that shows the commander being killed
and the army is removed, even if there are a handful of units left, but they died on enemy territory. I'm not sure
exactly how this is calculated in Rome, but it should be something we add, so you aren't constantly chasing down
enemies that just retreat right at the beginning of a battle." and "Armies need to attrit if they no longer have any
territory, then when they are gone it should announce that the army was eliminated".

- **Why.** The overland retreat (2026-11-09) stopped the battle's own ring from destroying 4-7 beaten armies a
  campaign; beaten armies lived and fought again: battles a campaign rose about 45 % and the Brethren's eliminations
  14 -> 38 %. The measure before this pass (`campaign_sim --format=10` 72 x 60, both packs; ~/.cache/sc_rout/before.md)
  found 19-24 chases a campaign (the same army beaten by the same enemy within 3 turns), many of them remnant armies
  of one-man units the formula's integer losses never kill (a 4-man army beaten 12 turns running).
- **The rules (state version 10 on the grid: `CRules.rout_on`; formats 6 and 8 keep their code and pins exactly).**
  All in `campaign/crules.gd` ("rout losses, shattered armies, landless armies"); apply_outcome sends every beaten
  army that would fall back through `_beaten10` (the retreat search split into `_retreat_plan10` / `_retreat_go10`,
  the 2026-11-09 rule unchanged).
  - (a) **Rout losses.** A beaten army that falls back loses `ROUT_BASE_PCT` 10 % of each unit's surviving men in the
    pursuit, + `ROUT_HORSE_PCT` 5 when the winners have horse (cavalry at least `ROUT_HORSE_SHARE` 15 % of their men),
    + `ROUT_FAR_PCT` 5 on the far fallback or holding its ground (no cell within reach), + `ROUT_EARLY_PCT` 10 after an
    early withdrawal (d). A unit left under `ROUT_KEEP_PCT` 10 % of its full size or under `ROUT_KEEP_MEN` 5 men
    disbands. Veterancy's bled-white rule applies as written: a unit the rout takes below a quarter of its full size
    drops a level (its row in the battle event's `vet`). Reinforcements that stay, armies inside the walls and a drawn
    battle take none.
  - (b) **Shattered.** After the battle and the rout, an army under `SHATTER_PCT` 25 % of the men it started the
    battle with, or under `SHATTER_MEN` 60 men, that stands in land not its own nor a friendly faction's
    (`CState.friendly`: a team-mate, an ally) with no friendly region's cell within its retreat reach (the retreat's
    own flood: land steps through cells its side may enter, within `RETREAT_R` 5) is destroyed instead of falling back.
    An army that re-embarks on its own fleet escapes. As before, an army with no cell and no far fallback (an
    assault's attackers, a relief beaten off) is destroyed, and one the rout leaves with no unit too.
  - (c) **One retreat a turn.** A retreat stamps the army `fell` = the turn; beaten in a battle of the same turn (the
    battle's `turn` equals the stamp) it cannot fall back and is destroyed. The turn is the one the player sees: a
    battle the player fights in the battles phase after the turn's resolution and the moves the player then orders
    are the same turn, so an enemy beaten in the field and caught again before the next turn's end is destroyed.
    Stamps older than the turn are dropped at the start of `resolve_turn` (`clear_fell`).
  - (d) **Early withdrawal.** A fought battle (or a player's auto-resolve; the formula never) whose loser lost under
    `EARLY_LOSS_PCT` 10 % of its men (killed and the routed who do not return) and that was over within `EARLY_TICKS`
    3,000 ticks (5 minutes of the 15-minute limit), or that the player left (`forfeit`), is an early withdrawal: its
    rout takes the extra 10 %, and it counts as the army's retreat for the turn (c). The battle event carries `early`.
    The battle AI learns the cost through the campaign: a side whose armies fell back once this turn already (half its
    men or more) is told to stand (`CBattle._ai_profiles`, the scenario's `ai_stand`; the sim's `BattleAI._army_think`
    skips both withdrawal tests for it), since withdrawing no longer saves it; the campaign knob `NO_RETREAT_STAND`
    (Easy 0: it withdraws as before; docs/AI.md 81). Withdrawing early still saves an army that is not in that case
    (it keeps about 70 % of its men), so nothing else changes.
  - (e) **Landless armies.** A faction with no region is not eliminated while it has armies on the map
    (`check_eliminations`; the pirates' ships keep them alive as before). At the end of every turn each of its armies
    not in a battle loses `LANDLESS_PCT` 20 % of each unit's men (at least one), `LANDLESS_HOSTILE_PCT` 25 % in the land
    of an enemy at war, an independent's or afloat; units under the keep line disband; no refill in friendly land; it
    has nothing to recruit with. Retaking a town stops it. When its last army is gone (and, for a pirate faction, its
    last ship) it is eliminated (`eliminated` with `how` `melted` when the last army melted away that turn). The AI
    sends a landless faction's free armies to storm the nearest town it is at war with (`CAI._landless6`, knob
    `LANDLESS_MARCH`).
- **Events.** `shattered` {f, r, army, men, men0, why `floor` | `twice` | `rout`, by, x, y, gen (it had a general),
  hero (his name)}; `destroyed` gains men0, why `nowhere`, by, gen, hero; `retreat` gains `rout` (men) and `disb`
  (units); `attrition` {f, army, r, men, left}; `melted` {f, army, r, men, gen, hero}; `battle` gains `early`, `rout`
  (the loser's men lost in the pursuit) and `shattered` (armies destroyed); `eliminated` gains `how` `melted`.
  `shattered` and `melted` are chronicle kinds (others' are shown where the viewer's sight allows, as every chronicle
  row). Lines: "A English army was destroyed at Cartagena de Indias by Tierra Firme: routed far from friendly ground,
  132 of 720 men left; its general slain.", "... caught again after falling back once this turn", "A Roman army fell
  back to Campania. It lost 48 men in the rout.", "Rome's last army has melted away: Rome is eliminated.", "A Pirate
  army lost 40 men with no land left to hold (310 left): retake a town to stop it." The commander is the army's
  general (its general unit, unnamed in the state); a hero riding with it follows the character rules as before
  (`CChars.sweep`: the nearest city of his side, wounded, or taken), and names the army's line ("The army of ...").
- **State.** One optional army key, `fell` (absent: it has not fallen back this turn); the new event keys above; no
  `CState.VERSION` bump (absent means the old meaning; `as_format` below 10 drops `fell`). The rules hash moves.
- **Measure** (`campaign_sim --format=10`, 72 seeds x 60 turns each pack; ~/.cache/sc_rout/after.md; before -> after):
  battles a campaign West 59.9 -> 45.1, Rome 56.7 -> 43.4 (before the overland retreat 44.4 / 40.4, on the grid of
  that day); chases a campaign 19.3 -> 3.7 (-81 %) and 23.7 -> 6.6 (-72 %); beaten armies shattered 3.9 and 8.1 a
  campaign (the old ring destroyed 4.3 and 7.4); men lost in the rout 142 / 188 a campaign; eliminations within the
  intervals of the level before the overland retreat: the Brethren 32 -> 14 % (14 before), Iberians 6 -> 22 % (17),
  Rome 19 -> 11 % (17); landless factions other than the pirates linger at most 3 turns (Rome), 2 (West). A floor of
  30 % was tried: within noise (West battles 47.4, Rome 44.0), kept 25.
- **AI** (docs/AI.md 81): `NO_RETREAT_STAND` 0 / 1 / 1, `LANDLESS_MARCH` 1 / 1 / 1.
- **View.** The battle card warns before a battle ("No retreat: your army fell back once this turn; beaten again, it is
  destroyed.", "Far from friendly ground: beaten badly (under 25% of its men left), your army is shattered, not
  withdrawn."); the result card has the rout line and a fallen card (game/campaign/fallen_card.gd) for each army of the
  battle destroyed after it; the turn summary shows up to three fallen cards (ours lost, the enemy's we destroyed);
  docs/design/ui.md "The fallen card".
- Tests: campaign_test `_rout_rules` (`-- --only=rout`), battle_screen_test (the rout line and the fallen card),
  pack_test (a pirate faction with no ship lives while it has armies).
- Open: the formula (AI against AI) never withdraws, so (d) acts only in a player's battles; the animation of the
  commander's fall is a hook only (`FallenCard.ANIMATION`); the battle AI does not weigh shattering when it decides to
  withdraw (it withdraws early, which saves the army from the floor); an army aboard a fleet of a landless faction does
  not attrit (it does not keep the faction alive either).

## 12. Future themes: the horde (design note, 2026-11-15, not started)

A direction for the expansion after the Caribbean game, kept here so current work can be checked against it. Nothing
is scheduled. The owner, 2026-11-15: "I really wanted the rts mechanics to be in place before we tried to frame a game
like this around it"; the battle and campaign mechanics come first and this is framed on top of them.

**The idea (the owner's).** An alien horde arrives on Earth "after a few hundred thousand years to find humanity in this
age": the game's Caribbean and Americas of the 1650s. It is a land the aliens knew or conquered before. The setup is an
infiltration before open conflict, and the politics of rival, corrupt factions having to put their differences aside and
use their specialties to survive. Human rosters may get "a bit fantasy" to stay fun, but grounded in reality is the
ideal. At first the horde is AI-controlled in a story line. Later, playing as the aliens: grow and expand in secret,
take over quietly, and make themselves known once they have the biomass.

**Inspiration, and its limit.** B.V. Larson's *Mech 1: The Parent* (the Imperium series) and the wider family of horde
enemies: a colony under a hidden infestation, one parent spawning castes from what it consumes. Ideas only: the names,
characters and creatures of any such work are their authors' and are not used.

**Mechanics (agreed as a direction).**
- A faction that grows by eating: no towns or economy in the usual sense, a nest whose output scales with the biomass
  it has consumed.
- Castes instead of a roster: what the nest produces depends on its maturity and its need.
- A hidden early phase: the threat is cheapest to kill before anyone agrees it exists.
- Rival human factions that must choose between fighting each other and facing it.

**Three acts (sketch).**
1. Infiltration. The nest is hidden under the fog. Signs reach the players: stock missing, a patrol that does not come
   back, a village gone quiet. Finding it is scouting; meanwhile the factions still raid each other, and each blames
   the other.
2. Outbreak. The nest count grows. The open war begins when biomass and suspicion say so, not on a scripted date, so
   play decides when (for the AI horde and for a player horde alike).
3. The war for survival. Truces, shared sight, each faction's specialty counted on by the others.

**Proposals (the main session's, not yet the owner's decisions).**
- "A land they knew" as "before people": a few hundred thousand years predates anyone in the Americas, so they return
  to a world they seeded when it held only great beasts, with castes built to hunt those; walls, guns and ships are
  their surprise. The Yucatan's ring of sinkholes is on our map and is a grounded nest site.
- Battles feed it: the dead left on a field are eaten, so a costly win strengthens the enemy. The players' answers are
  to hold the field, burn it, evacuate or deny.
- Build the horde on real rules, not story cheats: if the AI horde grows by the same biomass rules a player would use,
  the playable version is a new seat on existing rules.
- Playable aliens against AI humans only (alone, or two players as two broods): in co-op both clients hold the whole
  campaign state, so secrecy between human players cannot be enforced.
- The human side stays historical; the fun is real specialists in new jobs: war dogs smell out infiltrators, the
  buccaneers' long guns pick off the command caste, grenadiers go into the tunnels, whalers' harpoons bring down the
  big beasts, native scouts know the country and its old stories.

**The third side: the lizardmen (the owner's, 2026-11-15).** "For a balanced third for the alien scenario, when the
aliens show themselves, i want an underground lizardmen to emerge. They are much older than humanity but have remained
hidden from them on purpose. They come to fight the horde and bring context to what they are. They should have ancient
knowledge of the last time they were here." So: a people far older than humanity, living underground and hidden from
it by choice; they emerge at the reveal, they fight the horde, and they are how the players learn what the horde is
and what happened the last time.

Proposals on the third side (the main session's, not yet the owner's decisions):
- A triangle of kinds, so the three are balanced by being different: the horde is mass (endless, cheap, grows by
  eating); the lizardmen are few, old and strong, cannot replace their losses, and know the enemy (its castes' weak
  points, where nests lie, what its signs mean); the humans are numbers that can be raised again, with guns, walls
  and ships.
- Why they hid: the last time taught them that a crowded surface is what the horde comes to harvest. They survived by
  going under; humanity's growth is what brought the horde back. That gives them a grievance as well as an alliance.
- They bring knowledge, not victory: what they know is a few hundred thousand years old and the horde has changed, so
  some of their counters fail and the players still have to find out. Their help has a price and their own aim (a
  region burned, a town left as bait).
- Signs of them in the first act, so the emergence is not a rescue from nowhere and the hidden phase has a second
  mystery: the factions may take their signs for the threat and strike the wrong enemy first.
- The door to them is the native factions: the feathered serpent of the Itza's own stories, and the same sinkholes;
  the Europeans' first word for them is devils. The embassy to them is a faction specialty.
- Grounded kit: stone, bronze, poison, fire and trained beasts, no ray guns; their edge is their bodies and what they
  know. Cold blood as a real rule on the weather the game already has (slow in cold, rain and night).
- In the playable-horde game they are the hunter the hidden nest fears before the reveal: the one opponent that knows
  what to look for. Later a third seat of their own.

**Agreed (the owner, 2026-11-15).** "I like your proposals." The proposals above, on the horde and on the third side,
stand as the agreed direction (still a direction, nothing scheduled). And a rule to hold every later piece of this
against: the players unravel the story; it is not handed over. The owner: "the arrival of the ancients would dissrupt
the player discovery, so i would like to keep it so the humans need to unravel the story, it isnt just handed over.
That is a good critique and i want to keep it in our mind". So whatever the lizardmen know reaches the players in
pieces they have to earn and test (partial, out of date, at a price), never as a briefing; a design that lets the
ancients explain the horde on arrival fails this rule.

**What today's mechanics already give it, and what to keep in mind while building them.**
- Formed lines (battle_sim.md "Formed lines"): a line's order is its protection, and a horde is the enemy that only
  piles on. The swarm rule (built, off: it beats a pike front head-on) is the horde's core combat rule; its redesign
  ("strike only with no friend between the man and the wall") should serve a faction that fights only that way.
- Armour against missiles: arrows do little to armour, muskets beat it; armoured castes that need guns or cannon are
  the same rule.
- Walls with teeth, sieges and starving ("Walls with teeth"): a colony holding a palisade, and a horde that starves a
  town by eating its hinterland.
- Fog and scouting: the hidden phase rests on them ("play, not the unit, decides").
- Co-op: two players as rival colonial powers who must stop raiding each other.
- Not in the engine today: a faction with no towns, an economy that is not gold, units that do not rout the way men do
  (a command caste to kill instead), burrowing past walls, fear on the human side.

## 13. The Brethren: sack or hold, crews in a haven, France at war with Spain (as built, 2026-11-16)

The owner's playtest: "the brethren don't work well at the moment. They raid a city, but can't hold it. It costs them a bunch of units in battle. And then France takes the island. You start with a marque with France so you are forced to go elsewhere but there is no income to build even a raiding army." The audit (`~/.cache/sc_aud/brethren.md`) found the `auto` sack policy sacked every port from turn 1 (the Brethren start with 2 regions = `PIRATE_HOLD`), an army aboard ship never replenished, the marque's +50 % was inert (France at peace with everyone) and the trade treaties that lift the income from 285 to about 727 were never pointed at. The owner: "Agreed with all of your recommendations". No `CState.VERSION` bump, no new state key.

- **Sack or hold is the player's choice** (`csea.gd` `sacks`, `can_hold`, `sack_choice`; `crules.gd` `apply_outcome`). For a human pirate faction (not a story campaign) the standing policy 0 now means "ask me": the view (`campaign_panels.gd` `ask_sack`, from `campaign_screen.gd` `_apply_battle`) shows the sack's gold now (town 3 turns of income + 15 % of the owner's purse, the marque's bonus included) and what holding pays a turn (75 % of the region's income, garrison starts at 30 %, works and recruits lost) and the answer travels in the battle **outcome** as `"sack"` 1 (sack) or 2 (hold), so the online upload, `apply_battle` and the verifying clients all apply the same result (it is an optional key of the outcome, not state). A standing policy 1 or 2 (Realm panel) asks nothing. No answer (the formula auto-resolve, a timed-out online turn, a test): hold if holding is legal. Holding is legal unless the port belongs to the faction's own marque patron (war on the patron voids the marque, so this only guards a seizure of an ally's town); a fort that holds is handled before (the town does not change hands and the siege goes on). The AI pirate keeps the old `auto` rule (hold while under `PIRATE_HOLD` regions, else sack). Story campaigns keep the old rule and are not asked.
- **Crews refill in a haven** (`crules.gd` `_refill_aboard`, in the turn after the land replenishment): an army aboard a fleet that lies docked where `CFleet.can_dock` allows (its own port, a friendly port, the marque patron's port) regains `REPLENISH_BASE` (8) % of each unit's full size plus `REPLENISH_PER_LEVEL` (6) % per level of that line's building in the port, at least 1 man, free (as the land replenishment is free), while the faction's treasury is not negative and the port is not besieged. Not at sea, not in an enemy or neutral port. Pirate factions only (the AI pirate's docked armies too): applied to every faction it moved the Rome pack's format 10 pins (Rome has fleets since R2), and the owner's request is the Brethren's crews.
- **France starts at war with Spain** (`campaign/data/west.gd` `START_WARS`: `["france", "new_spain"]`): 1650s history, so the French marque's +50 % plunder (`MARQUE_BONUS_PCT`, `csea.gd` `plunder_pct`) pays against Spanish towns from turn 1 and France has a war of its own. The story campaign starts from the same table and only resets the pirate's own wars (`cstory.gd` `peace`), so it also starts with France and Spain at war; its script is untouched.
- **The opening points at trade treaties** (view only, `faction_brief.gd` `trade_hint`, shown by `campaign_screen.gd` `tip_scan` once per device through `Tips.claim`): turns 1-5, a human faction with no trade treaty and a net income below zero is told in a toast, with a Diplomacy button, which nations will trade and what a treaty pays (`TRADE_BASE` + `TRADE_PER_REGION` x the smaller realm's regions, at most `TRADE_CAP`; the Brethren: 110 each). No rule changed.
- **"How this nation plays"** (view only, `game/campaign/faction_brief.gd`): see `docs/design/ui.md` "The Articles of the Brethren".
- **The AI pirates propose trade too** (as built 2026-11-25, campaign AI only, docs/AI.md 92; `cai.gd` `_pirate_diplomacy`, `_trade_asks`): an AI-run pirate faction proposes trade agreements by the rules every AI faction does (neighbours at mere peace, the lane treaties, the answer by the other side's own `why("trade")`), never to a nation at war with it nor to the prey its war rule chose that turn; it still never sues for peace and signs no alliance. Measured, the AI Brethren (12 West seeds x 60): two partners by turn 6 in 6 -> 9 of 12 seeds, net income at turn 10 331 -> 366 (positive in 12 of 12), alive at 60 9 -> 11; the West pacing on 72 seeds unmoved beyond noise.
- Tests: `tests/brethren_test.gd`.

### The sack pays more, a haven recruits and builds like a town (as built, 2026-11-19)

The owner's playtest: "the brethren don't work well at the moment ... there is no income to build even a raiding army." On 2026-11-16 he agreed to the package after `~/.cache/sc_breth/report.md` (sections "4 Sack lump" and "5 Haven"); the numbers were fixed 2026-11-19. No `CState.VERSION` bump, no new state key.

- **An independent town's sack pays 8 turns of its base income** (`SACK_TURNS_FREE` in `campaign/data/west_ships.gd`, read by `CSea.sack_gold`) where it paid 3: 8/3, 2.67 times, the nearest whole number of turns not under 2.5 times. Only a town with no owner (independent or rebel-held; Cibao, Santiago de los Caballeros, is one) takes it; a nation's town keeps `SACK_TURNS` 3 plus `SACK_TREASURY_PCT` of the owner's purse. The cooldown quarter and the marque's +50 % apply as before. The sack-or-hold dialog, the realm and region notes read `CSea.sack_gold`; the how-to's "ways_2" now fills its turns from both constants (it used to say "three turns").
- **A haven recruits like a town and builds the first two levels of the Barracks and Range lines.** A haven is a port (a region with a harbour) held by a pirate faction (`CSea.haven`). `CSea.haven_recruits` (`HAVEN_RECRUITS` 2): `CRules.recruits_per_turn` takes the larger of the level's number and 2 (a village allows 1; a town's 2 and a city's 3 are unchanged), then adds the infamy recruits as before. `CSea.haven_builds` (`HAVEN_BUILD_MAX` 2): `CRules.build_info` skips the "needs a town" rule for the Barracks and Range lines at level 1 and 2 (normal prices and times); other lines and level 3 keep their rules. Every building panel, the recruit panel and the AI read these two functions through `build_info` / `recruits_per_turn`, so the view cannot disagree with the rules. Nations and a pirate's inland or non-port region are unchanged.
- The Articles of the Brethren sheet's third line gains "A haven raises {haven_recruits} companies a turn." (read from `HAVEN_RECRUITS`); the haven note in the region panel says what it raises and builds.
- Tests: `tests/brethren_test.gd` (`_sack_free`, `_haven`).

## The cell size and what scales with it (stage 1, 2026-11-26)

The owner: "I think we need to increase the resolution of the clickable map in the overworld" ... "make them agree
first, then halve the cell size" ... "We should increase the resolution on the ocean cells they are chonky". The map
stays the same size in map px (West 3760 x 2350); a cell goes from 20 px to 10 px (West 188 x 118 cells to 376 x 235,
88,360). **Every rule keeps its MAP distance** (a march, a sight radius, a zone of control, a siege ring, a contact or
interception range, a fleet's reach); **every count stays** (units, turns, stack limits); only the resolution of
positions, coasts, passes and paths gets finer. Stage 1 (this section) changes no behaviour: with today's grids every
value below is exactly what it was (the twelve rome10 / west10 pins do not move). Stage 2 (the next section) regenerated the grid data at
10 px, bumped `CState.VERSION` to 11 (no migration: the campaigns so far are tests) and worked through "Left for stage 2"; this section is the audit as it stood before, and the next one says what the code does.

**The scale.** `CGrid.s()` = `OLD_CELL_PX / CELL_PX` = 20 / CELL_PX, read from the loaded grid data in
`CGrid.pack_reset` (1 today, 2 at 10 px); a `CELL_PX` that does not divide 20 pushes an error and the rules take 1.
Helpers in `campaign/cgrid.gd`: `m(n)` = n x s (n old cells of map distance; also movement points), `m2(n)` = n x s x s
(an area: node caps, cell counts), `at_old(ox, oy)` (a cell written in old-cell coordinates: the CORNER cell
(ox s, oy s) of the s x s block the old cell covers), `within_m(a, b, r)` / `disc_m(c, r)` (a radius r in OLD cells: the
same map circle, dx^2 + dy^2 <= s^2 (r^2 + r); scaling the radius instead, within(a, b, r s), gives s^2 r^2 + s r, a
smaller circle: radius 2 is 20 against 24 at s = 2, a zone's area 18 % short), `near(a, b)` (the ring and contact
distance: cheb <= s), `square(c, rad)` and `ring_cells(c)` (the ring as a square: cheb <= s; with s = 1 the same cells
as disc(c, 1)). Convention from now on: **a radius constant is written in old cells** and is applied through `m()`,
`within_m` or `disc_m` where it is used; a cell coordinate written in data is in old cells and goes through `at_old`
or `* s()`.

**Movement: the points double, the per-cell costs stay.** `CState.max_mp6` returns `m(MP6_FOOT / CAV / ART)` and
`CFleet.speed` `m(row speed)`; `GRID_COST` (10 / 15 / 20), `GRID_WOODS`, `GRID_ROAD`, `WATER_STEP`, a diagonal's 14 / 10
and the fleets' 10 / 14 a step stay. Integers stay exact: the stance percentages (150, 70) of 150, 200 and 300 are whole
at either scale (2 x (b p / 100) = (2 b) p / 100 for every base b and percentage p used). Halving the costs instead
would halve odd costs (15, 5) and the 14 / 10 diagonal. Everything compared with points (the AI's static fields, the
search caps `max_turns * full`, `eta`, `_toward`'s TOWARD_PCT, GATHER_PCT) scales by itself. A ford (`GRID_FORD` 5) is
paid once per crossing, so its share of a turn halves: UNSURE U4.

**The packing (audit C1, done).** Every search heap packed `value * 65536 + cell` and unpacked `& 65535`; the West at
10 px has 88,360 cells. `CGrid.PACK_BITS` 20, `PACK` = 1 << 20, `PACK_MASK` = PACK - 1 now serve `CGrid._find_cheapest`,
`_shortest`, `reach`, `CFleet.reach`, `CLanes._search` and the lane route cache key (`a * PACK + b`); `CGrid.field`'s
memo key is `src * PACK + sea` (it was src * 4096 + sea: a sea cost of 4096 or more would have collided). The heap
order is by value, then cell: a wider cell field keeps it (the pins did not move). Bound: the largest packed value is a
search's g + h times PACK; `_shortest`'s g = length * 4096 + cost stays under 2^34 even for a path through every cell
of a 376 x 235 grid (14 x 88,360 x 4096 = 5.1e9), so the packed value is under 2^54, far inside 63 bits.
`CGrid.pack_reset` pushes an error when W x H >= PACK. `CSight._signature` (the view memo's fingerprint) mixed
`f * 65536 + x * 256 + y`: x passes 255 at 376 cells wide and ran into the faction; now `f * 2^24 + x * 4096 + y`.

### The inventory

Class: **SCALES** a map distance (K becomes K s: `m(K)`, `within_m`, `disc_m`); **AREA** grows with s^2 (`m2`);
**FIXED** a count, a per-cell cost, a turn count, or exactly one grid cell (why given); **UNSURE** see the list below.
Status: **S1** routed through the scale in stage 1 (identical at s = 1); **S2** left for stage 2.

**The grid and the searches (`campaign/cgrid.gd`)**

| Quantity | Where | Class | Status | Why |
|---|---|---|---|---|
| Search packing `* 65536`, `& 65535`, `>> 16` | `_find_cheapest`, `_shortest`, `reach` | FIXED width, 20 bits | S1 | C1, above |
| `field` memo key `src * 4096 + sea` | `field` | packing | S1 | `src * PACK + sea` |
| "adjacent" stop: `cheb(start, goal) <= 1`, `abs(ux - gx) <= 1 and abs(uy - gy) <= 1` | `_find_cheapest`, `_shortest` | SCALES | S1 | contact / the ring: `near`, `<= s`; must equal the rules' ring |
| `octile - 14` when adjacent | `_limit_detour` | SCALES | S1 | one diagonal of stop-short: `14 * s` |
| `max_nodes` default 6000 | `find_path` | AREA | S1 | default -1 = `m2(6000)` (the view's callers pass none) |
| `max_turns` 12, `reach` max_t 0 | `find_path`, `reach` | FIXED | - | turns |
| `WATER_STEP` 20, `_cost * 14 / 10`, `GRID_*` costs | `ensure`, `_water_tables` | FIXED | - | per-cell step costs |
| `H_PCT` 150, `DETOUR_PCT` 25 | `_h`, `_limit_detour` | FIXED | - | ratios |
| `_shortest`'s `length * 4096 + cost` | `_shortest` | UNSURE U6 | S2 | the cost tiebreak needs the summed step cost of a path under 4096 |
| `disc` / `within` threshold `r^2 + r` | `disc`, `within` | SCALES via `disc_m` / `within_m` | S1 | the old shape at any scale |
| crossing key `a * n + b` | `ensure`, `crossing_at` | FIXED | - | n^2 = 7.9e9 fits |
| per-cell loops: `ensure` (n, n x 8 tables), `_water_tables`, `field` (one n array per memo key), find_path / reach allocate n | | AREA cost | S2 | C8 below |
| `sector` 2414 / 1000 | `sector` | FIXED | - | an angle |

**Rules (`campaign/crules.gd`, `cstate.gd`, `cturn.gd`)**

| Quantity | Where | Class | Status | Why |
|---|---|---|---|---|
| Movement points `MP6_FOOT` 200, `MP6_CAV` 300, `MP6_ART` 150 | `CState.max_mp6` | SCALES | S1 | `m()`; the movement decision above |
| `FORCED_MP_PCT`, `RAID_MP_PCT`, fortify 0 | `max_mp6` | FIXED | - | percent |
| `MP_FOOT / CAV / ART` (20 / 30 / 15) | `CState.max_mp`, `CRules.reach` (v5) | FIXED | - | the arm classifier and the v5 region graph, not cells |
| The siege ring and contact, `cheb(x, site or army) <= 1` / `> 1` (22 lines): army recruit at the settlement, recruit region, recruit target, `together`, `siege_role`, the attacker present at capture, retrain, `_add_recruit`, `_place_recruits6`, `siege_of`, `on_ring`, merge at once, already next to the aim, a battle joined on the step, `_arrive6` (contact, join, relief, siege), `_arrive_merge`, `_assault6`, `_contact6`, `_pull_in` | crules.gd | SCALES | S1 | `<= m(1)` (the ring keeps its 20 px) |
| Contact while stepping `abs(dx) <= 1 and abs(dy) <= 1` | `_step6` | SCALES | S1 | `m(1)` |
| Zone prefilter `abs(..) > 3` | `_step6` | SCALES | S1 | was a literal ZOC + 1: `m(ZOC + 1)` |
| `ZOC` 2, fortified `ZOC + 1` (radius) | `CData`, `zone_r` | SCALES | S1 | `zone_r` returns OLD cells; `zone_mask`, `plan_path`, `held_zones`, `_step6` use `disc_m` / `within_m` |
| `SUPPORT` 4, fortified `+ 2` | `CData`, `support_r` | SCALES | S1 | old cells; `_support6`, `links_of`, CAI use `within_m` |
| Blocked ring of a besieged town, of a pending battle: `disc(c, 1)` | `block_mask` | SCALES | S1 | `ring_cells` (a square: the same as the ring test; disc(c, 2) would miss the ring's corners at s = 2) |
| Cells next to an army stay in its zone `disc(ec, 1)`; attack reach `disc(ec, 1)` | `held_zones`, `links_of` | SCALES | S1 | `ring_cells` |
| A target within its zone `cheb <= ZOC`, `cheb <= ZOC + 2` | `move_aim` | SCALES | S1 | `m(ZOC)`, `m(ZOC + 2)` |
| Node cap `400 * max_turns` / `1500 + 1500 * min(max_turns, 6)` | `plan_path` | AREA | S1 | `m2(...)`; the 2 and 6 are turns |
| `RETREAT_R` 5, "at least 2 from the battle" | `_retreat_plan10` | SCALES | S1 | `m(5)`, `m(2)` |
| Retreat score `d2 * 4`, `+ 40` friendly land, `+ 20` toward home | `_retreat_plan10` | SCALES s^2 | S1 | the bonuses weigh against d2: `m2(40)`, `m2(20)` |
| `max_turns` 12 / 2 | `_can_move6`, `execute_moves6` | FIXED | - | turns |
| A sea lane costs all the points | `_step6` | FIXED | - | a rule in turns |
| Exact-cell tests (inside = on the site cell, same cell) | `_capture`, `_auto_merge6`, `inside` | FIXED | - | exact cell |
| `field_cell`, `ring_cell` (the 8 neighbours of the site) | cstate.gd | UNSURE U2 | S2 | a placement on the grid neighbour: inside the scaled ring either way |
| `mp` fallback `max_mp(a)` (v5 points) | `CState.mp` | FIXED | - | never reached: every v6 army has "mp" |
| per-cell work: `block_mask`, `zone_mask` (count() each, per faction), `reach6`, `links_of`, `_retreat_plan10` flood (~(2R+1)^2), `_nearest_friendly_overland` (worst every land cell), `_nearest_cell` (every cell) | | AREA cost | S2 | C8 below |
| `_nearest_cell`, `_nearest_region` d2 | | FIXED | - | ranking only |
| Stored positions: armies x, y, dest_x, dest_y; battles x, y; events x, y | state | coordinates | S2 | the VERSION bump (no migration) |

**AI (`campaign/cai.gd`, `cai_profile.gd`)**

| Quantity | Where | Class | Status | Why |
|---|---|---|---|---|
| Ring tests `cheb <= 1` / `> 1` (merge, recruit at the settlement, defenders by the settlement, at the gathering cell) | `_merge`, `_recruit_order`, `_defenders6`, `_attack6` | SCALES | S1 | `m(1)`, mirrors the rules |
| `FIELD_SEA` 200 (a sea link in the static fields) | `_water_fields`, `site_dist`, `_toward`, `_attack6`, `downhill` | SCALES | S1 | points: `m(FIELD_SEA)` (<= 400 < PACK) |
| Downhill step guards 60, 200 | `_toward`, `_attack6` | SCALES | S1 | a count of cell steps along a march: `m()` |
| `HUNT_SLACK` 10 (points) | `_hunt`, `_danger` | SCALES | S1 | `m(kn[HUNT_SLACK])` |
| `HUNT_COST` 13 (points a cell) | `_hunt`, `_danger`, `_fall_back`, `_rally` | FIXED | - | a per-cell cost; octile doubles the cells |
| Support box `SUPPORT + 2` | `_supporters` | SCALES | S1 | `m()` |
| `within(.., support_r)`, `within(.., SUPPORT - 1)` | `_supporters`, `_danger`, `_rally` | SCALES | S1 | `within_m` |
| `SCREEN_NEAR` 2 | `_screen6` | SCALES | S1 | `m(kn[SCREEN_NEAR])` |
| `SORTIE_REACH` 0 / 1 / 2 | cai_fleet `_sorties` | SCALES | S1 | `m()` |
| Ring offset `d - cost(site)` (one cell's cost: "reaches the ring") | `war_covered`, `_border_weak`, `site_dist`, `_move_grid`, `_context6` | UNSURE U3 | S2 | one step of 10 px at s = 2 |
| `GATHER_PCT`, `TOWARD_PCT`, `FORCED_HELP`, `SK_RALLY`, `WAR_COVER_TURNS`, `SEA_GUARD_TURNS`, turns everywhere | | FIXED | - | percent of a turn's points, turns |
| `octile(..) <= CFleet.speed` | `_sea_threat` | SCALES by itself | - | both double |
| One static field per region, land and water (`_sf`, `_sfw`) | `site_dist`, `_water_fields` | AREA cost | S2 | C8 below |

**Battles, captains, characters, diplomacy**

| Quantity | Where | Class | Status | Why |
|---|---|---|---|---|
| River crossing search: budget 1000 points, cap 200 nodes, "at most 4 steps" | `CBattle.river_crossing` | SCALES, AREA, SCALES | S1 | `m(1000)`, `m2(200)`, `m(4)` |
| A crossing is one cell step (`crossing_at(prev, c)`) | `CBattle.river_crossing` | FIXED | - | the generated CROSS data stays single steps |
| A fleet within 4 of the harbour (sacked) | `CCaptain.sacked` | SCALES | S1 | `m(4)`; the 99 sentinel stays above it |
| Character ring tests `cheb <= 1` / `> 1` (4) | `CChars.city_of`, `recruit_check`, `appear`, `attach_check` | SCALES | S1 | `m(1)` |
| Trespass counts, `x * 10000 + y * 100 + z` keys | `CDip` | FIXED | - | faction indices, not cells |

**Sight (`campaign/csight.gd`)**

| Quantity | Where | Class | Status | Why |
|---|---|---|---|---|
| `ARMY_R` 1, `HILL_R` 2, `FLEET_R` 5, `CHAR_R` 1, `CITY_R` 2 | `compute` via `_square` | SCALES | S1 | `_square` takes old cells, `m()` inside |
| `COAST_R` 2, `COAST_PORT_R` 3 | `_halo` | SCALES | S1 | `_halo` takes old cells; its memo key `r * 64 + rad_old` (was r * 8 + rad) |
| A coast cell = a sea cell among the 8 neighbours | `_halo` | FIXED | - | grid adjacency defines "coast", not a distance |
| `MAX_MARKERS` 400 | | FIXED | - | a count of armies / fleets |
| `_signature` `x * 256` | `_signature` | packing | S1 | above |
| per-cell: `compute` (count() per call, per faction), `_halo` (coast cells x (2r+1)^2, cached) | | AREA cost | S2 | C8 |

**Fleets (`campaign/cfleet.gd`, `clanes.gd`, `cai_fleet.gd`, `csea.gd`, `cseabattle.gd`, `cstorm.gd`, ship data)**

| Quantity | Where | Class | Status | Why |
|---|---|---|---|---|
| Ship `speed` rows (West 240 to 400, Rome 260 to 370) | `CFleet.speed` | SCALES | S1 | points: `m()` |
| `FLEET_ZONE` 2 (and the `+ 1` approach) | cfleet `within` / `disc` (9 sites), `block_mask`; cai_fleet `_sortie_foe`, `_defence_at`; cstory `_sea_battle` | SCALES | S1 | `within_m`, `disc_m`, `m(FLEET_ZONE + 1)` (the whole sum) |
| `SHORE_CELLS` 4 | `shore_region`, `_shore_siege`, `mark_shore` | SCALES | S1 | `m()` |
| `PORT_CELLS` 2 (`+ 2` in the AI) | `in_port` test, `put_to_sea_cell`, cai_fleet `_near_port` | SCALES | S1 | `m()`, `disc_m` |
| `RETREAT_R` 5 (a beaten fleet) | `_fall_back` | SCALES | S1 | `disc_m` |
| `HARBOUR_MAX` 1, `HARBOUR_FAR` (2, 3) | `ensure` | SCALES | S1 | `m()`: a site 20 px from the water stays a port (U5) |
| `COASTAL_CELLS` 2 (coastal ships, raid station, blockade station, shelter, put to sea) | 6 reads in cfleet, 3 cai_fleet, csea, clanes | SCALES | S1 | `lim := m(..)` (clanes `raid_station` reads cfleet's) |
| Distance to land `_cd` capped at 3 | `CFleet.ensure` | SCALES | S1 | `m(3)` (the cap must stay above every threshold) |
| Wet cells (amphibious armies) `_cd <= 1` | `CFleet.ensure` | SCALES | S1 | `m(1)` |
| `MAX_NODES` 8000 | `find_path` default | AREA | S1 | default -1 = `m2(MAX_NODES)` |
| `MAX_TURNS` 12 | | FIXED | - | turns |
| Battle name search `range(1, 16)` | `near_region` | SCALES | S1 | `m(16)` |
| Boarding, pick-up and landing beside the fleet `cheb <= 1`, the 8 neighbours | `near_fleet`, `boarding_cells`, `pickup_cells`, `_ring1`, `landing_cell`, `_land_order`, cai_fleet `act`, `_sea_by` | FIXED | - | grid adjacency: a land cell beside a sea cell (U1) |
| Fleet merges / joins `cheb <= 1`; a new ship joins beside the dock | `_fmerge`, `_join_pass`, cai_fleet `_merge`, `end_of_turn` | FIXED | - | a join voyage stops beside its target (find_path adjacent): U1 |
| Fleet find_path "adjacent" `cheb <= 1` | `CFleet.find_path` | FIXED | - | beside a landing or a target ship (U1) |
| Step costs 10 / 14, `WIND_PCT`, the `* 5 / 4` heuristic | | FIXED | - | per step, ratios |
| `landing_defenders`, `_ferry_safe`: `octile <= speed`; `_turns` octile / speed; `_intercept` speed / 12 | | SCALES by itself | - | both sides double |
| Bucket array of find_path sized by cost | `find_path` | grows by itself | - | costs about double |
| Lane coast bands at 1 / 2 / 3 cells (penalties 20 / 10 / 4 a step) | `CLanes._ensure` | SCALES | S1 | bands `m(1) / m(2) / m(3)` wide; the penalties are per step (FIXED) |
| `OPEN_SEA` 300 cells | `CLanes._ensure` | AREA | S1 | `m2()` |
| Lane search cap 40000 nodes | `CLanes._search` | AREA | S1 | `m2()` |
| Lane route cache key `a * 65536 + b` | `CLanes.route` | packing | S1 | `a * PACK + b` |
| `sea_cell_near` radius 40 | `CLanes.sea_cell_near` | SCALES | S1 | `m(40)` |
| `SEA_LANE_EXITS` [port, x, y] (West: havana 187, 6) | `CLanes.exit_lane` | coordinates | S1 | `* s()` (corner; the nearest sea cell is searched) |
| `BLOCKADE_CELLS` 3 | csea `_blockade_sides`, `blockade_station`; cai_fleet `_sorties`, `_blockade` | SCALES | S1 | `m()` |
| `MEET_CELLS` 6; waiting flota parts join within 2; ahead `speed / 10 + 2`; `_clear_near` disc 6; at the exit `cheb <= 1` | csea `flota_moves`, `_clear_near`, `flota_arrivals` | SCALES | S1 | `m()`, `disc_m` |
| `FLOTA_EXIT` [96, 0] | `CSea.exit_cell` | coordinates | S1 | `at_old` (corner) |
| `DANGER_CELLS` 30, `GUARD_CELLS` 30, `RAID_FLEE_CELLS` 2, `SHELTER_CELLS` 16 | cai_fleet | SCALES | S1 | `m()`, `disc_m` |
| `MAX_TURNS` 8, `BLOCKADE_TURNS`, `FLOTA_TURNS`, `RAID_TURNS`, `IDLE_TURNS`, `MAX_SHIPS` | cai_fleet | FIXED | - | turns, counts |
| Coast within 2 doubles the island chance | `CSeaBattle.land_of` | SCALES | S1 | `m(2)` |
| A sea battle's coast sides from the 8 neighbours | `CSeaBattle.land_of` | UNSURE U7 | S2 | sees land within 10 px only at s = 2 |
| Storm birth box `STORM_BOX` [174, 62, 186, 92] | `CStorm.form` | coordinates | S1 | each old cell covers s x s cells: `box * s + rand(width * s)` (one draw, as before) |
| `STORM_SPEED` [3600, 4400] centi-cells, `STORM_R` [7, 8] | `CStorm.form` | SCALES | S1 | the drawn value x `s` (the draw unchanged) |
| Landfall shrink 1, `STORM_R_MIN_LAND` 3 | `CStorm.strike_all` | SCALES | S1 | `m(1)`, `m(3)` |
| Cone margin (`danger` 1, `threat_course` 10, the flota's) | `CStorm.in_cone` | SCALES | S1 | margins are old cells: `m(margin)` in `in_cone` |
| `threat_course` sample every 4 cells | | SCALES | S1 | `m(4)` |
| Storm `px` / `py` (centi-cells of this grid), `x * 100 + 50` | | FIXED | - | a unit conversion |
| `STORM_NORTH_Y` 50 | west_ships.gd | - | - | not read |
| `d2 + (1 << 20)` (the site's own cell last) | `CFleet.ensure` | FIXED | - | above every d2 at 376 x 236 (197k) |
| Stored: fleets x, y, dest, `route` and `lw` cell indices, wrecks, storms px / py / tr | state | coordinates | S2 | the VERSION bump |

**The story (`campaign/cstory.gd`, `data/story_brethren.gd`)**

| Quantity | Where | Class | Status | Why |
|---|---|---|---|---|
| `["player", dx, dy]` offsets (5, 0), (12, 0) | `_pos_cell` | SCALES | S1 | `m()` |
| lon / lat positions | `_pos_cell` | FIXED | - | uses width() / height() |
| `_sea_near`, `_land_near` radius 19 | | SCALES | S1 | `m(20)` bound |
| `when near [region, cells]` (5, 6) | `_near` | SCALES | S1 | `m(cells)` |
| Ring tests (army by the settlement, by the haven) | `_units`, `_weaken`, `end_turn` | SCALES | S1 | `m(1)` |
| Arrival tolerances `> 1` (goal, blockade), `> 2` / `<= 2` (home) | `actor_moves` | SCALES | S1 | `m()` (blockade stays under BLOCKADE_CELLS s) |
| `ARMADA_RANGE` 25 + attention | `actor_moves` | SCALES | S1 | the whole sum: `m(25 + att)` |
| `HUNT_CELLS` 3, `ASSAULT_CELLS` 5 | `_hunt`, `_assault` | SCALES | S1 | `m()` |
| The scripted storm: 18 east, 1 north, `v` 3200, `r` 5 | `_storm` | SCALES | S1 | `m()` |
| The storm's border margin 1 | `_storm` | FIXED | - | a grid margin (U8) |
| Ring slots `for k in 8` | `_raid`, `_free_ring` | FIXED | - | slot count |
| Tip text "within 3 cells of its harbour" | story_brethren.gd 728 | text | S2 | reword without cells |

**Static data**: `grid_data.gd`, `west_grid_data.gd` (CELL_PX, W, H, ROWS, TERRAIN, SITE / PORT / CAMP, OVERRIDES,
HELD, RIVER, CROSS: all cell indices) and `elev_data.gd`, `west_elev_data.gd` (per cell; `RIVER_DIST` in tenths of a
cell, read only by the view's `geo_fields.gd`): regenerated in stage 2, never rescaled. `ctown.gd`, the town sites
(dm, cm, 1/1000 map px), `cdip.gd`, `cweather.gd`: no cell quantity.

**The view (`game/campaign/`) and the net (`game/net/`: no cell quantity)**

| Quantity | Where | Class | Status | Why |
|---|---|---|---|---|
| Ring and "together" tests mirroring the rules `cheb <= 1` / `> 1` | campaign_panels (armies at the city, chars, `_siege_of`, withdrawing x 2), campaign_screen (`set_join`, merge toast and why, `_merge_marks` + `disc(ec, 1)`), story_autoplay (army at the haven) | SCALES | S1 | `m(1)`, `ring_cells` |
| Drawn zone radius `(sqrt(zr^2 + zr) + 0.5) px`, the fleet's the same | campaign_screen | SCALES | S1 | `sqrt(..) * s + 0.5` cells (the half cell is the cell's own edge) |
| Siege ring drawn 1.1 cells out, the tents the same | map_overlay `siege_ring_radius`, `_tent_rects` | SCALES | S1 | `cell_px * s * 1.1`; banner_test mirrors it (done) |
| A tap on a ring cell within 0.3 cell is the march | map_overlay `settlement_at` | SCALES | S1 | `cheb <= m(1)` (the 0.3 is of the tapped cell) |
| The flota's drawn route cap 40000 nodes | map_overlay `_draw_flota` | AREA | S1 | `m2()` |
| Fleet-alongside taps `cheb <= 1` (join the fleet alongside, own fleet beside a tapped cell, story autoplay "arrived") | campaign_screen 3357, 4567; command_bar 1249; story_autoplay 146 | FIXED | - | follow the fleet merge rule (U1) |
| `LANE_END_CELLS` 3.0 | map_overlay | SCALES | S2 | a tap tolerance: write it in map px (60) |
| `SHADE_BLUR` 2 | map_view | SCALES | S2 | 40 px |
| Coast bucket search +-2 | map_view `_build_coast` | SCALES | S2 | 40 px |
| Lane `skip` 3 cells, `clear` 0.45 cell | map_view `lane_curve`, `_curve_ok` | SCALES | S2 | 60 px, 9 px |
| `SNAP_WATER` 5, `SNAP_LAND` 1.5, `SNAP_SHORE` 4 cells | fleet_tap | SCALES | S2 | 100, 30, 80 px (and tests/coast_tap_probe `LAND_NEAR` 4) |
| `SPOT_MAX_CELLS` 3 | minis_layer | SCALES | S2 | 60 px |
| `STAGE_FWD` 0.34 cell | ferry_layer | SCALES | S2 | 6.8 px |
| Ferry crossings' cells (Rome adriatic [86, 7] [101, 16], algerian [41, 54] [19, 55]) | ferries.gd `PACKS` | coordinates | S2 | `at_old` or regenerate |
| `BLUR` 2, valley +-2, clump hashes / 2, / 3, river green reach 1.2 + 2.2 flat cells, cleared 3 x 3 round towns | landscape.gd | SCALES | S2 | cosmetic, all map distances |
| `TREES_PER_CELL` 7 | landscape.gd | AREA | S2 | per cell: 7 / s^2 keeps the density |
| `_px = 20.0 / FS`, `sample_px` literal 20.0 | geo_fields.gd | SCALES | S2 | use `cell_px()`; landscape `_elev_at` already does: they disagree at 10 px |
| `RIVER_DIST` (tenths of a cell), `CLASS` indexed by `Elev.W` | geo_fields.gd, elev data | data | S2 | regenerate with the grid |
| Story rings 2.5 and 3 cells | story_view | SCALES | S2 | 50, 60 px |
| Fog edge: a 3 x 3 kernel (one cell soft) | fog_layer `_rebuild` | SCALES | S2 | V6: a 5 x 5 kernel or let the texture filter blur it; the loop is AREA |
| Player-facing points: "Movement %d of %d points", "%d points left", the move stat `mp / full` | campaign_panels, command_bar | UNSURE U9 | S2 | the numbers double |
| Player-facing cells: "Pace %d cells a turn" (`speed / 10`), "within %d cells" (COASTAL_CELLS, BLOCKADE_CELLS), "Out of movement after %d cells", story tip "within 3 cells" | campaign_panels, command_bar, route_preview, story_brethren | UNSURE U9 | S2 | "cell" no longer means the same distance |
| `ui_kit` ship card `speed / 10`, speed bars [250 .. 390] | ui_kit.gd | SCALES (data) | - | reads the rows (old cells): unchanged |
| Sea reach outlines, reach shading, beach lights, `outline()` | map_overlay `set_sea_reach`, `set_landing`; map_view `set_reach`, `outline` | AREA cost | S2 | per selection; measure |
| Army feet grouped per cell (`"c%d" % cell`) | map_overlay `_army_feet6` | UNSURE U10 | S2 | two armies one 10 px cell apart are placed apart and may overlap |
| tutorial lesson 9 "near the harbour" `cheb <= 6` | tutorial.gd | SCALES | S2 | `m(6)` |
| `--plan-cell`, `--camp-place` x:y switches | campaign_screen | coordinates | S2 | scripted old-cell x, y |

**Tests**: `tests/online_policy.gd` (the scripted online players' ring: `ring_cells`) and `tests/banner_test.gd` (the
ring radius) follow the code (S1). Everything else in `tests/` is fixtures written in 20 px cells and is left for
stage 2 (S2): hard-coded cells (campaign_test `at(8, 58)`, the Maracaibo cells (126, 105) etc., `_row(.., 11, 21)`;
sea_tap_test `px := 20.0` and (126, 105); map_agree_shots (150, 69); pack_test "West grid 188 x 118"); distances placed
or asserted in cells (campaign_test `_far(r, 4)`, `disc(site, 4)`, `_cell_at_d`, the zone fixtures at cy - 2 / + 1 / - 3,
`path.size() <= 6`, routes of 6 to 25 cells, `full = [100, 150, 200]`, `find_path(.., 12, 6000)`, `a1["mp"] = 140`,
the sight offsets +-1 / +-2 / FLEET_R 5 / 6, the halo and dark tests, `_dk_far` 16 / 4 / 6, blockade d == 2, boarding
disc 4 / 3 / 2, the far army 30 cells, sea shield disc 9 / 6 / 8, `_rt_pair` 3, RETREAT_R + 2; amb_shot and
ambush_test 4 / 3 / 2; army_pin_test radii 4 to 12; beach_test; route_preview_test and _shot route lengths 6 to 89;
story_test 6 / 10 / 1; the open-sea window `coast_dist >= 3, cy > 10 or 20, 60 < cx < 120` in sea_screen_test,
live_sea_client, pack_test, campaign_input_test; multiselect_test rows; hurricane_test's storm px 9000 / py 6000 / v
2800 / r 7 and its scan windows; mini_map_test; sea_read_shots octile 60 to 90). The way through: a fixture distance
written in old cells goes through `CGrid.m()`, a coordinate through `CGrid.at_old()`, a radius through `disc_m`; the
West window (60 < cx < 120) through `m()`. The RNG goldens of campaign_test that depend on cell numbering move with
the regenerated grid; the pins move in stage 2 by design (the grid is new data).

### UNSURE, with a recommendation each

- **U1. Boarding, landing, fleet merges and joins stay one grid cell** (`cheb <= 1`: `near_fleet`, `boarding_cells`,
  `pickup_cells`, `landing_cell`, `_land_order`, `_fmerge`, `_join_pass`, cai_fleet `_merge`, the new ship beside the
  dock, `CFleet.find_path`'s adjacent stop). Recommendation: FIXED, as built in stage 1. A land cell beside a sea cell
  is where troops step aboard; scaled, an army two cells inland would board a fleet and a landing would put troops a cell off
  the beach. A fleet can always sail into the next cell, and a join voyage stops beside its target. The armies' own
  contact and ring scale (they keep 20 px). **Reversed in stage 2p**: boarding, landing and fleets merging and joining
  go by the contact disc `CGrid.touch`, like the armies' contact (a fleet's path still stops on a neighbouring cell, `cheb <= 1`).
- **U2. `CState.field_cell` / `ring_cell` place armies on the site's immediate neighbours.** Recommendation: keep
  (FIXED): they stay on the scaled ring (cheb <= s) either way, 10 px from the town on the map; scaling them leaves a
  10 px gap with nothing in it and the 8 ring slots unchanged.
- **U3. The AI's "reaches the ring" offset is one cell's cost** (`d - cost(site)` in `war_covered`, `_border_weak`,
  `site_dist`, `_move_grid`, `_context6`). Recommendation: subtract `s` steps (`cost(site) * s`, or the field's
  minimum over `ring_cells(site)`) in stage 2: otherwise every "reaches the ring this turn" test is one 10 px step
  stricter than the rules, a small AI timidity. Measure with the pins after.
- **U4. `GRID_FORD` 5 is paid once per crossing**, so its share of a turn halves. Recommendation: `m(GRID_FORD)` on
  the crossing step in `CGrid.ensure` (keeps a ford's weight; costs stay whole). Not done in stage 1 to keep `ensure`'s
  step table literal; one line.
- **U5. `HARBOUR_MAX` / `HARBOUR_FAR` scaled** (a site within 20 px of a coast cell is a port). Recommendation: keep
  scaled (S1 as built); check the West and Rome port lists after the regeneration (pack_test lists them).
- **U6. `_shortest`'s tiebreak `length * 4096 + cost`** assumes the summed step cost of a direct path stays under
  4096; past that (about 200 to 400 cells: already possible today, common at s = 2) the cost spills into the length
  and the "direct path" may be a few cells longer than the fewest. It only feeds the detour rule (a 25 % ratio), so
  the effect is small. Recommendation: leave it; if a test shows a wrong direct path, keep the cost tie in a parallel array
  (a wider factor times PACK runs out of 63 bits).
- **U7. A sea battle's coast sides from the 8 neighbours** (`CSeaBattle.land_of`): at 10 px it sees land within 10 px
  only, so fewer battles get a coast. Recommendation: test `coast_dist <= m(1)` per side (the sides from the
  directions of the land cells within `m(1)`).
  - **Hemmed-in cells**: decided in stage 2q (`CSeaBattle.MAX_LAND_SIDES` 6), described under "The switch to 10 px cells", "The coast".
- **U8. Border margins of one grid cell** (the scripted storm clamped to 1 .. W - 2, cstorm clamps to W - 1).
  Recommendation: FIXED (they keep a storm on the grid, not a distance).
- **U9. Numbers shown to the player.** Movement points ("Movement 200 of 200 points"), "%d points left", the move stat,
  "Pace %d cells a turn" (`speed / 10`), "within %d cells" (COASTAL_CELLS, BLOCKADE_CELLS), route_preview "Out of
  movement after %d cells", the story tip "within 3 cells of its harbour". Recommendation: show points divided by
  `s()` (the player keeps the numbers they know) and drop "cells" from the texts (a pace in "a day's sail" units = old
  cells: `speed / (10 * s)`); the route preview's cell count is better as a map distance or removed.
- **U10. Armies on neighbouring 10 px cells** are drawn apart by `_army_feet6`'s per-cell groups and may overlap on
  screen. Recommendation: group by `near()` in the view in stage 2 and look at it on the phone.
- **U11. Sight radii stay squares and zones stay circles** (as today). Scaling keeps each shape. Nothing to decide;
  noted because `square(c, m(r))` and `disc_m(c, r)` are not interchangeable.

### C8: costs that grow with the cell count

Fixed in stage 1 (no result changes): `CGrid.disc` no longer sorts (its rows are built in index order already), which
every zone mask, retreat and sight halo calls; the field memo key no longer limits the sea cost. Measured today (S = 1,
desktop, `tests/grid_scale_probe.gd --time`, `/home/ggiordano/.cache/sc_halve/timing_base.txt`): the AI's static
fields 112 ms (Rome, 36 regions) and 106 ms (West, 49), built on the first AI turn (the 364 ms / 609 ms worst turns);
masks of 8 factions 1.4 / 2.2 ms; sight of 8 factions 0.7 / 1.1 ms; CGrid load 14 / 25 ms; a turn's resolution 55 / 101
ms mean. Left for stage 2, to measure after the regeneration (stage 2 did: the fleet tables and searches were made fast, the fleet's reach and the warm-up are in slices, the view's outlines and masks were reworked, see "Speed on the fine grid" and `docs/design/overworld_view.md`, "Cell size, stage 3: the view"): the fields (4 to 8 x: build them only for the regions an AI
targets, or keep them as PackedInt16 halves the memory), `block_mask` / `zone_mask` per faction per phase and
`CSight.compute` (count() each: 4 x), every find_path / reach allocating count() arrays (4 x per call), the view's
reach outlines and fog `_rebuild` (V6: 4 x a frame of work on each fog change: move the blur to the GPU), landscape
bakes (once per pack). The node caps scale with `m2` (4 x) so long marches keep finding their routes.

### Left for stage 2

All six items were done in stage 2 (2026-11-26), and the next section says how: the grid regenerated at 10 px and `CState.VERSION` 11, the grid count under `CGrid.PACK`; `tests/grid_scale_probe.gd --compare` (its thresholds and the rows with a measured cause are listed under "What was measured"); the U list decided (U1 reversed in stage 2p, U7's inlet rule in 2q; U3, U4, U9 and U10 as the audit recommended; U2, U5 (with `HARBOUR_FAR` entries), U6 and U8 kept); the view's map-px constants (`docs/design/overworld_view.md`, "Cell size, stage 3: the view"); the tests' fixtures and the new pins and goldens; and the timing against `timing_base.txt` (C8, "Speed on the fine grid").

## The switch to 10 px cells (stage 2, 2026-11-26)

This section says what the code does at the tip of the branch that moved the campaign's rules grid from 20 px cells to 10 px cells. The section before it ("The cell size and what scales with it (stage 1)") is the audit written before the switch: its inventory of every cell-sized constant is still the list of what was converted, but where it and this section differ, this section is what the code does.

**What changed, and why.** The owner asked for a finer clickable map (the ocean cells were "chonky") and for the rules and the painted map to agree first. The grid, which is what the rules and the map taps read, went from `CELL_PX` 20 to 10 (the map itself keeps its size in map px: West 3760 x 2350, Rome unchanged). The West grid is now 376 x 235 cells (88,360), Rome's 276 x 140 (38,640), and `CGrid.s()` is 2. **It is the same game on a finer grid**: every distance, reach, radius and chance means what it meant at 20 px, and the rest of this section is the list of places where that needed work. A cell of the earlier 20 px grid is called an *old cell* below. The state format is 11 (`CState.VERSION` and `MIN_VERSION` are both 11). A campaign or save of an earlier format is refused, with no migration (dev campaigns are disposable, the owner's decision), like format 9 before it: "This campaign was made by an older version of the game and cannot be continued." (`tests/saves_test.gd` and `tests/online_stale_test.gd` have a format 10 case.) The campaign server's `StateVersion` constant has to follow `CState.VERSION` (`docs/SERVER.md`).

**How it was built, in the names the code comments use.** Stage 1 was the audit and the changes that alter no result. Stage 2 regenerated the grid data and made the rules work on it, in lettered steps: 2d (the relief's bearing, the river crossing test, Etruria's port), 2e (the fleet tables and the searches made fast), 2f (the land search's weight), 2p (contact as a disc), 2q (the inlet rule, the short lane's curve), 2r (fleets merge and join by contact), 2s (a fleet's reach in a third of the time, the warm-up in slices) and 2t (the harbours). Stage 3 (and 3b) was the map view (`docs/design/overworld_view.md`, "Cell size, stage 3: the view").

### The unit rule

- `CGrid.s()` is `OLD_CELL_PX / CELL_PX` (20 / `CELL_PX`), read from the loaded grid data in `CGrid.pack_reset`; a `CELL_PX` that does not divide 20 pushes an error and the rules take 1.
- **A distance, radius, reach or range is written in old cells and applied through `CGrid.m(n)`** (n times `s`). That covers movement points (`CState.max_mp6` is `m(MP6_FOOT / CAV / ART)`, a fleet's speed is `m(row speed)`), support, zones, the fleets' zone, harbour, port, shore and coastal distances (`PORT_CELLS`, `SHORE_CELLS`, `COASTAL_CELLS`, `HARBOUR_MAX`, `HARBOUR_FAR`), the blockade radius, the retreat radius and the story's and the AI's reaches. **An area or a count of cells goes through `CGrid.m2(n)`** (n times s squared): the searches' node caps (`CGrid.find_path`'s default is `m2(6000)`, the fleets' `MAX_NODES` 8000 is an area of old cells). **A radius that must be the same map circle goes through `within_m(a, b, r)` or `disc_m(c, r)`**, whose limit is `lim_m(r)` = (r squared + r + 1) s squared - 1 (`radius_m` is the drawn radius). At s = 1 this is exactly the old disc; at s = 2 the cells it takes cover the old disc's area within 9 % for every radius from 1 to 8, whereas scaling the radius (`within(a, b, r s)`, which is s squared (r squared + r)) was 31 % short at radius 1 and 18 % at radius 2. **A cell written in old-cell coordinates** (data, scenarios, tests) goes through `CGrid.at_old(ox, oy)`, the corner cell of the s x s block the old cell covers. A zone of control (`CData.ZOC` 2 old cells, one more fortified) is therefore a disc of 89 cells at s = 2, the 21 cells of the old circle at s = 1.
- **What does not scale: costs and counts.** `GRID_COST` (10 / 15 / 20), `GRID_WOODS`, `GRID_ROAD`, `WATER_STEP`, a diagonal's 14 / 10 and the fleets' 10 / 14 a step stay, so the points a turn double and a march crosses the same map distance in the same turns. Counts (units, turns, stack limits) stay. The stance percentages are whole at either scale. A ford is paid once a crossing, so it costs `m(GRID_FORD)` (the crossing step in `CGrid.ensure`). The AI's "reaches the ring" offset is the cost of the s steps from the ring to the settlement (`CAI._site_cost`). `CState.field_cell` and `ring_cell` still place an army on one of the settlement's eight immediate neighbours, 10 px from the town on the map. The stage 1 section documents the search packing (`CGrid.PACK_BITS` 20: a heap entry is a value times `PACK` plus the cell; `CGrid.pack_reset` pushes an error when W x H reaches `PACK`).
- **What the player reads keeps the old cell.** Movement points are shown divided by s (the player keeps the numbers known from 20 px), and texts that count cells ("Out of movement after N cells", "within N cells of its harbour", the story's "within 3 cells") give old cells (`docs/design/overworld_view.md`).

### Contact: the disc, and where the square stays

At 20 px "next to" was the eight neighbours: a 3 x 3 block, 60 px wide, 3600 px squared. Written as `m(1)` it became a 5 x 5 block of 10 px cells (50 px wide, 2500 px squared), so bodies passing 25 to 30 px apart stopped meeting (West field battles -21 % and interceptions -21 % over 72 seeds, West armies stranded +39 %). Contact is now a disc:

- `CGrid.touch(a, b)` (and `touch_d(dx, dy)` for an offset, `touch_cells(c)` for the cells touching c, c included, in index order) holds when 2 (dx squared + dy squared) <= 5 s squared. At s = 1 this is exactly the eight neighbours and the cell itself; at s = 2 it is the 37 cells with dx squared + dy squared <= 10 (3700 px squared). Offsets (3, 1) and (2, 2) touch at s = 2, (3, 2) does not.
- **Rules that use the disc** (they mean "next to"): the recruit and retrain rings, `together`, `siege_of`, `on_ring`, merging armies, joining a battle, `_arrive6`, `_assault6`, `_contact6`'s defenders, `_pull_in`, `_step6`'s contact, `block_mask`'s rings, `links_of`, the adjacency tests of the AI, the characters and the story; and for fleets boarding (`boarding_cells`' harbour test), landing (`landing_cell`, `_land_order`, the fleet AI's landing test), `near_fleet`, `_ring1`, fleets merging (`CFleet._fmerge`), a voyage joining a fleet (`_join_pass`), new ships taking a fleet lying by the dock and the fleet AI's `_merge`. Stage 1 had left boarding at one cell; stage 2p reversed that, because armies were left on coasts their fleets no longer reached.
- **Where the square stays** (`CGrid.near(a, b)`: Chebyshev distance <= s; `ring_cells(c)` is `square(c, s)`): a march that starts touching an enemy army keeps only the square ring of cells in that army's zone, in the step and in `held_zones`, so it can still walk clear (`held_zones` frees the 37 disc cells when the march starts clear of the enemy and the 25 square cells when it starts touching). An army's path ends beside its goal on a neighbouring cell (`near` in `CGrid.find_path`; a fleet's `find_path` uses Chebyshev 1), because that is movement, not contact. Reaches of 2, 3, 5 and more are Chebyshev squares at `m(r)` (the story's and the sea rules' ranges, `PORT_CELLS`, the blockade), the zones are discs, and sight is squares.
- Contact asks for no dry land or open water between the two: two fleets either side of a spit narrower than three cells can merge, as two cells meeting at a corner could at 20 px.
- The map mirrors the disc with the rules' own function (`docs/design/overworld_view.md`, "Cell size, stage 3: the view"); `tests/touch_view_test.gd` proves the merge rules and the map's taps agree.

### The searches

- **The land search's weight.** `CGrid.H_PCT` is 130 (it was 150 at 20 px): the heuristic is the octile distance at that percentage of the cheapest step, a little greedy. At 150 the 10 px search, which crosses twice the cells, missed the Camino de Campeche (Tabasco and Campeche to Tayasal walked the forest at 457 and 442 points and arrived a turn late; 392 and 400 by the road). Measured with `tests/path_quality_probe.gd` (every route both ways, 300 seeded land pairs and seeded water pairs a pack, against an exact reference), land paths more than 5 % dearer than the cheapest, and arriving a turn late: West 15.5 % and 2.7 % at 20 px, 26.2 % and 2.7 % at 10 px with weight 150, 14.7 % and 1.2 % at 130; Rome 19.0 % and 2.1 %, 25.1 % and 2.6 %, 16.7 % and 1.8 %. 140 fails both targets and 130 is the first weight that passes. The water search shares the weight and matches or beats 20 px at 400 pairs a pack (it has no constant of its own). The detour rule (`DETOUR_PCT` 25: a path more than a quarter longer than the direct one is replaced by it unless that costs a whole turn) is unchanged; at 10 px it walks the direct path in a few cases where the cheaper one is over 25 % longer (Natchez to New Orleans: the road is 25.6 % longer).
- **The search's structure (speed, no change of result).** `CGrid.find_path` keeps its open list as buckets by value, as lists linked through packed arrays, taken in the same order as the heap it replaced (value, then cell, last in first out inside a bucket), and reuses its work arrays. `CFleet.ensure` builds the sea tables on a bordered copy of the grid: the sea runs by `PackedByteArray.find`, the distance to land by a fill outward from the coast, the open sea by union of overlapping runs, with the same numbering of components (Rome 1235 ms to 38 ms, West 5396 ms to 87 ms). `tests/grid_equiv_probe.gd` compares every table `CFleet.ensure` builds, cell by cell, 300 seeded `find_path` queries, 30 `reach` calls, 30 AI turns of two seeds and the sight masks against a recording of the old code.
- **A fleet's reach.** The shading, rings and port marks of a selected fleet come from `CFleet.reach`, now a bucket queue ("Speed on the fine grid" below).
- **The warm-up.** `CAI.warm_next()` builds the next static table (the grid, the sea tables, each settlement's land field and water field, each lane's route, each lane exit's) one step a call, in a fixed order, and returns false when done; it only fills memos the rules fill lazily, so a turn gives the same state after any number of steps. The map view calls it once a frame while idle (`docs/design/overworld_view.md`, "Cell size, stage 3: the view", the warm-up item). `tests/campaign_sim.gd --warm` runs it to its end before the first turn. Steps: Rome 105, West 173. The grid, sea and water-step builds run in slices (below).

### The coast

- **Harbours.** A settlement is a port when its harbour is within `m(HARBOUR_MAX)` (1 old cell) of its site, measured as the Chebyshev distance from the site. `CFleet.ensure` finds, for each region, the beach (the region's land cell nearest the site that has an open-sea cell among its eight neighbours), takes the pack's port cell instead when it is beside sea, and drops the harbour when it is farther than `m(entry)`, where the entry is the region's value in the pack's `HARBOUR_FAR` or else `HARBOUR_MAX`. The dock is the sea cell beside the harbour nearest the site. A negative `HARBOUR_FAR` entry means never a port: `m(-1)` is below every distance, so only the harbour and with it the dock are dropped, and the beach stays. **The rule: the grid got finer but which towns are ports must not change with it.** The port sets equal the 20 px game's region by region (Rome 26, West 37; every harbour has a dock). The entries that make it so: West `HARBOUR_FAR` `new_orleans` 2 (a river town, as before) and `puerto_principe`, `calusa`, `talamanca` 2 (their beach is 4, 3 and 3 cells from the site, over the limit of 2 cells, where 20 px cells had rounded the same distances down to 1; the smallest entry that restores the harbour; without it `CSea.sack_choice` returned nothing for Puerto Principe and the Brethren could not sack or hold it); Rome `baetica` 3 (Gades) and `numidia` 3 (Cirta: its port cell, on the painted coast, is 2.5 old cells from the site; the 20 px coast cell that stood 2 away reached half a cell into the sea), and `lusitania` and `gallaecia` -1 (on the fine grid they have a coast cell beside open sea one cell from the site, where their 20 px regions had none, so they would have become ports; they stay inland, and the owner may prefer them as ports, see "Open"). `tests/harbour_ports_probe.gd --pack=rome|west` prints every region's site, beach, port cell, harbour and dock, to compare two trees (`tests/harbour_probe.gd` is the older harbour-assault probe).
- **Hemmed-in cells and the inlet rule.** A sea battle's map takes its coast from `CSeaBattle.land_of(c)`, which looks `m(1)` cells out on each of eight sides for land. On the fine grid a sea cell in an inlet finds land on seven or eight sides, and its map was more than half land (53 % at 7 sides; 46 % at most at 6: `tests/sea_lanes_test.gd`). `MAX_LAND_SIDES` is 6: a cell with more keeps the nearest land only (one cell out on every side) when that leaves 1 to 6 sides, else its diagonal sides are cleared in index order and then the straight ones until 6 remain. 75 cells change (30 Rome, 45 West), exactly those that had 7 or 8 sides; no pinned campaign fights on one. A cell with 6 sides or fewer gives the sides it gave before. The island chance doubles within `m(2)` of land.
- **Beaches, landing, boarding.** Landing and boarding go by contact (above): troops step aboard and land across the disc, not only at the next cell. `CLanes.raid_station`'s coastal limit is `m(COASTAL_CELLS)` (it was an unconverted 2 cells). Every fleet distance to the coast, a harbour or a port goes through `m()`.
- **Coast data.** The grid generator and the map's agreement checks (`tools/campaign_grid.gd`, `tools/map_agree.gd`, `GridAudit.region_mismatches`) judge distances in old cells; every literal written for 20 px cells goes through `osc` (old cells per cell side): slivers under 4 old cells' area, the crossings' near-land radius, the open sea of 300 old cells' area, the camp's distances and score, the crossing search radius. New at 10 px: a road cell over painted water with fewer than 2 of its 9 samples on land takes its first land neighbour's landmass; a road cell cut off from both its neighbours on the chain by one river moves to the other corner of their 2 x 2 block (a road along a bank), and an a-b-a step over a river is dropped; a road cell within one old cell of a settlement's cell is joined to it by a straight run of road cells; a piece of land cut off by a river and the coast, under 4 old cells and with no settlement, port or camp, is unclaimed; a speck (one cell of painted land in no landmass, the sea on its four sides and a landmass cell among its eight neighbours) is sea (the Strait of Messina was closed by one; see "Open"). A river separates two cells only when its line crosses the segment between their centres an odd number of times, a vertex on the segment counting on one side (at 10 px the Tagus runs along a row's centre line, and a touching vertex made a river step between two cells of the same bank, to which Norba's bridge snapped: five such edges are gone in Rome, four in West, and Baetica reaches Lusitania across the bridge at Norba again). `tools/elev_regrid.gd` halves `elev_data.gd` / `west_elev_data.gd` from the 20 px bake (the raw DEM is not kept, and `tools/geo_fit.py` still bakes at 20 px, the regrid runs after it): the class is the parent cell's, so hills keep their map extent; mean and relief come from the fine field; the maximum height is the parent's scaled; the river distance is recomputed in tenths of a 10 px cell. The fine relief fields do not change (map px): `GeoFields.sample_px()` stays 20 / `FS`. The two Rome ferry crossings were regenerated from the new corridors. `tools/map_agree.gd` allows Etruria's port to lie 3.6 old cells from Arretium (an inland town; the painted coast is 65 px away), through `NEAR_AT`.

### Rule fixes found on the way

- **The relief's bearing.** A relief battle stored the reliever's bearing as the attackers' approach although the reliever fights on the defenders' side. `_siege_battle6` now stores the besiegers' bearing, (sector + 4) % 8: a beaten relief gets its retreat bonus toward the way it came, beaten besiegers away from the relief, and supporting armies and reserves enter from their own edges. The lost-relief check of `tests/campaign_test.gd` asserts what the retreat rule promises (alive, in friendly land, clear of the besiegers, the siege and the garrison's losses standing) instead of naming Latium: with the land search's weight 130 the relief marches by the road through Campania, meets the besiegers from the south and falls back into Samnium's far corner (`tests/relief_probe.gd`).
- **The online test's loops.** The halved map's test campaign has 27 versions instead of 20 (16 battles against 9), which pushed the replay in `tests/online_e2e.py` past the per-token limiter (10 a second, burst 40): the test's own `api()` retries a 429 after the `Retry-After` the server names, and its walk is paced. A real client verifies one version a sync and never loops over the history.

### What was measured

- **The grid probe** (`tests/grid_scale_probe.gd --pack=rome|west --compare`, against base files recorded at 20 px, `tests/data/grid_scale_base_*.json`): turns agree on 90 % of the pairs and lanes (never more than 1 apart), lengths within 8 %, areas within 12 %, the ring within 12 %, except rows listed with a measured cause in `tests/data/grid_scale_explained.json` (the 10 px path is the cheapest; the detour rule walks the direct path where the cheaper one is over 25 % longer; the straight line over the coastal hills now cheaper than the staircase of the coast road, Edetania to Celtiberia; the zone beside Syracuse is one cell deep, 10 px instead of 20; the siege ring's farthest straight cell centre is 30 px from the settlement where it was 20, because contact is a disc of the old 3 x 3 block's area, 3,700 px2 against 3,600: that row was written at the merge, the probe had failed on the ring since stage 2p and had not been run again). The probe passes on both packs (Rome 20 rows explained, West 26).
- **Map agreement** (`tests/campaign_test.gd`, both packs): the drawn lane San Juan - San German ran over the west end of Puerto Rico until the lane's curve skipped at most a quarter of the lane's chord at each port (view, `MapView._lane_skip`); Etruria's port is in `NEAR_AT`. Every check passes.
- **Pacing against the 20 px game** (the harness `tests/campaign_sim.gd`, 144 seeds a table, because a 72-seed block flags rows by noise alone: the released game against its own second block of seeds differed by +19 % and +22 % in armies stranded). At stage 2p, of the five rows that had been out of the comparison's band, four came back in (West field battles -8.3 %, intercepted -8.6 %, West armies stranded -8.6 %, Rome armies stranded -14.6 %); Rome raids stayed out (+33 %), and the cause is the map, not the rules: the lane Gades - Tingis had no sea cell at 20 px and could not be raided, it has 8 now, and Tarentum - Scodra is twice as long since Tarentum's port moved (those two lanes are 122 of the 171 extra raids in 24 seeds). Later stages (2r, 2t) moved the West and Rome play again. **The final table**, at the branch's tip (stage 2t, 144 seeds a side, the same 20 px baseline, measured before the unit tier prices of the same day were merged in, so that the grid is the only difference): of 38 rows (19 a pack), 29 are within 10 % of the 20 px game and three are out of the band. Rome raids +22.4 % (66.4 to 81.3 a campaign; the two lanes named above). West sieges +17.5 % (6.63 to 7.79 a campaign) and West sieges captured +19.8 % (5.33 to 6.39): about one more siege a campaign in 60 turns, with town captures as a whole at +2.0 %, so a town that fell to an assault at 20 px is more often besieged first; the cause was not looked for (open). Inside the band but moving: West sea battles -14.7 % (29.8 to 25.4), Rome sieges captured +14.6 %, West armies stranded -13.9 %, Rome sieges +11.8 %, West wars +11.7 %, the West's largest faction -10.2 % (13.3 to 12.0 regions). A row is out of the band when its mean lies outside the 20 px mean's 95 % interval and differs from it by more than 15 % (`tools/balance`, the table by the reviewer's `pace.py`).
- **The pins** are recorded in `tools/balance/pins.json` and STATUS "Verification pins" (`rome11`, `west11`). The builders ran them twice and the runs were equal on the merged tree, and the twelve are the same with and without `--warm`. `tests/pack_test.gd` ROME_20 is `f6170341`, `tests/campaign_test.gd` Average `0ff16a5f`, Easy `9860cc17`.

### Speed on the fine grid (2026-11-26)

**A fleet's reach.** `CFleet.reach(st, fl, max_t)` (the selected fleet's shading, rings and port marks; max_t 0 and 10) followed four times the cells at 10 px: 216 ms West and 61 ms Rome on the desktop for the selections `tests/hv_profile.gd` measures (52 and 11 at 20 px), most of it the binary heap of an `Array[int]` and the three mask lookups of every step. Now about 60 ms West and 18 Rome, the same array for every input: a bucket queue on a ring of packed linked lists (a step adds at most a turn's points plus the dearest step, so the ring holds every pending cost); the cells a fleet may not enter (the enemy zones `block_mask` marks, now from `_blockers`, and for a coastal fleet the water beyond `COASTAL_CELLS` of land) are written as -1 into the search's own cost array, from a template built once a pack (`_reach_g0`), so no step reads a mask; the eight steps are unrolled. Why the order of equal costs cannot show: the result is each cell's turn, read from its final cost; the step's new cost never falls as the cost it starts from rises (a step that does not fit the points left costs the next turn's start plus the step, never less than fitting), so Dijkstra's costs are the least over every way in whichever equal-cost cell is taken first. The oracle `tests/fleet_reach_ref_test.gd` keeps the old `reach` and `block_mask` word for word and compares them with the new ones for every fleet of both packs in the six pinned seeds' AI-only campaigns at turns 1 and 30 (turns thinned to keep the run under two minutes), max_t 0 and 10: every array equal (the fleet count is under "Could not verify"). An army's reach (`CGrid.reach`) was left as it was (4 to 8 ms; its own heap and sea lane links would need their own proof). `tests/fleet_reach_time.gd` times the warm-up steps and `CFleet.reach` for every fleet (median of five runs).

**The warm-up in slices.** `CAI.warm_next` had steps of 37 to 65 ms (`CGrid.ensure`), 25 to 61 ms (`CFleet.ensure`) and 45 to 70 ms (the first water field, which built the water steps `_water_tables` first). Each builder now runs a slice at a time: `CGrid.build_step(cells)` (the rows, the regions' cells and crossings, the steps, then the hand-over), `CFleet.build_step(cells)` (the padded grid and open sea, the runs' pass in slices, the distance levels, harbours, costs and coastal components, the hand-over) and `CGrid.water_step(cells)`, a slice being about 8 ms on the desktop (`BUILD_CELLS`, `WATER_CELLS`); the code is the one function's, its locals kept in `_b_` / `_fb_` / `_wb_` statics between slices, and nothing is handed to the tables until the last phase, so a rule that runs between two slices calls `ensure`, which ends the build at once, and sees the same tables. `ensure()` itself is the loop of steps with no budget. The lanes' tables (`CLanes._ensure`) have a step of their own before the first lane. A warm-up step stays on its table until the slice that ends it. Every table (the grid's, the sea's, the water steps, the first water field) hashes the same built at once, through the whole warm-up and after a warm-up stopped at any of a range of steps, as the base built them. No step that is not a sea-lane step is above 16 ms (they were up to 70 ms West and 45 ms Rome). Left above 16 ms: the lane searches and the lanes' tables (`CLanes.lane`, `exit_lane`, `_ensure`; Rome 21 to 29 ms, West 20 to 175 ms, one exit lane, the tables about 60 ms West), in `campaign/clanes.gd`, not changed here.

**What is left on the desktop.** The first End turn on West took 556 ms without the warm-up and 296 ms with it (Rome 467 and 181), measured before the slicing; selecting an army costs 4 to 8 ms. Nothing was timed on a phone (a phone is about five times slower).

### Open

- The owner may prefer Lusitania and Gallaecia as ports (told 2026-11-26): remove the two `-1` entries in `campaign/data/rome_ships.gd` and record the pins again. No view or web code was checked for a dependence on the number of ports.
- The wider merge reach (contact as a disc) has not been looked at on the map by eye; contact ignores land and water between, so two fleets either side of a spit narrower than three cells can merge.
- The Strait of Messina is open to a fleet in one turn at 10 px where the 20 px grid filled it with land (a reading of the cell map; the path was not traced).
- The lane searches and the lanes' tables in `campaign/clanes.gd` are the warm-up steps still above 16 ms; an army's reach (`CGrid.reach`, 4 to 8 ms) is unchanged and its fill is triangulated at every draw; the equivalence oracle samples turns 1 and 30 only; none of the speed numbers were taken on a phone.
- A docked fleet's marker can sit on the garrison's banners where town plans are off. Two map taps snap far (an island or lagoon in Rome, one West place).

### Could not verify

- The oracle `tests/fleet_reach_ref_test.gd` compared 338 fleets according to this file's earlier text and the draft history row, and 334 according to the commit message of stage 2s (334 fleets, 208 with enemy zones in the way, 78 coastal). The code prints the count at run time, so the number was not settled here.
- The first End turn timings (296 and 181 ms with the warm-up) were measured at stage 3b, before the warm-up was sliced; they have not been measured again.

## Sea lanes warm in slices (as built, 2026-11-27)
The warm-up (CAI.warm_next) used to compute each sea lane with one whole A*. Now: CLanes keeps one sliced search in progress (_cur, a Srch holding open list, g, prev and counters); _srch_run(s, n) does at most n expansions in exactly the old order and tie-breaks, so the finished route equals the old one element by element. route_step(a, b, n) drives it; lane_step and exit_step give it the lane's ends. route(), lane() and exit_lane() keep their meaning: whole result in the call; a sliced search of the same route is finished, one of another route is not disturbed (the whole call searches apart). A step for another route finishes the one begun. The lanes' tables (_ensure) are built by _ensure_step(units) in stages (land flood, penalties, open seas) in a Tab object and handed over whole at the end. Slices count work (TAB_UNITS cells, LANE_NODES expansions), never time. No campaign state, no float. campaign/clanes.gd and cai.gd changed (the rules hash moves).

## Tierra Firme merged into Spain (as built, 2026-11-30)

The West pack has seven nations. Tierra Firme had the same army as Spain (without war dogs and culverins), no treaty with it and no identity of its own in the notes, so it is dropped and its seven towns divided (the owner's split): Cartagena, Portobelo and Mompox to Spain (`new_spain`, shown "Spain"), Santa Marta to England, Maracaibo to France, Coro and La Guaira to the Dutch. Regions, lanes, wealth, walls and names do not change. Tierra Firme's armies at Cartagena and Portobelo and its fleets become Spain's; its treasury goes; every table that named it goes to Spain or loses the entry (the war on the Brethren Spain already had). The flota is whole Spain's. Format 12 refuses states of format 11 and below (no migration). Rome's AI styles: Carthage Cautious, the Gallic Tribes Aggressive (the same code reads them as the West's).
