---
name: onboard-repo
description: Set up a repo's workflow settings from the workflow contract — the AGENTS.md Workflow line, .scratch/, projectinfo.md, and the pre-commit hooks. Convergent: safe to rerun, never overwrites user edits, ends with a report. Use when onboarding a new repo for agent work, re-running setup to pick up a skill update, or checking what workflow settings a repo has.
---

# Onboard repo

Prepare a bare repo for the `solo` tier and the `scratch` tracker, or
re-converge an onboarded one after this skill updates. The run creates
`.scratch/`, adds its `.gitignore` entry, writes
`.scratch/projectinfo.md` and the `AGENTS.md` Workflow line, then hands
off to the setup-pre-commit skill. Setup is convergent — it reads the
repo's state, changes only differences, and never overwrites user edits —
so re-running is always safe. It ends with a report: changed, unchanged,
and what the owner must run by hand.

Load `tier-<tier>.md` and `tracker-<tracker>.md` from this skill's dir,
where the names come from the repo's Workflow line; no line →
tier-solo.md and tracker-scratch.md.

## Steps

### 1. Read the current settings

Read the repo's `AGENTS.md` Workflow line. No line means the safe
defaults: tier `solo`, tracker `scratch`.

### 2. Settle tier and tracker with the owner

When the repo needs more than the defaults, or the owner asked to change
the settings, settle tier and tracker with the owner before writing
anything. This skill implements only `solo` + `scratch` so far; say so
plainly and refuse other values — other tiers and trackers arrive in
later slices.

### 3. Run the script

Run `bash <this skill's dir>/scripts/onboard.sh -C <repo> --tier solo
--tracker scratch`. It writes the files, never runs pre-commit, never
touches a token, and never runs git.

### 4. Set up pre-commit

Run the setup-pre-commit skill's assemble → install → verify steps — see
its SKILL.md for them; this skill only points at them.

### 5. Report

Print the script's closing report plus setup-pre-commit's findings: each
file changed or unchanged, and the manual steps — missing tools,
`pre-commit install` — the owner must run by hand.
