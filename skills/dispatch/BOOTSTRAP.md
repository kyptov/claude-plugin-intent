# Bootstrap a project's dispatch preflight

`/dispatch` §1 stops when a project has no dispatch preflight. This is the prompt that ends that
stop. **Paste the block below into a Claude session in the project that needs it** — it states the
contract, not the implementation, so the script comes out shaped by that project's own locks, trunk
and plan template rather than copied from another repo's. When the project's worktrees need setup
beyond an install — a database of their own — the same prompt writes the worktree setup, teardown and
post-rebase refresh scripts the plugin's worktree hooks and land.sh run.

Its sibling is **`../deliver/BOOTSTRAP.md`**, which builds the three `/deliver` mechanics scripts.
A project needs both — each skill stops on its own missing script — and they are independent, so
paste either prompt first or both in one session.

---

```
Build this project's /dispatch preflight script — the deterministic half of the shared /dispatch
skill, which refuses to dispatch without it.

FIRST read .claude/workflow.md (the project workflow declaration): the trunk name, the branch
namespace, where plans live and which template they follow, and any lock or lease files this project
keeps. Everything below comes from there — never from assumption. If that file does not exist, stop
and ask me for those facts, write the file, then continue.

Write one script:

  .claude/scripts/dispatch/preflight.sh <plan-path> [--self <session-id>] [--waitfor <path>]

`--waitfor` is the plugin's skills/dispatch/wait-for.sh; /dispatch always passes it. Read that
script's header before writing this one: it is the wait-for half of this contract.

CONTRACT — the exit code is the interface; the skill routes on it, so these numbers are fixed.

  10  A landing is in flight (this project's land lock, if it has one).
  11  The main-checkout edit lease is held by ANOTHER session and is still fresh (the declaration or
      the guard hook names the idle threshold; default 45 minutes). EXCLUDE the caller's own lease —
      resolve the caller's session id from --self, else from CLAUDE_PID via
      $CLAUDE_CONFIG_DIR/sessions/<pid>.json. A cockpit blocked by its own lease is a false stop.
      Print the holder and the idle minutes: staleness must be computed, not eyeballed.
      If this project has no such lease file, say so and skip — do not invent one.
  13  The main checkout is dirty. A worktree branches from the trunk, so uncommitted work here would
      be silently excluded from the run AND left behind. List the paths.
  20  `## Handoff` is missing or unrecognised. A line still carrying `<` or `|` is a TEMPLATE
      PLACEHOLDER, not an answer, and must be rejected the same as a missing one. Valid values are
      whatever the plan template lists (both | dispatch | deliver | nothing).
  12  An unlanded branch OVERLAPS this plan's files. This is the part with the real value, and it is
      a set intersection, not a judgement:
        - the plan's paths: the template says where — a `- Files:` line per slice, in backticks, or
          that project's equivalent. Skip placeholder tokens (anything starting with `<`).
        - each unlanded branch: every ref under the branch namespace that is ahead of the trunk, and
          `git diff --name-only <trunk>..<branch>` for each.
        - overlap = exact path equality, or either path is a directory prefix of the other.
      An overlapping branch BLOCKS (12) — two runs editing one file is the interleaving the whole
      pipeline exists to prevent. A non-overlapping unlanded branch is REPORTED and does NOT block:
      blocking a wave over an unrelated branch is a real cost.
      If the plan names no paths at all, print a WARN saying the test cannot run, report every
      unlanded branch, and block nothing.
  0   Clear to dispatch. Print the handoff value on the way through — the skill reads it from here
      rather than re-parsing the plan.
  64 usage · 65 not a git repo · 66 no such plan.

Check them in that order, cheapest first, and print one PASS/BLOCKED line per check so the pane
reads as a checklist.

WAIT VERDICT — 10, 11, 12 and 13 are blocks another SESSION can hold, and two cockpits blocking each
other (one holds the lease or dirty paths, the other's unlanded branch overlaps the first's plan)
deadlock if each asks the operator to wait for the other. So on each of those four blocks, before
exiting, call the helper and print its stdout verbatim:

  "$waitfor" check --self "$self" --resource <r> --lock <land lock dir> --trunk <trunk> \
                   [--lease <lease file> --lease-idle <minutes>]
      <r>:  10 → land-lock · 11 → lease · 12 → "branch <first overlapping branch>" · 13 → dirty-checkout
      --lease/--lease-idle: only if this project has a main-checkout lease file (the declaration or
      its guard hook names it); 13 needs it too — the lease holder is who the dirty paths belong to.

Its first line is `VERDICT CLEAR|WAIT|YIELD|FIX …`; the skill routes on that word. Then:
  - CLEAR on a block means the block is already gone (the helper removed a dead session's lease, or
    the holder released between your check and its): carry on to the next check, do not exit.
  - anything else: exit with the block's own code, unchanged. The verdict travels in the output, so
    no new exit code is needed.
On exit 0, run `"$waitfor" clear --self "$self"` (drops a wait record left by an earlier blocked try)
and print `VERDICT CLEAR`. Exit 20 and the usage codes print no verdict: no session holds them.
With no `--waitfor` (or a missing file), print no VERDICT line at all — the skill reads a block
without one as "this preflight cannot check for wait cycles" and stops.

RULES:
- macOS /bin/bash 3.2: no arrays under `set -u`, no mapfile. Use `set -uo pipefail`.
  Nested inside `$( … )`, a case pattern needs a leading `(` — `case $x in (a|b) … ;; esac` — or
  bash 3.2 mis-parses the closing paren and dies with a syntax error. The overlap loop hits this.
- Resolve the repo from the git COMMON dir, not `--show-toplevel`, so the script gives the same
  answer called from a worktree as from the main checkout.
- A `while read` loop runs in a subshell, so its verdict cannot reach the caller as a variable —
  capture its output and decide from the text.
- Every non-obvious line gets a comment saying WHY, in the declaration's own terms. This script is
  read cold by an agent that has never seen it.
- Read-only, apart from what the helper does: it inspects, it never writes, locks, commits or
  launches anything itself. The helper writes the session's wait record under .claude/waits/ and, on
  YIELD, deletes that session's own lease — that is the release the verdict reports.

ALSO, only if this project's worktrees need more than a dependency install and a `worktree:sync`
package script to be gateable — a database of their own, a port, a generated env file — write the
scripts the plugin's worktree hooks and land.sh call:

  .claude/scripts/dispatch/worktree-setup.sh <worktree>     run from the main checkout, after
      `git worktree add`, before the run's first turn. It replaces the default (install inferred from
      the lockfile, then `worktree:sync`), so it does the install and the sync too. Exit 0 = the
      worktree is ready; anything else fails the dispatch, and the hook then runs the teardown below
      and removes the worktree. Print progress to stdout freely — the hook routes it to stderr.
  .claude/scripts/dispatch/worktree-teardown.sh <worktree>  run inside the worktree just before it is
      removed: by land.sh after a landing, and by the plugin's worktree-remove.sh for a run that
      ended with nothing on its branch.
      It must be idempotent and must tolerate a half-built worktree (a setup that failed midway).
  .claude/scripts/dispatch/worktree-refresh.sh <worktree>   run inside the worktree by land.sh after
      every successful rebase, before the gates: bring what setup provisioned up to the new base —
      re-migrate the worktree's database, re-run codegen, reinstall when the lockfile changed. Exit 0 =
      ready to gate; anything else fails the landing as red (land.sh exit 21), branch kept. It must be
      safe to run when the rebase brought nothing in.
  Everything setup writes into the worktree must be gitignored (an untracked file is a dirty worktree
  to land.sh). Every per-worktree resource is named FROM THE WORKTREE PATH, so the teardown can find what the
  setup made without any state of its own, and two worktrees never share one.

THEN wire it up:
1. .claude/workflow.md gains a row for each script in the "Scripted mechanics" section (create the section if
   the /deliver bootstrap has not already), with its exit codes, plus a pointer line under whatever
   section lists what the generic skills read.
2. The worktree-sync allow-list carries .claude/scripts/ if it does not already.
3. .gitignore it alongside the other mechanics scripts if you keep them untracked — an untracked
   path makes `git status --porcelain` non-empty, which is how the dirty check above (13) and the
   landing step both read "dirty worktree", so an untracked script would block on itself.

FINALLY prove it works, and show me the output — do not just tell me it is written:
- if you wrote the worktree scripts: setup on a throwaway worktree leaves it gateable, refresh after
  a commit on the trunk that adds a migration leaves it gateable on the new base, teardown removes
  every resource setup made, and teardown run twice exits 0;
- a dirty main checkout -> 13;
- the plan template's placeholder Handoff -> 20, and a real `Auto: **dispatch**` -> passes;
- an unlanded branch touching a path the plan names -> 12, and one touching nothing it names -> 0
  with the branch reported. Build that fixture branch with plumbing — `git commit-tree` against a
  temp `GIT_INDEX_FILE` — so the working tree is never touched.
- the crossed blocks, with two fixture sessions: start two `sleep 600` processes and write a
  registry file for each into a temp dir, `{"pid":…,"sessionId":"older"|"younger","startedAt":
  1000|2000,"procStart":…}`. Take both values from the plugin's scripts/proc.sh (next to skills/ in
  the plugin; it handles macOS and Windows Git Bash alike): pid = `proc.sh native $!`, procStart =
  `TZ=UTC proc.sh started <that pid>`. Then run with
  WAITFOR_SESSIONS_DIR=<that dir>. Give "younger" a fresh lease and "older" the overlapping fixture
  branch (`git config branch.<b>.workflowSession older`). `--self older` -> 11 + VERDICT WAIT;
  `--self younger` -> 12 + VERDICT YIELD, and the lease file is gone; `--self older` again -> past
  the lease check (VERDICT CLEAR on it).
Delete every fixture, branch, record (.claude/waits/) and process you made.
```
