#!/usr/bin/env python3
"""Keeps what a change deliberately removed from docs/STATUS.md and docs/DESIGN.md: every old line (of HEAD) that
tools/docs_check.py would count as missing is appended verbatim, in a fenced block under a heading, to the end of
docs/history/<month>.md. Usage (from the repo root): archive_removed.py docs/history/2026-11.md "Heading text" """
import collections, glob, os, re, subprocess, sys
hist, title = sys.argv[1], sys.argv[2]
REV = sys.argv[3] if len(sys.argv) > 3 else "HEAD"   # the revision whose STATUS / DESIGN is the old text
OLD = ["docs/STATUS.md", "docs/DESIGN.md"]
files = ["docs/STATUS.md", "docs/DESIGN.md"] + sorted(glob.glob("docs/history/**/*.md", recursive=True)) + sorted(glob.glob("docs/design/**/*.md", recursive=True))
union_lines = collections.Counter(); texts = []
for f in files:
    t = open(f, encoding="utf-8").read(); texts.append(t)
    for l in t.split("\n"):
        if l.strip():
            union_lines[l.rstrip()] += 1
union = "\n".join(texts)
HEX = re.compile(r"(?<![0-9A-Za-z])[0-9a-f]{8}(?![0-9A-Za-z])")
keep = []
for path in OLD:
    old = subprocess.check_output(["git", "show", REV + ":" + path]).decode("utf-8")
    lines = [l.rstrip() for l in old.split("\n")]
    counts = collections.Counter(l for l in lines if l.strip())
    seen = collections.Counter()
    for l in lines:
        if not l.strip():
            continue
        seen[l] += 1
        miss = union_lines[l] < counts[l] and seen[l] > union_lines[l]
        if not miss and l.startswith("|") and l[:60] not in union:
            miss = True
        if not miss and any(x not in union for x in HEX.findall(l)):
            miss = True
        if miss:
            keep.append((path, l))
if not keep:
    print("nothing to archive"); sys.exit(0)
s = open(hist, encoding="utf-8").read().rstrip("\n")
s += "\n\n## " + title + "\n\n"
cur = None
for path, l in keep:
    if path != cur:
        if cur is not None:
            s += "```\n\n"
        s += "From `" + path + "`:\n\n```\n"; cur = path
    s += l.replace("```", "'''") + "\n"
s += "```\n"
open(hist, "w", encoding="utf-8").write(s)
print("archived lines:", len(keep))
