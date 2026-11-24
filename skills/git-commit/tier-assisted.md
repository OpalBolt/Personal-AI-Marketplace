# Tier assisted — subagent lanes on main

You are committing in an `assisted` repo. Subagents work disjoint file lanes, and all of them
commit on `main`.

Before committing, run `git branch --show-current` and confirm it says `main`. If it does not,
stop and reconcile with the orchestrator or owner before committing: a lane that drifted off
`main` mixes two efforts into one history.
