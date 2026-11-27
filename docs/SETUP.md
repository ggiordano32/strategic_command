# Setting up a machine, and making a release

A new development / release machine (Ubuntu, no graphics card needed) from nothing to a published web build.
`tools/check_env.sh` prints what is there and what is MISSING (one line each); run it after every step.

## 1. Install

- Packages: `sudo apt install git rsync zip unzip python3 python3-numpy python3-pil python3-scipy xvfb libgl1-mesa-dri mesa-vulkan-drivers`
  (`timeout` and `sha1sum` come with coreutils). `xvfb` is the display for windowed tests: `xvfb-run -a -s "-screen 0 1280x720x24" <command>`.
- Godot 4.7.2 stable (the Linux editor binary) as `~/.local/bin/godot`, and the export templates for 4.7.2 unpacked into
  `~/.local/share/godot/export_templates/4.7.2.stable/` (the Web build needs `web_nothreads_release.zip` there).
- Go at the version `server/go.mod` names (1.27.1 now), unpacked to `~/.local/go` (the scripts find `~/.local/go/bin`).
- Optional: Blender (art only: sprites, kit, figures), Chromium (`server/cmd/webcheck`).
- Clone the repo; `git gc` first on the old machine makes the clone small.

## 2. Prepare the checkout

```sh
godot --headless --import          # once per checkout: creates .godot/ (nothing runs before it)
tools/build_server.sh              # build/server/scserver
tools/check_env.sh                 # everything OK?
```

## 3. The script check (the gate for GDScript)

`tools/check_scripts.sh` parses every script with all default-on warnings raised to errors and prints only
`All scripts clean (warnings as errors).` when clean (exit 1 and the problems otherwise). It runs in a scratch copy of the
project, so other Godot processes in the checkout are not affected. With no file arguments it checks `SC_CHECK_JOBS` scripts at a time
(default 6: about 5 minutes instead of 19); with files, one after the other. For a change, check only the files you touched:

```sh
tools/check_scripts.sh sim/foo.gd tests/foo_test.gd     # paths from the repo root, or absolute
```

## 4. A release

```sh
tools/release_chain.sh <full 40-hex commit> <tag>       # about 35 to 40 minutes
tools/release_chain.sh --dry-run <commit> <tag>         # prints each step, runs none of the long ones
tools/release_chain.sh --rollback                       # the previous build live again
```

Steps: worktree at the commit, import, `tools/verify_all.sh` (the windowed input test runs under `xvfb-run` when there is no
`DISPLAY`), the strict gate `tools/release_gate.py` (every step `det cb ct pk bs ls tut suite inp` must show `RESULT: PASS`: `suite` is the whole headless `tools/run_tests.sh` run, started after the script check and beside determinism_test and the campaign sims; `cb ct pk bs ls tut` are made from the suite's own lines for those tests (a line that is not PASS fails), the
script check its clean line, every campaign hash on the `== sim*:` lines must equal `tools/balance/pins.json`; a missing,
empty or failed line fails the chain and is named), web export, then the swap. The log is `<out>/<tag>_chain.log`, the
verify summary `<out>/<tag>_summary.txt`; the last lines are the build stamp and `CHAIN_OK`. Test the gate:
`tools/test_release_gate.sh`.

The publish copies the export to `<target>.new`, renames the live folder to `<target>.prev` (replacing an older one) and
`.new` to the target. Two renames: a client sees a whole old or a whole new build. The game server reads files by path and
reloads on size / mtime change, so it picks the swap up without a restart; do the swap between turns anyway.

Environment (all optional): `SC_REPO` (default: the repo the script is in), `SC_WORKTREE` (`~/.cache/sc_wt/wt_head`, created
if missing; the chain owns it, one release at a time), `SC_OUT` (`~/.cache/sc_chain`), `SC_PUBLISH` (`<repo>/build/web`),
`GODOT`, `GO`.

Balance runs (`tools/balance/measure.py`) default to as many Godot processes as cores - 2, capped by free memory
(0.6 GB each, 4 GB kept free).

## 5. What lives outside the repo (copy by hand to a new machine)

| What | Where | Why |
|---|---|---|
| The state log and plan queue (builds, owner decisions, the parked next set) | `~/.cache/sc_plans/` | not in git; losing it loses the decisions |
| The figure build cache (intermediate frames of the 3D figures) | `~/.cache/sc_fig3d/` | `tools/sprites/export_fig3d.py` needs it; the frames are not kept anywhere else |
| `data/` of the checkout: `invite_key` and the campaign database `campaigns.db` | `<repo>/data/` | ignored by git; never commit or print the key; copy `campaigns.db` only with the server stopped |

Also not in git: unmerged worktrees under `~/.cache/sc_wt/` (push their branches first) and the Hunyuan environment
(`~/.venvs/hunyuan`, GPU only, not for the VM).
