#!/bin/bash
# Release chain (docs/SETUP.md "A release"):
#   tools/release_chain.sh [--dry-run] <full commit hash> <tag>
#   tools/release_chain.sh --rollback
#   tools/release_chain.sh --publish <export dir>   (only the swap: put an existing export live)
# Checks the commit out in the release worktree, imports, runs tools/verify_all.sh (windowed test under
# xvfb-run when there is no DISPLAY), applies the strict gate (tools/release_gate.py: every step must show
# its pass line, the campaign hashes must equal tools/balance/pins.json), exports the web build and swaps it
# into the publish target (copy to <target>.new, <target> -> <target>.prev, <target>.new -> <target>).
# One release at a time (it owns the worktree). Exit: 2 setup / checkout, 3 import, 4 verify, 5 gate, 6 export, 7 publish.
# Environment (all optional):
#   SC_REPO      the repo (default: the one this script is in)
#   SC_WORKTREE  release worktree, created if missing (default ~/.cache/sc_wt/wt_head)
#   SC_OUT       logs and summaries (default ~/.cache/sc_chain): <tag>_summary.txt, <tag>_chain.log, <tag>_export.log, vout/
#   SC_PUBLISH   publish target (default <repo>/build/web)
#   GODOT / GO   explicit binaries (default: PATH, then ~/.local/bin, ~/.local/go/bin)
# --dry-run prints each long step's command instead of running it (no worktree is created or changed).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
R=${SC_REPO:-$(cd "$HERE/.." && pwd)}
W=${SC_WORKTREE:-$HOME/.cache/sc_wt/wt_head}
O=${SC_OUT:-$HOME/.cache/sc_chain}
P=${SC_PUBLISH:-$R/build/web}
P=${P%/}

fail() { echo "CHAIN GATE FAILED: $2"; exit "$1"; }

# --- tools: PATH, then the user-level install dirs
for d in "$HOME/.local/bin" "$HOME/.local/go/bin"; do
	case ":$PATH:" in *":$d:"*) ;; *) [ -d "$d" ] && PATH="$PATH:$d" ;; esac
done
export PATH
if [ -n "${GODOT:-}" ]; then
	d=$(dirname "$GODOT"); PATH="$d:$PATH"
	# the scripts call "godot" by name: make GODOT win when it has another name
	[ "$(basename "$GODOT")" = godot ] || { mkdir -p "$O/bin" && ln -sf "$GODOT" "$O/bin/godot" && PATH="$O/bin:$PATH"; }
fi
if [ -n "${GO:-}" ]; then PATH="$(dirname "$GO"):$PATH"; fi
export PATH

# --- rollback: swap <target>.prev back (three renames; the target is missing for a moment)
publish_swap_back() {
	[ -d "$P.prev" ] || fail 7 "nothing to roll back to: $P.prev does not exist"
	rm -rf "${P:?}.swap"
	mv "$P" "$P.swap" && mv "$P.prev" "$P" && mv "$P.swap" "$P.prev" || fail 7 "rollback rename failed (look at $P, $P.prev, $P.swap)"
	echo "rolled back: $P is now the previous build, $P.prev the one just withdrawn"
	cat "$P/build_stamp.txt" 2>/dev/null
}
# publish_from <export dir>: copy beside, then two renames, keeping the previous build as <target>.prev
publish_from() {
	mkdir -p "$(dirname "$P")"
	rm -rf "${P:?}.new"
	mkdir "$P.new" && cp -a "$1/." "$P.new/" || fail 7 "copy to $P.new"
	[ -s "$P.new/index.pck" ] || fail 7 "copy incomplete"
	if [ -d "$P" ]; then
		rm -rf "${P:?}.prev"
		mv "$P" "$P.prev" || fail 7 "cannot move $P aside"
	fi
	mv "$P.new" "$P" || { [ -d "$P.prev" ] && mv "$P.prev" "$P"; fail 7 "cannot install $P.new (previous build restored)"; }
	echo "published to $P; previous build kept at $P.prev; to roll back: SC_PUBLISH=$P tools/release_chain.sh --rollback"
	cat "$P/build_stamp.txt"
	echo CHAIN_OK
}
DRY=0
if [ "${1:-}" = "--publish" ]; then [ -d "${2:-}" ] || fail 7 "--publish <export dir>"; publish_from "$2"; exit 0; fi
if [ "${1:-}" = "--rollback" ]; then publish_swap_back; exit 0; fi
if [ "${1:-}" = "--dry-run" ]; then DRY=1; shift; fi
[ $# -eq 2 ] || { sed -n '2,6p' "$0"; exit 2; }
C=$1; T=$2
case "$C" in *[!0-9a-f]*|"") fail 2 "give the full commit hash (40 hex)" ;; esac
[ ${#C} -eq 40 ] || fail 2 "give the full commit hash (40 hex), got ${#C} characters"
git -C "$R" cat-file -e "$C^{commit}" 2>/dev/null || fail 2 "no commit $C in $R"
command -v godot >/dev/null || fail 2 "godot not found on PATH, ~/.local/bin (set GODOT=...)"
command -v python3 >/dev/null || fail 2 "python3 not found"
command -v timeout >/dev/null || fail 2 "timeout (coreutils) not found"

# --- display for the windowed input test
XV=""
if [ -z "${DISPLAY:-}" ]; then
	if command -v xvfb-run >/dev/null; then XV="xvfb-run -a -s '-screen 0 1280x720x24'"
	else fail 2 "no DISPLAY and no xvfb-run: the input test needs a window (apt install xvfb, or run with a display)"; fi
fi

mkdir -p "$O/vout"
if [ $DRY = 0 ]; then exec > >(tee -a "$O/${T}_chain.log") 2>&1; fi
echo "release chain: commit $C tag $T"
echo "  repo $R  worktree $W  out $O  publish $P  godot $(command -v godot)  display ${DISPLAY:-xvfb-run}"

# run <label> <command...>: prints the command; runs it unless --dry-run
run() { echo "+ $*"; [ $DRY = 1 ] && return 0; eval "$@"; }

# --- worktree at the commit
if [ ! -d "$W" ]; then
	run "mkdir -p '$(dirname "$W")' && git -C '$R' worktree add -q --detach '$W' '$C'" || fail 2 "cannot create worktree $W"
fi
if [ $DRY = 1 ]; then echo "+ cd $W && git checkout -q --detach $C   (and HEAD must equal the commit)"
else
	cd "$W" || fail 2 "no worktree $W"
	git rev-parse --git-dir >/dev/null 2>&1 || fail 2 "$W is not a git worktree"
	git checkout -q --detach "$C" || fail 2 "checkout"
	[ "$(git rev-parse HEAD)" = "$C" ] || fail 2 "HEAD != commit"
fi

# --- import (a fresh checkout has no .godot)
run "cd '$W' && timeout 900 godot --headless --import > '$O/${T}_import.log' 2>&1 || timeout 900 godot --headless --import > '$O/${T}_import2.log' 2>&1" || fail 3 "import"

# --- verify
S="$O/${T}_summary.txt"
run "cd '$W' && VERIFY_OUT='$O/vout' timeout 7200 $XV bash tools/verify_all.sh '$T' > '$S' 2>&1"

# --- strict gate (the repo's own gate script, the commit's own pins)
GATE="python3 '$HERE/release_gate.py' '$S' --pins '$W/tools/balance/pins.json'"
if [ $DRY = 1 ]; then echo "+ $GATE"; else
	eval "$GATE" || fail 5 "see the lines above; summary $S"
fi

# --- export
run "cd '$W' && timeout 1800 sh tools/export_web.sh > '$O/${T}_export.log' 2>&1" || fail 6 "export (see $O/${T}_export.log)"
if [ $DRY = 0 ]; then
	[ -s "$W/build/web/index.pck" ] && [ -s "$W/build/web/build_stamp.txt" ] || fail 6 "export left no index.pck / build_stamp.txt"
fi

# --- publish: copy beside, then two renames, keeping the previous build as <target>.prev
if [ $DRY = 1 ]; then
	echo "+ rm -rf $P.new; mkdir -p $(dirname "$P"); cp -a $W/build/web/. $P.new/"
	echo "+ [ -d $P ] && { rm -rf $P.prev; mv $P $P.prev; }; mv $P.new $P"
	echo "+ cat $P/build_stamp.txt; echo CHAIN_OK     (dry run: nothing above was executed except the checks)"
	exit 0
fi
publish_from "$W/build/web"
