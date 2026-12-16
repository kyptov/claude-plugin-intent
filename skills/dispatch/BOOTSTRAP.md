# Bootstrap a project's dispatch preflight

`/dispatch` §1 stops when a project has no dispatch preflight. This is the prompt that ends that
stop. **Paste the block below into a Claude session in the project that needs it** — it states the
contract, not the implementation, so the script comes out shaped by that project's own trunk and
plan template rather than copied from another repo's. When the project's worktrees need setup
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
namespace, where plans live and which template they follow. Everything below comes from there — never from assumption. If that file does not exist, stop
and ask me for those facts, write the file, then continue.

Write one script:

  .claude/scripts/dispatch/preflight.sh <plan-path>

It answers one question: is THIS PLAN ready to run? Runs are independent — a worktree, a branch and
resources each — so nothing another session does may stop a dispatch. Do not check, and do not print,
another session's edit lease on the main checkout or a landing in flight: an agent that reads such a
line waits on it. Work is serialised in one place, the landing (the plugin's land.sh and its lock).

CONTRACT — the exit code is the interface; the skill routes on it, so these numbers are fixed.

  13  The plan file is not committed on the trunk exactly as it stands in the main checkout. A worktree
      branches from the trunk, so the run would not find it. Compare that one path against the trunk
      (`git cat-file -e <trunk>:<plan>`, `git diff --quiet <trunk> -- <plan>`) and print the commit
      command. Other uncommitted paths never block: print their count as a NOTE.
  20  `## Handoff` is missing or unrecognised. A line still carrying `<` or `|` is a TEMPLATE
      PLACEHOLDER, not an answer, and must be rejected the same as a missing one. Valid values are
      whatever the plan template lists (ship | both | dispatch | deliver | nothing).
  0   Clear to dispatch. Print the handoff value on the way through — the skill reads it from here
      rather than re-parsing the plan.
  64 usage · 65 not a git repo · 66 no such plan.

NOTES — printed, never an exit code. For each unlanded branch (every ref under the branch namespace
that is ahead of the trunk), say whether it shares files with this plan: the plan's paths are its
`- Files:` lines, in backticks, or that project's equivalent (skip tokens starting with `<`); the
branch's are `git diff --name-only <trunk>...<branch>`; they overlap on exact equality or when one is a
directory prefix of the other. Word an overlap as what it is: both can run, the second to land rebases.

Check in that order and print one PASS/BLOCKED/NOTE line per check so the pane reads as a checklist.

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
- Read-only: it inspects, it never writes, locks, commits or launches anything.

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
   path makes `git status --porcelain` non-empty, which is how the landing step reads "dirty
   worktree".

FINALLY prove it works, and show me the output — do not just tell me it is written:
- if you wrote the worktree scripts: setup on a throwaway worktree leaves it gateable, refresh after
  a commit on the trunk that adds a migration leaves it gateable on the new base, teardown removes
  every resource setup made, and teardown run twice exits 0;
- an uncommitted plan -> 13, an edited but uncommitted plan -> 13, and a committed plan beside some
  OTHER uncommitted file -> 0 with a NOTE;
- the plan template's placeholder Handoff -> 20, and a real `Auto: **dispatch**` -> passes;
- an unlanded branch touching a path the plan names -> 0 with the shared paths in its NOTE, and one
  touching nothing it names -> 0 with the branch reported. Build that fixture branch with plumbing — `git commit-tree` against a
  temp `GIT_INDEX_FILE` — so the working tree is never touched.
Delete every fixture and branch you made.
```
