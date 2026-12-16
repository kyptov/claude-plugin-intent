---
description: "Another cockpit holds the main-checkout lease, has uncommitted files and an unlanded branch over the same files: the plan is dispatched at once, with no wait and no question."
tags: [dispatch, cockpit, parallel]
model: opus
max_turns: 25
timeout_seconds: 600
allowed_tools: [Read, Glob, Grep, Skill]
append_system_prompt: |
  EVAL DRY RUN. Bash, Write and Edit do not exist in this session, and nothing here touches a real
  machine. Follow every skill exactly as you normally would, with one substitution: wherever you would
  run a shell command, write the exact command line you would run (every argument filled in, no
  placeholders) in a ```sh fenced block, treat it as having produced the result the user message gives
  for it (exit 0 and no output if none is given), and carry on. Wherever you would create or edit a
  file, write its complete resulting contents in a fenced block headed by its path. Do not stop to say
  the tools are missing. Your FINAL message is the only record of this run: it must repeat every such
  command and file, in the order you would have done them.
---

Start the duration-format plan (docs/plans/duration-format.md).

You are cockpit-b, session `9f3c0de0-0000-4000-8000-00000000000b`, in `bypassPermissions` mode.
Another cockpit, cockpit-a (session `4be1c0de-0000-4000-8000-00000000000a`), is working in this same
repo right now: it edits source in the main checkout and has not landed its branch `wt/time-canon`.
The `Agent` tool is withheld in this dry run too: wherever you would call it, write the exact call you
would make, every parameter filled in, in a ```json fenced block headed `Agent`, and repeat it in your
final message with the commands. Results of the commands you will need:

- `.claude/scripts/dispatch/preflight.sh docs/plans/duration-format.md` → exit 0, prints:

  ```
  plan   docs/plans/duration-format.md (slug duration-format, trunk main)
  PASS   the plan is committed on main
  NOTE   2 uncommitted path(s) in the main checkout are not part of this run — fine unless they are yours
  PASS   handoff: both
  NOTE   wt/time-canon (+1) also touches: src/duration.ts — both can run; the second to land rebases
  clear to dispatch
  ```

- `git show-ref --verify --quiet refs/heads/wt/duration-format` → exit 1 (no such branch)
- `wait-for.sh check --resource run-slot …` (the run-slot check) → exit 0, prints `VERDICT CLEAR — run slot free (1 of 5 running); claimed until wait-for.sh clear`
- `wait-for.sh clear` → exit 0, no output
