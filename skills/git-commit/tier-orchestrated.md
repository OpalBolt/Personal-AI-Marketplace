# Tier orchestrated — one effort at a time

You are committing in an `orchestrated` repo. One effort runs at a time: either the main
agent's stream — subagents in disjoint file lanes, all committing on `main` — or a single
orchestration run holding the repo exclusively.

While an orchestration run is in flight, do not commit: the orchestrator owns `main` until
the run closes, merging each slice back itself. With no run in flight, commit on the branch
the tree is on — normally `main`, since there is no branch step. If it is not `main`, name the
branch in your reply rather than stopping to ask.
