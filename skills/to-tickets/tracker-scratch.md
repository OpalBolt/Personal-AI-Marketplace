# Tracker: scratch

The tracker is local markdown. Nothing leaves the repo, and there is nothing
to close — the files are the source of truth.

Write one file per ticket under `.scratch/<feature-slug>/issues/<NN>-<slug>.md`,
numbered from `01` in dependency order (blockers first). Each file's "Blocked
by" lists the numbers/titles it depends on. One ticket per file, never a single
combined file.

Work the **frontier**: any ticket whose blockers are all done. For a purely
linear chain that means top to bottom.

<local-ticket-template>

<!-- markdownlint-disable MD025 — the template shows the issue's own H1 -->

# <NN> — <Ticket title>

Type: HITL/AFK · Status: ready-for-agent · Blocked by: <numbers/titles, or "none — can start immediately">

**What to build:** the end-to-end behaviour this ticket makes work, from the user's perspective — not a layer-by-layer implementation list.

- [ ] Acceptance criterion 1
- [ ] Acceptance criterion 2

<!-- markdownlint-enable MD025 -->
</local-ticket-template>
