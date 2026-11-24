# Tracker github — find the issue number

You are committing in a repo with the `github` tracker, so every commit references a GitHub
issue. This is non-negotiable. The `#<issue>` suffix goes at the very end of the subject line,
separated by a space. Look in this order:

1. **Branch name** — extract the number from patterns like `feature/123-...`, `fix/123`,
   `123-slug`, `issue-123`, `GH-123`.
2. **Recent commits** — if the last few commits all reference `#42`, this work likely belongs there.
3. **Conversation or task context** — the user or task description may have mentioned an issue.

**If you cannot find an issue number**, ask the user before proceeding:

> No GitHub issue or issue-linked branch found for this work. Commits without an issue
> reference are harder to trace later. Do you want to commit anyway without an issue number?
> (yes / no)

If the user confirms yes, proceed and omit the `#issue` suffix from the subject line. If the
user says no, stop and suggest they create an issue first.

Do not invent a number. Do not use a placeholder.
