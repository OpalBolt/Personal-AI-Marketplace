# Harness notes — Pi

Read this file only when you run as Pi — the `PI_` environment variables
are present. Other harnesses have their own `<harness>/HARNESS.md`; those
are not yours.

How each fact the retro skill needs lands in Pi.

| Fact           | In Pi                                                                                                                                                                                                                                                                                                                  |
| -------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Session logs   | `~/.pi/agent/sessions/--<munged-cwd>--/<timestamp>_<uuid>.jsonl`, JSONL. Munging: drop the leading `/`, replace `/` with `-`. Each session is a tree (`id`/`parentId`); the last entry in file order is the current leaf — walk `parentId` to the root for the active branch                                           |
| Log fields     | Assistant messages carry `model` and `usage` (tokens, cost); their content blocks carry `toolCall` (`name`, `arguments`); `toolResult` messages carry `toolName`, `isError`, the output; `session_info` carries a name given via `/name`; `usage` entries carry non-message token spend                                |
| Session script | `session.py` in this directory. Default: the running session (`$PI_SESSION_FILE`); with a repo-dir argument, the newest session of that repo; `session.py -l [repo-dir]` lists; `session.py [repo-dir] <id-prefix>` selects; `all` in place of the repo dir surveys every repo (honours `PI_CODING_AGENT_SESSION_DIR`) |
| Steering files | `AGENTS.md` at the repo root, `~/.pi/agent/AGENTS.md` global                                                                                                                                                                                                                                                           |
| Skills dir     | `~/.pi/agent/skills`                                                                                                                                                                                                                                                                                                   |
