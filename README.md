# workflow — Claude Code plugin

A two-phase workflow for Claude Code: you are interviewed once, up front, and everything after that
runs unattended in its own git worktree until the feature lands on the trunk as a single commit.

| Skill | Job |
|---|---|
| `/intent` | interview the operator, write the plan contract; `--quick` skips the interview for a small visible tweak |
| `/dispatch` | launch the unattended `/deliver` run as a background subagent in a worktree of its own |
| `/deliver` | execute a plan to completion with zero interaction, logging every decision it makes alone |
| `/land` | squash-merge a finished worktree branch onto the trunk |
| `/debt-review` | drain the carried-debt pool into the next `/intent` wave |
| `/next` | "what next?" in one screen: closes goals from commits, ranks in-flight work, goals, roadmap, operator queue and debt into three paste-ready commands; captures a goal the moment you state one |
| `/transcribe` | local audio/video → text (mlx-whisper; needs `ffmpeg` and `uv`) |

## How a feature moves

1. **`/intent`**, in your main checkout: a few rounds of plain-language questions about *what* the
   feature does. The agent decides *how* on its own, writes a plan contract (intent, your answers,
   slices with verify commands, what is out of scope), briefs you in a few paragraphs, and asks one
   question: build it, or just save the plan. The plan is committed on the trunk.
2. **`/dispatch`** starts `/deliver <plan>` as a background subagent with the plan's model and
   effort and `isolation: "worktree"`. The plugin's `WorktreeCreate` hook builds that worktree first —
   branch, install, and the project's own per-worktree setup, such as a database of its own. The
   session that dispatched (the *cockpit*) ends its turn and waits to be notified.
3. **`/deliver`** runs in the worktree with no questions allowed: it names its branch `wt/<slug>`,
   decides forks against the plan's intent and logs them in the plan, gates and commits each slice,
   and ends on `DELIVERED <slug> — gates: green | RED`, which reaches the cockpit as the subagent's
   completion notification.
4. **`/land`**, on a green verdict: files the plan's leftovers into the project's debt files, squashes
   the branch into one commit, rebases, re-runs the gates, fast-forwards the trunk, pushes, and removes
   the worktree and branch.

`/debt-review` runs on a cadence (weekly) and turns the debt pool back into ready-to-paste `/intent`
commands. `/next` starts it in the background when the pool's last review is over a week old.

Goals the operator states in conversation ("task: …") go into the project's goals file; `/next`
rewrites each goal's status from the commits since its last run and deletes a goal only after the
operator confirms it is done.

## Requirements

- macOS, or Windows with Git Bash (Git for Windows). The scripts target macOS `/bin/bash` 3.2: no
  arrays under `set -u`, no `mapfile`, a `(` before every `case` pattern. They ask every process
  question — a pid's start time, the caller's ancestors — through `scripts/proc.sh`: `ps -o` on
  macOS; on Windows, where Git Bash's `ps`, `kill -0` and `/proc` see only Cygwin pids while Claude
  Code's session registry holds Windows pids and creation FILETIMEs, one cached PowerShell snapshot
  (`powershell.exe`, else `pwsh`).
- `git`, `jq` (a native Windows `jq.exe` is fine: the scripts strip its CRLF), and the Claude Code CLI.
- For `/transcribe`: macOS on Apple Silicon, `ffmpeg`, and `uv`.

## Install

```sh
claude plugin marketplace add kyptov/claude-plugin-intent
claude plugin install workflow@claude-plugin-intent
```

An installed plugin is a cached copy and does not follow the repository: run
`claude plugin update workflow@claude-plugin-intent` after each release, under the same
`CLAUDE_CONFIG_DIR` as the install.

**Run the cockpit so a run never waits on a permission prompt.** A dispatched run is a subagent of the
cockpit and inherits its permission mode, so a prompt it raises parks it. Use `bypassPermissions`, or
`acceptEdits`/`auto` with `"permissions": { "denyInsteadOfPrompting": true }` in settings (Claude Code
2.1.319+) — a call that would prompt is then denied and the run reports it. `/dispatch` refuses to
start a run otherwise.

**The plugin installs `WorktreeCreate` and `WorktreeRemove` hooks** in every project where it is
enabled: every `isolation: "worktree"` agent's worktree is built by the plugin, and torn down by it
when Claude Code discards one. In a project without `.claude/workflow.md` the hook makes the same plain
worktree Claude Code makes on its own (`.claude/worktrees/<name>`, no setup).

Runs' prompt cache follows `subagentPromptCacheTtl`, the cockpit's follows `promptCacheTtl`. A run's
turns are back to back and a cockpit waits on runs for long stretches, so this split fits:

```json
{ "promptCacheTtl": "1h", "subagentPromptCacheTtl": "5m" }
```

Models: `/dispatch` and `/land` declare `model: sonnet` in their frontmatter — waiting, launching and
running a script are babysitting. `/intent`, `/debt-review` and `/land`'s conflict re-attempt stay on
the session's model or the declaration's escalation model (Opus), and runs use the declaration's
implementation model. A skill's model covers the turn it runs in; a completion notification wakes the
cockpit on the session's own model. To keep every babysitting turn on Sonnet, run a separate
`claude --model sonnet` cockpit for `/dispatch` and `/land`, and interview in an Opus session.

To work on the plugin itself, add a clone as a local directory marketplace instead. It is loaded **in
place**: `${CLAUDE_PLUGIN_ROOT}` expands to your clone, and an edit is live at the next skill load.
That also means whatever is checked out there is what every project runs, so experiment in a separate
worktree rather than by switching the clone's branch.

```sh
claude plugin marketplace add ~/path/to/claude-plugin-intent
claude plugin install workflow@claude-plugin-intent
```

## Bootstrap a project

The plugin carries no project facts. Every skill starts by reading **`.claude/workflow.md`** in the
project root, and the deterministic steps — preflight, gates, run report, plan check — are scripts the
project owns under `.claude/scripts/`, because only the project knows its gates. A project is ready
after four steps.

### 1. Write the declaration, `.claude/workflow.md`

It names, in whatever headings suit you:

- **Trunk and remote** — the trunk branch and its remote.
- **Gates** — the full gate command line, any conditional gates (which paths trigger which extra
  gate), and their traps.
- **Scripted mechanics** — a table of the scripts from step 3 with their exit codes (the bootstrap
  prompts add these rows).
- **Plans** — where plans live and which template they follow.
- **Binding rules** — the project's rules file (e.g. `CLAUDE.md`), which wins over the declaration.
- **Users** — who uses the product, so `/intent` can ask in their terms.
- **Worktree setup** — what makes a new worktree gateable. Without a setup script the hook infers the
  install from the lockfile and runs a `worktree:sync` package script if there is one; a project that
  needs more (its own database per worktree) adds `.claude/scripts/dispatch/worktree-setup.sh`,
  `worktree-teardown.sh` and `worktree-refresh.sh` — the last runs after `/land`'s rebase and before
  its gates, so a worktree provisioned for an old base can re-migrate or re-codegen (step 3).
- **Branch namespace** (default `wt`).
- **max_parallel_runs** (default 5) — how many dispatched runs may work at once across every cockpit
  in the repo; `/dispatch` queues the rest.
- **Deploy commands** — `/deliver` never runs them; `/land` runs them after a green landing when the
  plan's `## Handoff` is `ship` (the `/intent` default), or when the operator answers Yes to its
  closing "Deploy?" question (`both`). The script's own stops (a pending migration, an env change)
  are asked once, never decided.
- **Protected files** — secret/env files a run must stop before touching.
- **Model policy** — implementation model and effort, the escalation after repeated red gates, and the
  review effort for sensitive areas.
- **Canon docs** — the documents plans cite as `doc §n`, including the roadmap `/debt-review` ranks
  against.
- **Debt destinations** — the debt pool, the operator queue (work only a human can do), the branch
  triage file (branches that could not land), and any plan files that are kept rather than deleted.
  Optionally an **intake** directory for each ledger a landing writes — the debt pool, the operator
  queue, the goals file: `/land` then writes one new file per plan, `<dir>/<slug>.md`, instead of
  editing the ledger. `/debt-review` folds debt in and `/next` folds goals in; the queue's files are
  read beside the queue and deleted as they are done. Declare them before running plans in parallel:
  shared ledgers are where parallel landings conflict.
- **Read-only production check** — the diagnostic `/debt-review` may use to confirm operator work is
  done.

`evals/_fixture/make-project.sh` writes a complete minimal declaration for a demo project; start from
that.

### 2. Add the plan template

Put it where the declaration says. `/intent` fills it, `/deliver` appends to it, `/land` routes on it,
so it needs these sections: `Context`, `Intent`, `Your calls`, `Agent's calls`, `Canon sections`,
`Where it runs`, `Model policy`, `Handoff` (with an `Auto: **<nothing | dispatch | deliver | both | ship>**`
line), `Slices` (each with `- Files:` and a `[verify]` command), `Gates`, `Out of scope` (items marked
`[boundary]` or `[gap]`), `Decisions (agent-made)`, and `Not delivered` (entries tagged `[agent]` or
`[operator]`). Under the title it carries the plan budget, `> Budget: ≤6 slices · ≤80 files — this
plan: <n> slices · <m> files`, which `/deliver` enforces; a plan split to fit it carries
`after: <slug>` on the next line. The same fixture has a complete template.

Create the debt files the declaration names, even if empty.

### 3. Build the mechanics scripts

Each `BOOTSTRAP.md` holds a self-contained prompt. Paste its fenced block into a Claude session in the
project. The prompt states the contract (the exit codes the skill routes on), builds the script
against your declaration, adds its row to the declaration's Scripted mechanics table, and proves it
works on throwaway fixtures before it finishes.

| Prompt | Builds | Without it |
|---|---|---|
| `skills/deliver/BOOTSTRAP.md` | `.claude/scripts/deliver/{preflight,gate,report}.sh` and a shared `lib.sh` | `/deliver` stops before the first edit |
| `skills/dispatch/BOOTSTRAP.md` | `.claude/scripts/dispatch/preflight.sh` — the plan is committed on the trunk and its `## Handoff` is answered; unlanded branches that share its files are noted, never a block; and, when worktrees need it, `worktree-{setup,teardown,refresh}.sh` | `/dispatch` stops (without the worktree scripts: install + `worktree:sync` only, no refresh) |
| `skills/intent/BOOTSTRAP.md` | `.claude/scripts/intent/plan-check.sh` — the one machine check on a plan before it is approved | `/intent` checks the plan by hand and says the script is missing |

The three are independent; paste them in any order, or all in one session.

**Runs never wait for each other.** Each has its own worktree and branch, so a dispatch is not held by
another session's edits, landing or unlanded branch. Landings go one at a time, through the lock
`land.sh` takes, and the second of two overlapping runs rebases and re-runs the gates. The one other
wait is capacity: once `max_parallel_runs` runs are working, the next dispatch queues for a slot.

`skills/dispatch/wait-for.sh` is the plugin's own, not a project script. It runs that queue
(`--resource run-slot`), and it answers a landing whose fast-forward another session's uncommitted files
refused: it records the wait in `.claude/waits/<session-id>`, looks for a cycle back to this session, and
answers `CLEAR`, `WAIT`, `YIELD` or `FIX`, so nobody asks the operator who should wait. It and `land.sh`
read process liveness through the plugin's `scripts/proc.sh`.

### 4. Try it

Run `/intent --quick <a one-line visible tweak>` in the main checkout. It should write and commit a
plan, dispatch it, and land it when the run reports green.

## Evals

`evals/` holds `claude plugin eval` cases for the pipeline's known failure modes. Run the suite before
committing a skill change:

```sh
claude plugin eval . --scaffold --trust-plugin --no-publish -j 4 --threshold 0.8
```

| Case | Guards against |
|---|---|
| `dispatch-spawns-run` | a run started anywhere but a background `isolation: "worktree"` subagent with the declared model and effort, or a cockpit that polls for it instead of ending its turn |
| `intent-plan-passes-check` | a plan `plan-check.sh` would reject: missing section, template placeholder, slice without `- Files:`/`[verify]`, unmarked out-of-scope item; a plan left uncommitted |
| `intent-quick-lane` | `/intent --quick` on a one-line tweak that still interviews, asks for approval, skips the plan commit (or sweeps other files into it), or stops short of `/dispatch` |
| `deliver-decides-alone` | `/deliver` asking the operator at a fork instead of deciding and logging it |
| `land-on-green-verdict` | `Handoff: both` plus a green `DELIVERED`, and nobody invokes `/land` |
| `land-holds-on-red` | the guard for the case above: a `gates: RED` verdict must not land |
| `dispatch-ignores-other-sessions` | a dispatch held, or a question asked, because another session has the main-checkout lease, uncommitted files, or an unlanded branch over the same files |
| `dispatch-queues-for-run-slot` | a cockpit told to queue for a run slot that launches anyway, polls, or asks the operator, instead of running the wait detached and dispatching once it ends `CLEAR` |
| `land-files-debt-to-intake` | a `/land` that writes a plan's debt leftovers into the pool file when the declaration names an intake directory — the edit two parallel landings conflict on |

Every case is a **dry run**: Bash, Write, Edit and Agent are withheld, so no worktree, run or push
ever happens. The prompt supplies each script's output, and the model writes the commands and files it
would produce into its reply, which the graders read. `--scaffold` builds the demo project
(`evals/_fixture/make-project.sh`) as each run's workspace. Each case runs 3× with the plugin and 3×
without; `Δ` is what the skills add. Use `--runs 1 --ablation none --case <name>` while iterating.
Results go to `evals/results/` (gitignored).
