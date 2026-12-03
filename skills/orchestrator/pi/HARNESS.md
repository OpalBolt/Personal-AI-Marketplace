# Harness notes — Pi

Read this file only when you run as Pi — the `PI_` environment variables
are present. Other harnesses have their own `<harness>/HARNESS.md`; those
are not yours.

How each capability the orchestrator skill names lands in Pi. Requires the
pi-subagents-lite package (its `worker` and `reviewer` agents) and the
`subagent-model-override` extension, which provides the `Subagent` tool.

| Capability                        | In Pi |
| --------------------------------- | ----- |
| Dispatch a sub-agent with model M | `Subagent` tool; `model` takes the full `provider/id` string, optionally with a `:thinking` suffix such as `:low` |
| Dispatch into a Worktree          | `Subagent` tool; `worktree_path` sets the child's checkout to the Worktree — the path `worktree.sh new` printed. The child's cwd also keys its telemetry |
| Hard caps                         | None. pi-subagents-lite has no wall-clock timeout or tool-budget param, so Pi relies on the spec's Budget section |
| Telemetry                         | `canary.py` in this directory — `canary.py <run-id-prefix \| ->` prints one key=value line: `run agent model exit turns duration_s cost calls first_edit repeats git evidence_read`. `-` means the newest child of the repo you run it from (it never reaches another repo's children, so concurrent orchestrators can't canary each other); dispatch results carry no run id, so `-` is the normal mode — pass a prefix only when you have one. The extension writes one meta file per `Subagent` call, success or failure. It has no per-call transcript, because lite keeps child messages in memory. So the output carries `transcript=absent`, `calls` is the meta's tool-use count, and `first_edit`, `repeats`, `git` and `evidence_read` are `-`, `?`, `?` and `?`. Judge those from the evidence file and `git diff --stat` |
| Ask one structured question       | `ask_user_question` |
| Canary by cwd                     | `canary.py -` reports the newest child of the repo it runs from: run it in the slice's Worktree to canary the worker or the reviewer |
| Read-only reviewer                | the `reviewer` agent cannot run shell, and its `watchdog_diff` cannot see committed ranges — hence the evidence file as required reading |

Harnesses without a capability use the fallbacks the skill names: no hard
caps → the spec Budget section. No telemetry → the child's self-report plus
`git diff --stat`.
