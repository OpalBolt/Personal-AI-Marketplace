---
name: retro
description: >
  Conduct a retrospective on a coding session: suggest improvements to the agent's
  environment — navigation, automated checks, coding standards, steering files, tool
  economy — most severe first. Use when the user says "retro", "retrospective", or asks
  what should change in a repo's agent setup after a session or run.
disable-model-invocation: true
---

# Retro

The user asked for a **retrospective**. You suggest improvements to the coding agent's **environment** so future runs go better. The work itself is done. This is about the setup around it.

## Steps

1. Run `writing-for-agents` for the writing style guide.

2. Read the primary sources for the session the user names. Harnesses differ: use the session logs where the harness keeps them, plus the diff, the commits, and any scratch artifacts the session left. No session named? Default to the current one.

3. Hunt for candidates in these categories. Each has its trigger.

- **Navigation**: how hard was it for the agent to find the right files? Hidden dependencies between files? A **navigation pointer** in the steering file fixes a session that spent long hunting for one piece of information.
- **Automated checks**: could a check have caught an error the agent made — linting, types, tests, a filesystem linter? Read the repo's own check command first (its lint/check/test scripts, its CI). A check that exists but sits unwired is the finding. A repo with no **guardrail** at all — no pre-commit hook and no CI job running its checks — is itself a finding.
- **Coding standards**: should the reviewer get a new rule, or drop or clarify one? Classify the violation first. A **mechanical** one — fixed syntax, a banned API, an import shape, a file-location rule — gets a deterministic check: a linter rule, a pre-commit hook, or a CI job, whichever the repo's language and guardrail make cheapest. Build the check instead of writing the rule. The standards doc gets only genuine **judgement calls**: cross-file consistency, "matches the surrounding style", anything no check could catch.
- **Steering-file size**: are there instructions in `AGENTS.md` (or `CLAUDE.md`) that belong in the standards doc or in a check instead? Fires when a steering file grows large — repo or global.
- **Tool economy**: did the agent make expensive tool calls that could be streamlined? Is custom tooling — CLIs, MCP servers — token-hungry? Fires when the session made an expensive call.
- **No-ops**: instructions in steering files that do not change the agent's behaviour. Fires when steering files grow unwieldy.
- **Information access**: a crucial piece of information the agent could not reach — dev-server logs, read-only access to a third-party service. Fires when the session hit an information wall.

4. Present the candidates, most severe first. Apply only the ones the user picks.

## Reference

### Implementation vs review

Work passes through two stages. The implementing agent carries the most context pressure: exploration, code, debugging. The reviewing agent gets a diff. It carries the least pressure. So the reviewer enforces coding standards, not the implementer.

### Files

- `AGENTS.md` / `CLAUDE.md`: pushed into the context of every agent that works in the repo. Use it sparingly — navigation pointers and rules that guard real losses.
- Standards doc — `CODING_STANDARDS.md`, `CONTRIBUTING.md`, or the code-style section of the steering file: read at review, not implementation.
- Docs: reference material that other files point to. Look for existing docs before writing new ones.
- Skills: for docs whose description rides in context, or for user-invoked commands. Follow `writing-for-agents`.
