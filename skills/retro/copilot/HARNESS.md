# Harness notes — Copilot CLI

Read this file only when you run as GitHub Copilot CLI — you have the
`task` tool and `ask_user`. Other harnesses have their own
`<harness>/HARNESS.md`; those are not yours.

How each fact the retro skill needs lands in Copilot CLI. The paths and
event fields below come from the orchestrator's copilot canary; this
harness was not installed when this file was written, so the session
script prints `?` for any field it cannot find rather than guessing.

| Fact           | In Copilot CLI                                                                                                                                                                                                          |
| -------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Session logs   | `~/.copilot/session-state/<session>/events.jsonl`, JSONL events keyed by `type`. The first line's `data.context.cwd` names the repo the session belongs to                                                              |
| Log fields     | `tool.execution_start` carries `data.toolName` and `data.arguments`. Sub-agent events carry `agentId`; main-session events do not. Turn, token, and model fields for the main session are unverified — read the raw log |
| Session script | `session.py` in this directory. Default: the newest session whose cwd is this repo; `-l` lists them; a second argument selects by session-dir name; `all` in place of the repo dir surveys every repo                   |
| Steering files | `.github/copilot-instructions.md`; newer versions also read `AGENTS.md`                                                                                                                                                 |
