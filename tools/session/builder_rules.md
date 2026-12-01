## Hard rules (they override anything else in this brief)
- Every shell command starts with its own `cd` into your worktree (the shell's directory resets between commands).
- Work only in your worktree; write scratch files and logs only under your output directory (never /tmp).
- Never run `git stash`, `git checkout`, `git reset`, `git commit`, `git worktree` or `git clean`. The only `git add` allowed is
  `git add -N <a new file of yours>` (so the patch holds it). You do not commit: you leave a patch file. Never touch the main repository at /home/ggiordano/Documents/git/strategic_command, nor the worktree
  `~/.cache/sc_wt/wt_head`, nor any other worktree than yours.
- Never touch ports 8060 or 8443, the directories `build/` or `data/`, or the file `data/invite_key` (never print it). If you
  need a scratch server, use a port from 8079 up.
- Do not kill processes that are not yours: no `pkill -f`, no `killall`. No `sleep` and no polling loops: run each command in
  the foreground with a `timeout` and read its output file afterwards.
- No `rm -rf` on a path held in a variable.
- Other agents may be running tests on this machine: tests may be slow. Use `-j 2` with
  `tools/run_tests.sh`. A test that times out once may be run once more alone before you call it a failure.
- One verification pass: run the listed tests once at the end (and single tests as you need them while building). Do not
  run the whole suite repeatedly.
- Do not edit anything under `docs/`. Write the doc drafts to the file named below; the main session merges them.
- Keep the change small and inside the scope below. If you find something else that is wrong, note it in the report and
  leave it.
- Stop and hand back before your context passes about 170k tokens, saying what is done and what is not.
- The project's own rules are in `CLAUDE.md` at the worktree root: read it first (it is short). Nothing in this brief
  changes `sim/` or `campaign/` unless it says so; if you find you would need to, stop and report instead.

## Setup and tools
- First command: `cd <WT> && timeout 1800 godot --headless --path . --import > <OUT>/import.log 2>&1; echo rc=$?`
  (several minutes; tests need the imported assets. rc 0 or a few warnings is fine.)
- The script check (REQUIRED on every .gd file you changed or added, before you hand back; it is the project's strict check, every
  warning raised to an error, and the release gate runs it): `cd <WT> && TMPDIR=<OUT> timeout 900 tools/check_scripts.sh <path1.gd> <path2.gd> ...; echo rc=$?`
  (paths from the worktree root). It must print only its clean line and rc=0. A plain `godot --check-only` is NOT enough: it lets
  through warnings the strict check refuses (a parameter that shadows a member variable, an unused variable or parameter, an
  integer division, a narrowing conversion). Report its output line in your hand-back.
- Tests: `cd <WT> && SC_TEST_OUT=<OUT>/tests tools/run_tests.sh -j 2 --only=a,b` (headless; a window-only test prints SKIP) and
  `... tools/run_tests.sh --window -j 2 --only=a,b` for the window-only ones (a display is available). The last line is
  `RESULT: PASS|FAIL (n of m)`; logs are `<OUT>/tests/<name>.head.log` or `.window.log`. Known failures that are not yours:
  `menu_test`, `campaign_input_test` (listed in tests/known_failures.txt).
- A single test script by hand: `cd <WT> && timeout 600 godot --headless --path . -s tests/<name>.gd > <OUT>/<name>.log 2>&1`
  (drop `--headless` for a test that needs a window).
- `docs/STATUS.md` and the design docs have very long lines: never `cat` them. Use `grep -n "<words>" <file> | cut -c1-600`.

## What you hand back
- The patch: `cd <WT> && git add -N <each new file> && git diff --binary HEAD -- . ':!*.uid' > <OUT>/<TAG>.patch`
  (check with `grep -c "^diff --git" <OUT>/<TAG>.patch` that every file you changed or added is in it).
- `<OUT>/docs.md`: three drafts in the project's plain style (see the neighbouring lines in docs/STATUS.md for the tone: what
  was wrong, what it does now, the functions by name, the tests with their counts, then "Open:" with what is left):
  (1) one STATUS bullet beginning `- <Title> (<date from date +%F>, landed, view only; <design file> "<section title>"): `;
  (2) a design section in markdown with its `## ` heading, and the name of the docs/design file it belongs to;
  (3) one history table row `| <date> | **<Title>** (<files>; <design section>). <text> |`.
- Your final message (under 60 lines): what you built, file by file; the test results with their counts; anything you
  could not do or chose not to do, plainly; the new files; anything you noticed outside the scope.
