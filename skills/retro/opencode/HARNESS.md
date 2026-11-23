# Harness notes — OpenCode

Read this file only when you run as OpenCode. Other harnesses have their
own `<harness>/HARNESS.md`; those are not yours.

How each fact the retro skill needs lands in OpenCode. Schema is
migration-versioned and drifts across releases; the session script fails
soft to `?` on any column it cannot read. No live install existed when
this file was written — schema per opencode 1.17.x.

| Fact           | In OpenCode                                                                                                                                                                                                                                                                                                                                                                   |
| -------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Session store  | One SQLite DB for all projects: `${XDG_DATA_HOME:-~/.local/share}/opencode/opencode.db` (+ `-wal`/`-shm`). Open it read-only, always — OpenCode owns the file. Pre-SQLite installs kept JSON files under `storage/`; not supported                                                                                                                                            |
| DB shape       | `session` table: one row per session, `directory` = cwd, `parent_id IS NULL` = top-level, `title`, cumulative `tokens_*` and `cost`, `time_created`/`time_updated` in epoch ms. `message`: one row per turn, `data` JSON (`role`, `modelID`). `part`: `data` JSON by `type`; `tool` parts carry `tool`, `state.input`, `state.output`, `state.status` (`error` = failed call) |
| Session script | `session.py` in this directory (stdlib sqlite3, read-only URI). Default: newest top-level session of this repo; `-l` lists; a second argument selects by id prefix; `all` in place of the repo dir surveys every repo. `OPENCODE_DB` overrides the DB path                                                                                                                    |
| Steering files | `AGENTS.md`                                                                                                                                                                                                                                                                                                                                                                   |
