# Workflow contract

One line in a repo's tracked `AGENTS.md` says which workflow applies there.
This page is the contract every other skill points to: that line, the
details file behind it, and the tiers and trackers the line names. The
`onboard-repo` skill writes the line at setup. Each skill reads it and
applies what its tier and tracker allow. Enforcement lives in the skills,
not in this page.

## The one-liner

The tracked `AGENTS.md` carries exactly one workflow line. It has four
`·`-separated fields: tier, tracker, branch protection, and a pointer to
the details file. For example:

```text
Workflow: full · tracker: github · main protected · details: .scratch/projectinfo.md
```

Parsing rule: a repo with no line is tier `solo`, tracker `scratch`. That
is the safe default, so an agent never applies heavy rules by accident.
Branch protection is the guard on `main`. `main protected` keeps it
human-gated and lands work through branches. `main open` lets commits
land on `main` directly.

The line is the tracked half of the contract. `.scratch/projectinfo.md`,
its untracked other half, holds the details. An agent skips that lookup
when the line alone carries enough. A `solo` line with no protection
leaves nothing else to know.

## The details file

`.scratch/projectinfo.md` is untracked (`.scratch/` is gitignored) and
holds what changes per machine. Fields:

- **commands** — test and lint, how the repo checks itself
- **paths** — where worktrees live
- **token source** — where `GH_TOKEN` comes from
- **skill-version** — the stamp of the skill that wrote the file

## Tiers

| Tier       | What it allows                                                                                   |
| ---------- | ------------------------------------------------------------------------------------------------ |
| `solo`     | No subagents. Work and commit on `main`.                                                         |
| `assisted` | Subagents on disjoint file lanes, all on `main`. Run `git branch --show-current` before commits. |
| `full`     | Branches, PRs, worktrees and the orchestrator.                                                   |

## Trackers

Two trackers, chosen per repo. `scratch` is the default: planning and
slicing stay in `.scratch/` inside the repo, and nothing leaves it.
`github` is opt-in and needs a token in any tier. Use a fine-grained PAT
first. Move to a GitHub App once the repo count justifies it.

With `github`, agents create, refine and comment on issues. They never
close or delete one. Humans merge. `main` stays human-gated: agents
never merge a PR and never change repo settings.

Token mechanics for the `github` tracker: see docs/tokens.md.

## Changing settings

Tier and tracker are independent. Any tier pairs with any tracker, and
each moves up or down on its own. The `onboard-repo` skill moves them.
It reads the current state, changes only what differs, and never
overwrites user edits. Re-running it is safe, because setup is
convergent.

## Per-skill details

This page defines the contract, not how each skill applies it. Each skill
keeps its own `tier-*.md` and `tracker-*.md` sub-files, loaded by a
pointer line that reads the setting from the `AGENTS.md` line.
