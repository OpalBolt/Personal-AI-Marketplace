# Personal-AI-Marketplace

Skills and agents shared across AI tools via `link.sh`. This glossary fixes the
language shared by the skills and the orchestrator pattern so skills, agent
prompts, and docs use one word per concept.

## Language

**Model roles**:
The three model slots a run resolves once, before it starts: **work**
(implements slices), **fallback** (the net), **review** (verdicts). One
startup question picks a preset; the catalog names all three. Never
resolved mid-run.
_Avoid_: model map, model mapping

**Orchestrator**:
The primary agent that runs a topic's slices — up to the worker cap in
flight — unattended. Owns git, commits, triage, and the status prints. Never
implements or reviews itself.
_Avoid_: runner, agent-in-charge

**Topic dir**:
A directory (under `.scratch/`, gitignored) holding one effort's slice files
and an optional `plan.md`. The orchestrator's input path. A fully approved
run renames it to `<topic>-DONE`; discovery ignores those.
_Avoid_: plan dir, AI_PLAN_DIR, plans dir

**Slice**:
One numbered file in a topic dir naming its files in scope, goal, context,
acceptance criteria, and `Blocked by` (the slices it depends on).

**Worker**:
Leaf subagent that implements exactly one slice or one fix spec. Touches only
its lane, never runs git, never runs the full test suite.
_Avoid_: fixer (a fix is the worker re-dispatched with a fix spec)

**Reviewer**:
Leaf subagent that judges one slice in its Worktree, before Merge-back, and
confirms the tests. Never edits files; findings go back to the worker as a fix
spec.
_Avoid_: code-review sub-agent

**Verdict**:
The reviewer's closed-set reply: `approve` or `issues` (each with file, what,
suggested fix, severity `must-fix` or `nit`).
_Avoid_: review report, findings list

**Canary**:
The check the orchestrator runs after every child dispatch, comparing the
child's telemetry against the trip signals.
_Avoid_: health check, gate

**Lane**:
The set of files a slice names as in scope. Two slices whose lanes intersect
never run at the same time — the scheduler serializes them.
_Avoid_: file scope, ownership

**Ready set**:
The slices whose `Blocked by` are all done and whose lanes are disjoint from
every in-flight slice. What the scheduler dispatches from.
_Avoid_: available slices, unlocked slices

**In flight**:
Dispatched but not yet approved and merged. A slice's worktree lives exactly
this long.
_Avoid_: running, active slice

**Worktree**:
A linked git worktree at `.scratch/worktrees/<topic>-<run-id>/<slice-slug>`,
branched at dispatch. The run-id keeps repeated topic names from colliding.
One slice's isolation: its own HEAD, index, and tree for trust runs. Removed
when the slice closes.
_Avoid_: branch, checkout, clone

**Branch point**:
The main checkout commit a Worktree branches from. A slice's Evidence diff
starts there, so main's later commits stay out of it.
_Avoid_: fixed point, base

**Evidence**:
The per-slice file holding the trust-command output and the slice's diff from
its Branch point, built in the Worktree. The reviewer's required reading.
_Avoid_: report, proof

**Merge-back**:
The orchestrator moving a worktree's slice commits into the main checkout,
only after the reviewer approves — fast-forward when main never moved, a merge
commit when slices interleaved. The orchestrator runs all git; workers still
never do.
_Avoid_: combining, integrating

**Trip**:
A canary signal firing on a child.
_Avoid_: failure, alert

**Budget**:
The soft call limits written into a worker spec — first edit within 20
calls, stop and report blocked at 40. The worker reads them; nothing
enforces them.
_Avoid_: limit, cap (that is Hard caps)

**Hard caps**:
The wall-clock and turn limits the orchestrator sets on every child
dispatch. The harness enforces them; hitting one ends the child as blocked.
_Avoid_: timeout, budget

**Fallback**:
The run's safety net. A tripped role switches to it, one-way, for the rest
of the run — whichever role tripped. When all roles share one model there
is no net: one retry on the same model, then the run stops.
_Avoid_: relief model, backup model

**Catalog**:
A `models.json` file in the orchestrator skill's harness dir (`pi/`,
`claude/`, …), one per harness, holding named presets — each naming the
three model roles, ids optionally suffixed `:thinking`. Read at startup
to build the model question.
_Avoid_: model list, model map

**Session log**:
The record a harness keeps of one session, in the harness's own location
and format. The retro skill's primary source; the session script locates
it, the agent reads it for the narrative.
_Avoid_: transcript, history file

**Session script**:
`session.py` in a harness dir, one per harness, same contract everywhere:
the default mode prints a **facts block** — identity (path, started,
duration, models), usage (turns, messages, calls, tokens, cost, errors),
a per-tool table, anomalies (identical repeated calls, biggest outputs) —
for the newest session of the repo cwd (Pi: the running session); `-l`
lists sessions by recency; `all` in place of the repo dir surveys every
repo, and every facts block carries a `repo:` line. Numbers only; findings
stay with the agent.
_Avoid_: log parser, telemetry script

**Harness dir**:
A `<harness>/` directory next to a skill (e.g. `pi/`, `copilot/`), holding
that harness's `HARNESS.md` and harness scripts. A skill stays generic;
every harness fact lives in its harness dir. A harness without one uses
the fallback the skill names.
_Avoid_: tool dir, platform folder

**Effort**:
One line of work in a repo — a manual stream or one orchestration run.
Tiers cap how many efforts may be live at once; the `github` tracker
files one issue per effort.
_Avoid_: stream (unqualified), task, project

**Tier**:
The concurrency contract a repo runs at — `solo`, `orchestrated`,
`concurrent` — recorded in its `AGENTS.md` Workflow line. Set and moved by
the `onboard-repo` skill.
_Avoid_: level, mode, weight

**Main open** / **Main protected**:
The Workflow line's branch-protection field. `main open`: commits land
on `main` directly. `main protected`: main is human-gated — agents land
work on branches, humans merge. `solo` and `orchestrated` are always
`main open`; `concurrent` picks, set by the `onboard-repo` skill.
_Avoid_: protected main, PR-protected

**Tracker**:
Where a repo's issues live: `scratch` (local `.scratch/` files, the
default) or `github` (one issue per effort, opt-in).
_Avoid_: issue tracker backend, backend

**projectinfo**:
The untracked `.scratch/projectinfo.md` behind the Workflow line: commands,
paths, token source, skill-version stamp.
_Avoid_: project info file, settings file

## Pre-commit

**Block**:
A per-language YAML fragment in `setup-pre-commit` holding the hooks for one
language. The assembler unions blocks into a repo's single
`.pre-commit-config.yaml`; no one hand-edits that file.
_Avoid_: preset, template, profile

**Pin**:
The exact version a hook is locked to — a `rev:` for a framework hook, an image
tag for a container hook. `pre-commit autoupdate` bumps `rev:`s; the pin check
reports image tags. Nothing bumps both.
_Avoid_: version, lock

## Presentation

**Light tier**:
Terminal presentation for a running app, in the `tui-design` skill. Output
only. Input is a one-shot prompt. Partial redraw is the default, and
full-screen redraw is gated. The default tier.
_Avoid_: simple mode, basic CLI

**Full tier**:
A key-driven terminal app, in the `tui-design` skill, with views, focus,
and state that outlives a key press. Used only when asked for, or when the
task needs all three.
_Avoid_: rich TUI, interactive mode

## Tokens

**Minting secret**:
The long-lived credential that mints session tokens: a GitHub App private
key, or the equivalent on another SCM. Lives in Bitwarden
and never enters the sandbox.
_Avoid_: PEM, app key, master key

**Session token**:
The short-lived token minted from a minting secret and handed to the
sandbox. The only token an agent ever sees.
_Avoid_: token (unqualified), access token, PAT

**Refresher**:
The owner-side loop that re-mints the session token before it expires. It
runs outside the sandbox for as long as a session needs a token.
_Avoid_: token loop, daemon, watcher

**SCM**:
The kind of git hosting platform a repo lives on: GitHub, GitLab or Forgejo.
It picks the recipe.
_Avoid_: forge, platform, provider

**Host**:
The SCM instance a remote points at, named by hostname (`github.com`,
`git.example.org`). One SCM has many hosts.
_Avoid_: server, origin, instance

**Recipe**:
The per-SCM piece of `token.sh`: one file that knows how that platform
mints and revokes a session token. One recipe per SCM.
_Avoid_: plugin, driver, adapter

**Token source**:
The `projectinfo` line that decides whether the Launcher mints: `none` (the
default) or `scm-token`. Any other value fails closed, so there is no mint.
_Avoid_: token provider, credential source

**Launcher**:
The owner-side command that starts a coding agent under nono for a repo:
`hag`, tracked in this repo. It mints before the agent starts. The agent never
runs it.
_Avoid_: wrapper, start script
