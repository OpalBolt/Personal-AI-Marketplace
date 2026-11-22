---
name: pr
description: >
  Shape a pull request body: a summary as the smallest visual that makes the change
  clear, before/after evidence that it works, and a merge-danger call. Use this skill
  whenever you are about to run `gh pr create`, open a pull request, or produce a PR
  for completed work — including at the end of an autonomous agent loop that resolves
  a GitHub issue, even if the user didn't explicitly ask for a PR.
disable-model-invocation: true
---

# PR Skill

Write the PR body with this template:

```markdown
Closes #<issue>

## Summary

<diagram, diff-sketch, or tree>

## Evidence

- **Before:** <screenshot/output/failing test run>
  **After:** <screenshot/output/passing test run>

## Merge Danger

**Door:** <one-way or two-way>

**Blast Radius:** <one-word description>
```

The issue number comes from the branch name or the commits — the git-commit skill puts
it there.

## Sections

Skip preambles and keep prose brief. Use the project's domain language from its
`CONTEXT.md`.

### Summary

Pick the smallest view that makes the key point clear: pseudocode for logic, a call
tree for control flow, a component or file tree for structure, Mermaid for
interactions, or a `diff` against the existing shape when the point is what changes.
Show a whole block only when most of it is new. Keep only the calls, files, states,
and boundaries the reader needs.

### Evidence

Concrete proof the change works, shown as a before and after. Screenshots are best
when the change is visual. Otherwise show the exact output: the failing test run,
then the passing one.

### Merge Danger

**Door:** two-way means revert restores the old behaviour and nothing is lost.
One-way means the change destroys data, changes a format others depend on, or is
otherwise hard to reverse. Add one sentence on why it is the door you named.

**Blast radius:** what this change can touch if it is wrong — consumers, files,
systems. One line.
