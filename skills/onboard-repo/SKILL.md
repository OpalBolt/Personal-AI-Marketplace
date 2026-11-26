---
name: onboard-repo
description: Set up a repo's workflow settings from the workflow contract — the AGENTS.md Workflow line, .scratch/, projectinfo.md, and the pre-commit hooks. Convergent — safe to rerun, never overwrites user edits, ends with a report. Use when onboarding a new repo for agent work, re-running setup to pick up a skill update, or checking what workflow settings a repo has.
---

# Onboard repo

Prepare a repo for its workflow tier — `solo`, `orchestrated` or
`concurrent` — and its tracker — `scratch` or `github` — or re-converge
an onboarded one after this skill updates. The run creates `.scratch/`, adds
its `.gitignore` entry, writes `.scratch/projectinfo.md` and the `AGENTS.md`
Workflow line, and at `concurrent` brings the worktree directories. A tier
move up or down is the same convergent run. It then hands off to the
setup-pre-commit skill. Setup is convergent — it reads the repo's
state, changes only differences, and never overwrites user edits — so
re-running is always safe. It ends with a report: changed, unchanged,
and the manual steps the owner must run by hand — a missing GitHub
token among them.

Load `tier-<tier>.md` and `tracker-<tracker>.md` from this skill's dir,
where the names come from the repo's Workflow line; no line →
tier-solo.md and tracker-scratch.md.

## Steps

### 1. Read the current settings

Read the repo's `AGENTS.md` Workflow line. No line means the safe
defaults: tier `solo`, tracker `scratch`.

### 2. Settle tier and tracker with the owner

When the repo needs more than the defaults, or the owner asked to
raise or lower the tier, settle tier and tracker with the owner before
writing anything. A tier move converges like any rerun: the script
changes only what differs, keeps user edits, and reports what is left
to do by hand — for example a non-empty worktree directory it will not
delete. A tracker move is the same convergent run. Tier and tracker
are independent — any tier pairs with any tracker.

At `concurrent`, settle branch protection with the owner too: `main
open` (the default) or `main protected` — main is human-gated, agents
land work on branches and humans merge. `solo` and `orchestrated` are
always `main open`; the orchestrator's merge-back needs it, so there
is nothing to settle there.

### 3. Run the script

Run `bash <this skill's dir>/scripts/onboard.sh -C <repo> --tier
<tier> --tracker <tracker> [--protection open|protected]`. Pass
`--protection` only at `concurrent`; the script refuses it below and
always writes `main open` there. It writes the files, never runs
pre-commit, and never runs git. It checks the token with `gh auth
status` only when the tracker is `github`; a missing token becomes a
manual step, and no token is ever stored.

### 4. Set up pre-commit

Run the setup-pre-commit skill's assemble → install → verify steps — see
its SKILL.md for them; this skill only points at them.

### 5. Report

Print the script's closing report plus setup-pre-commit's findings: each
file changed or unchanged, and the manual steps — missing tools,
`pre-commit install` — the owner must run by hand.
