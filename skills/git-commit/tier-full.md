# Tier full — one branch per effort

You are committing in a `full` repo, so each new effort gets its own branch.

On `main`, start a new branch for the new effort before you commit: `git checkout -b <branch>`.
Name it from the issue number when the github tracker gave one (`feature/123-jwt-refresh`),
else a short slug of the change (`feature/retro-skill`). The branch name is where the `pr`
skill later looks for the issue number.

Steering and small additions land on the current branch, so follow-ups stay with their effort.
A merged branch gets no new effort — start the next one fresh.
