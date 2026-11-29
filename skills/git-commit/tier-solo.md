# Tier solo — subagent lanes on main

You are committing in a `solo` repo. One effort: the main agent's stream, with subagents
working disjoint file lanes — and all of it commits on `main`. There is no branch step, no
warn-and-branch, no escape hatch. The core's rules are all that apply.

Commit on the branch the tree is on — normally `main`, like everything else in this tier. If
it is not `main`, name the branch in your reply rather than stopping to ask.

The orchestrator refuses to run at this tier. The scratch tracker (the default) brings no
issue step. Tier and tracker are independent: a `solo` repo with the `github` tracker still
loads `tracker-github.md` through the pointer line in `SKILL.md`.
