# Strategic Command

Co-op grand strategy game in Godot 4 (GDScript), web-first: a 2D campaign map and 3D battles. The design is
indexed in `docs/DESIGN.md` (sections in `docs/design/<area>.md`); the short
current state, open items by area and how to run things are in `docs/STATUS.md`
(its dated history is in `docs/history/`). Read STATUS and the design area you
touch before making changes, and keep `docs/STATUS.md` up to date when a
milestone lands or the plan changes (new dated rows go to the top of the
newest `docs/history/<month>.md`).

## Working model

- The main session is for design, architecture and review with the user.
- Delegate code generation and any other subagent or workflow work to a
  subagent, never the main session's model. Model by task (agreed
  2026-10-09, to save budget): **Sonnet** (`model: "sonnet"`, the
  subagent default in `.claude/settings.json`) for builds with a fixed
  brief: data rows, UI and icons, tests, scenario keys, campaign rules
  with a clear spec, doc merges; **Opus** (`model: "opus"`) only for
  changes inside the deterministic sim core (hashed state, snapshots,
  lockstep), AI behaviour work and diagnosis (bisects, probes); **Haiku**
  (`model: "haiku"`) for mechanical runs: harness re-runs tabulated
  before / after, the verify suite, gallery regeneration, STATUS row
  merges from a draft. Balance passes split into a measure-and-report
  task (Haiku) and a change task (Sonnet or Opus); briefs fix the design
  and the numbers so the builder decides little. The measuring is
  `tools/balance` (`measure.py` plan, `table.py` before after; cached by code hash; README
  there): the deciding agent reads its `--json` summary, never battle logs.

## Rules for battle simulation code

- The battle sim must stay deterministic (lockstep networking): integer or
  fixed-point maths only, the sim's own seeded RNG, fixed iteration order, no
  engine physics, no floats in sim state.
- No node per soldier; soldier state lives in packed arrays.
- Live co-op (milestone 5): everything that affects a co-op battle and must
  be equal on both peers lives in the sim or in `sim/lockstep.gd` and is in
  `state_hash()` (sim) or `Lockstep.state_hash()`; it changes only by
  lockstep inputs applied at their frame. Never let the view, the network
  layer or wall-clock time write it. New sim state must also survive
  `BattleSim.snapshot()` / `restore()` (script variables are captured
  automatically; check `tests/lockstep_test.gd` passes).

## Rule for unit rows: every unit says how it fights hand to hand

- Agreed 2026-11-14 (the owner: "I want to figure this idea out for each unit ... if there are new units we keep
  this in consideration"). Melee is formations: a formed line's order is its protection, and a weapon that cannot
  be used at close quarters is a liability. A new or changed unit row is not finished until it states, in the unit
  doctrine table (`docs/design/battle_sim.md` "Unit melee doctrine"), and in the row's data (`mel_kind`, `mel_front`, `mel_street`, `fb_kind`, `fb_pct`, `edge_pct` beside `arm_*`, `ranks_reach`,
  `line_cap` in `sim/unit_types.gd`; `tests/doctrine_test.gd` fails on a row or a table line left blank):
  what the front rank fights with (e.g. musketeers: bayonets), whether rear ranks reach, whether it fights formed
  or in loose order, what it falls back on when its main weapon cannot be used (flanked, disordered, in woods or
  streets) and how well, how it fights in a town's streets (`mel_street`, one of `UT.STREET_KINDS`; the doctrine in streets
  agreed 2026-11-28: shot from cover and a line across the street when charged, pike, spear and sword formed across the
  street, skirmishers and other missile troops loose from cover and falling back, cavalry in column), and what its matching
  figures show (weapon slung, sidearm drawn). Briefs for unit work
  quote this rule.

## Rules for campaign code (`campaign/`)

- Same discipline as the battle sim: the turn resolution
  (`cturn.resolve_turn`) and battle application (`cturn.apply_battle`) are
  pure functions of (state, submissions / outcome); two clients with the same
  inputs must produce the same `CState.state_hash`.
- Integers only, the state's own RNG (`CState.rand`), arrays in index order;
  never iterate a Dictionary in rules code (JSON load does not keep key
  order). The whole state is one JSON-serialisable Dictionary (no floats, no
  bools, string keys); bump `CState.VERSION` when its meaning changes.
- No Nodes or engine time in `campaign/`; the view (`game/campaign/`) only
  reads the state and emits orders.

## Server (`server/`, milestone 4)

- One Go binary (`server/cmd/scserver`) with SQLite (`modernc.org/sqlite`,
  pure Go, no cgo): serves `build/web`, the playtest telemetry endpoint and
  the campaign API. Reference, deployment and operations: `docs/SERVER.md`.
  Go is installed at user level in `~/.local/go` (`tools/build_server.sh`
  finds it); `tools/run_server.sh [port]` runs it. Starting the playtest
  server (port 8060 behind Caddy): `docs/SERVER.md` section 2, quick start.
- **The server never runs game rules.** Clients resolve turns and apply
  battle results with `campaign/` and upload the new state with the version
  it was computed from (compare-and-swap). The server only reads a few
  top-level facts from the state (turn, phase, alive humans, humans in each
  pending battle) for bookkeeping, deadlines and notifications.
- Client side: `game/net/` (API client, seat tokens, one campaign's sync /
  submit / resolve / battle outbox / determinism check, autoload `Net`) and
  `game/campaign/online_ui.gd`. Changing `campaign/` or `sim/` changes the
  rules hash online clients compare; changing the state's meaning needs
  `CState.VERSION` bumped (online campaigns of another version are refused).
- Tests: `cd server && go test ./...`, `python3 tests/online_e2e.py`,
  `server/cmd/webcheck` (headless Chromium against the web export).
