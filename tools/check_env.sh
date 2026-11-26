#!/bin/bash
# What a development / release machine needs, one line each: OK, MISSING, or OPTIONAL (not needed for a release).
# usage: tools/check_env.sh      Exit 1 when something required is MISSING. Same environment variables as release_chain.sh.
HERE=$(cd "$(dirname "$0")" && pwd)
R=${SC_REPO:-$(cd "$HERE/.." && pwd)}
W=${SC_WORKTREE:-$HOME/.cache/sc_wt/wt_head}
for d in "$HOME/.local/bin" "$HOME/.local/go/bin"; do case ":$PATH:" in *":$d:"*) ;; *) [ -d "$d" ] && PATH="$PATH:$d" ;; esac; done
bad=0
line() { printf '%-9s %-26s %s\n' "$1" "$2" "$3"; [ "$1" = MISSING ] && bad=1; return 0; }
have() { command -v "$1" >/dev/null 2>&1; }
want=${SC_GODOT_VERSION:-4.7.2}
if have godot; then v=$(godot --version 2>/dev/null | head -1)
	case "$v" in "$want"*) line OK "godot $want" "$v ($(command -v godot))" ;; *) line MISSING "godot $want" "found $v: need $want (stable)" ;; esac
else line MISSING "godot $want" "not on PATH or ~/.local/bin"; fi
tp=$(ls -d "$HOME/.local/share/godot/export_templates/${want}"*stable* 2>/dev/null | head -1)
if [ -n "$tp" ] && ls "$tp" 2>/dev/null | grep -q '^web'; then line OK "export templates" "$tp"
else line MISSING "export templates" "no web template under ~/.local/share/godot/export_templates/${want}.*stable"; fi
gov=$(grep -m1 '^go ' "$R/server/go.mod" | cut -d' ' -f2)
if have go; then g=$(go version | awk '{print $3}' | sed 's/^go//')
	if [ "$g" = "$gov" ] || [ "$(printf '%s\n%s\n' "$gov" "$g" | sort -V | head -1)" = "$gov" ]; then line OK "go >= $gov" "$g"
	else line MISSING "go >= $gov" "found $g (server/go.mod needs $gov; install under ~/.local/go)"; fi
else line MISSING "go >= $gov" "not on PATH, ~/.local/go/bin"; fi
if have blender; then line OPTIONAL "blender (art only)" "present: $(blender --version 2>/dev/null | head -1)"; else line OPTIONAL "blender (art only)" "not installed: only needed to rebuild art"; fi
if have python3; then
	for m in numpy PIL scipy; do python3 -c "import $m" 2>/dev/null && line OK "python3 $m" "" || line MISSING "python3 $m" "pip install numpy pillow scipy"; done
else line MISSING python3 "not installed"; fi
for t in rsync zip unzip timeout sha1sum git; do have $t && line OK "$t" "" || line MISSING "$t" "install it"; done
if [ -n "${DISPLAY:-}" ]; then line OK "display or xvfb-run" "DISPLAY=$DISPLAY"
elif have xvfb-run; then line OK "display or xvfb-run" "xvfb-run found"
else line MISSING "display or xvfb-run" "apt install xvfb libgl1-mesa-dri mesa-vulkan-drivers"; fi
if [ -d "$W/.git" ] || [ -f "$W/.git" ]; then line OK "release worktree" "$W"
else line MISSING "release worktree" "$W (release_chain.sh creates it on the first run)"; fi
[ -d "$R/.godot" ] && line OK "imported project (.godot)" "$R/.godot" || line MISSING "imported project (.godot)" "run: godot --headless --import (in $R)"
b=$(ls "$R"/build/server/scserver 2>/dev/null | head -1)
[ -n "$b" ] && line OK "server binary" "$b" || line MISSING "server binary" "run tools/build_server.sh"
ch=""; for c in chromium chromium-browser google-chrome; do have $c && ch=$c && break; done
[ -n "$ch" ] && line OPTIONAL "chromium (webcheck)" "present: $ch" || line OPTIONAL "chromium (webcheck)" "not installed: only server/cmd/webcheck needs it"
[ $bad = 0 ] && echo "environment OK" || echo "environment has MISSING items"
exit $bad
