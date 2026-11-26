# Tier orchestrated — one effort at a time

You are committing in an `orchestrated` repo. One effort runs at a time: either the main
agent's stream — subagents in disjoint file lanes, all committing on `main` — or a single
orchestration run holding the repo exclusively.

While an orchestration run is in flight, do not commit: the orchestrator owns `main` until
the run closes, merging each slice back itself. With no run in flight, run
`git branch --show-current` before every commit and confirm it says `main`. If it does not,
stop and reconcile with the orchestrator or owner before committing: a lane that drifted
off `main` mixes two efforts into one history.
