# Attribution

Adapted skills live in `skills/`; this file is the single record of what came from where — the adapted skills carry no per-file footers, so their loaded context stays clean. Add a `##` section whenever material is adopted from a new source.

## [mattpocock/skills](https://github.com/mattpocock/skills)

| Skill | Adapted from | What changed |
|---|---|---|
| grilling | grilling | tracker fetch added in front; refine-issue trigger phrases absorbed; replaces interview-me |
| prototype | prototype | examples translated from TypeScript to Python / neutral pseudo-code |
| handoff | handoff | "Skill tool" phrasing neutralized |
| writing-for-agents | writing-for-agents | adopted verbatim; replaces skill-creator as the skill-authoring standard |
| grill-with-docs | grill-with-docs + domain-modeling | merged into one skill per map ruling; grilling stays the pure primitive beneath; ADR gate deduped — criteria in SKILL.md, elaboration in ADR-FORMAT.md |
| grill-with-docs (persist paragraph) | wayfinder | the one idea worth keeping from wayfinder: an unfinished session persists destination + decisions + open questions to a scratch map and resumes later; all tracker machinery (labels, claims, ticket types, fog doctrine) dropped |
| to-spec | to-spec | tracker machinery stripped (setup-matt-pocock-skills dep, ready-for-agent label); publishes to `.scratch/<feature>/spec.md`; upstream chain noted (grill-with-docs sessions, wayfinder maps) |
| to-tickets | to-tickets + to-issues | to-issues renamed; absorbs to-tickets' local-file publishing + per-ticket template, context-window slice sizing, prefactor look; HITL/AFK typing and KISS-first ticket rule added; expand–contract doctrine dropped (no wide refactors in this portfolio) |
| retro | retro | standards doc generalized (CODING_STANDARDS.md, CONTRIBUTING.md, or the steering file's code-style section); CLAUDE.md folded in as a steering-file alias; session sources made harness-neutral (logs where kept, diff, scratch artifacts); picked candidates applied in-session |
| wait-what | wait-what | GLOSSARY.md → CONTEXT.md; glossary-map indirection dropped (single-glossary convention) |
| grilling (question wording) | grilling | "yes accepts the recommended answer" wording and fresh-context-window sub-agent dispatch absorbed |
| setup-pre-commit | setup-pre-commit | JS-only husky/lint-staged/prettier setup replaced by a language-aware installer: per-language blocks assembled by script, commit stage vs pre-push stage split (typecheck and tests moved to push), podman secret scanning via wrapper scripts, pin-freshness check added |
| pr | pr (originally Humanlayer's show-me by Dex Horthy) | body adopted near-verbatim — template, full example menu, guidance, S/A-tier evidence, merge-danger wording; house touches only: frontmatter, Closes line + its branch-name source note, GLOSSARY.md → CONTEXT.md; procedure dropped — git-commit's warn-and-branch and branch naming carry it |

## [pageton/tui-design-skill](https://github.com/pageton/tui-design-skill)

MIT, copyright (c) 2026 pageton.

| Skill | Adapted from | What changed |
|---|---|---|
| tui-design | tui-design | cut to Python and Go; Rust, TypeScript, RTL, Ratatui, and Ink dropped; starter templates, sample projects, checker script, justfile, plugin manifests, and command stubs dropped; two tiers added (Light default, Full on request); references condensed into one flat folder; code examples replaced with prose rules; Rich and Lip Gloss/huh references added; Textual `work` decorator import fixed |
