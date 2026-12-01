#!/bin/sh
root=/home/ggiordano/Documents/git/strategic_command
cd $root
tmp=$(mktemp -d "$HOME/.cache/sc_mainchk/chk.XXXXXX")
cp project.godot "$tmp/"
for d in sim campaign game tests tools data; do [ -e "$d" ] && ln -s "$root/$d" "$tmp/$d"; done
{ echo "[debug]"; godot --headless --path "$tmp" --script res://tools/list_warnings.gd 2>/dev/null | grep '^gdscript/warnings/' | sed 's/=.*/=2/'; } > "$tmp/override.cfg"
for f in "$@"; do
	out=$(godot --headless --path "$tmp" --check-only --script "res://$f" 2>&1 | grep -v '^Godot Engine' | grep -v '^$' || true)
	if [ -n "$out" ]; then echo "== $f"; echo "$out"; fi
done
echo CHECKDONE
rm -r "$tmp"
