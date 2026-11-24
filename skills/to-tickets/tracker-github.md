# Tracker: github

ONE issue per effort — the front door. Create it at publish time, carrying the
plan summary and a checklist of the slices.

Slice files are still written and refined locally, under `.scratch/<effort>/`:
one file per slice, numbered from `01` in dependency order (blockers first),
each file's "Blocked by" listing what gates it.

Keep ONE checklist comment on the issue, edited in place as slices land — never
a comment per update.

The issue number is the effort's ID. Reference it in the plan and in the slice
files; branches and PRs carry it (their skills read it from this tracker file);
PRs close with `Closes #N`.

Agents may open extra issues (e.g. a found bug). Sub-issues only when a slice
needs separate visibility. Use the template below for those and for extra
issues — the effort issue itself carries the plan summary and the checklist.

Agents create, refine and comment — never close or delete. Humans own the
lifecycle.

<issue-template>

## Parent

A reference to the parent issue on the tracker (if the source was an existing issue, otherwise omit this section).

## What to build

The end-to-end behaviour this ticket makes work, from the user's perspective — not layer-by-layer implementation.

## Acceptance criteria

- [ ] Criterion 1
- [ ] Criterion 2

## Blocked by

- A reference to each blocking ticket, or "None — can start immediately".

</issue-template>
