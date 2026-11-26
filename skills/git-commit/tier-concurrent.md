# Tier concurrent — one branch per effort

You are committing in a `concurrent` repo, so each new effort gets its own branch.

On `main`, start a new branch for the new effort before you commit: `git checkout -b <branch>`.
Name it from the issue number when the github tracker gave one (`feature/123-jwt-refresh`),
else a short slug of the change (`feature/retro-skill`). The branch name is where the `pr`
skill later looks for the issue number.

Steering and small additions land on the current branch, so follow-ups stay with their effort.
A merged branch gets no new effort — start the next one fresh.

## Worktrees

A second concurrent effort never shares the main tree. Give it an
agent-managed worktree: `git worktree add -b <branch>
.scratch/worktrees/branches/<branch-dashed>` — the branch name with each
`/` swapped for `-`. An existing branch works without `-b`. Subagent
worktrees go under `.scratch/worktrees/subagents/`. Remove a worktree
when its effort merges.

Never run `checkout` in the main tree while another agent works in it —
HEAD never flips under another agent. The `checkout -b` above is the
first effort claiming the tree; the second one gets a worktree. Run
`git branch --show-current` before every commit, so work never lands on
a branch you did not mean to be on.
