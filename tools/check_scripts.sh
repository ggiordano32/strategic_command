#!/bin/sh
# Parse every script with all default-on GDScript warnings raised to errors.
# Exit 1 on any problem.
#   tools/check_scripts.sh                 every script of the project
#   tools/check_scripts.sh sim/a.gd tests/b.gd   only those files (paths from the repo root, or absolute)
# Prints nothing but the clean line when clean (what agents run on their changed files).
# With no file arguments the scripts are checked in parallel, $SC_CHECK_JOBS at a time (default 6); the problems are printed
# in the order of the file list, not of the jobs' finishing. With file arguments: one after the other, as before.
# (A --check-only run writes nothing into the scratch project: no .godot, no cache, so parallel runs share it safely.)
#
# The warnings-as-errors settings go into an override.cfg of a scratch copy
# of the project (a temporary directory holding project.godot and symlinks
# to the source directories), never into the real project: an override.cfg
# there would turn warnings into errors for every other Godot process
# running in this checkout meanwhile (tests, other agents).
set -e
cd "$(dirname "$0")/.."
root=$(pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/sc_check.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
cp project.godot "$tmp/"
for d in sim campaign game tests tools data; do
	[ -e "$d" ] && ln -s "$root/$d" "$tmp/$d"
done
{
	echo "[debug]"
	godot --headless --path "$tmp" --script res://tools/list_warnings.gd 2>/dev/null | grep '^gdscript/warnings/' | sed 's/=.*/=2/'
} > "$tmp/override.cfg"
if [ $# -gt 0 ]; then
	files=""
	for a in "$@"; do files="$files ${a#"$root"/}"; done
else
	files="sim/*.gd campaign/*.gd game/*.gd game/campaign/*.gd game/net/*.gd game/custom/*.gd tests/*.gd tools/*.gd"
fi
jobs=${SC_CHECK_JOBS:-6}
[ $# -gt 0 ] && jobs=1
# a job writes its problem lines (if any) to $tmp/out/<its number in the list>, so they print in list order
mkdir -p "$tmp/out"
n=0
list=""
# shellcheck disable=SC2086
for f in $files; do
	n=$((n + 1))
	list="$list$(printf '%06d' $n) $f
"
done
export tmp
printf '%s' "$list" | xargs -r -P "$jobs" -L 1 sh -c 'out=$(godot --headless --path "$tmp" --check-only --script "res://$1" 2>&1 | grep -v "^Godot Engine" | grep -v "^$" || true); [ -n "$out" ] && printf "== %s\n%s\n" "$1" "$out" > "$tmp/out/$0"; exit 0'
fail=0
for r in "$tmp"/out/*; do
	[ -f "$r" ] || continue
	cat "$r"
	fail=1
done
[ $fail -eq 0 ] && echo "All scripts clean (warnings as errors)."
exit $fail
