---
name: setup-pre-commit
description: Set up pre-commit hooks in a repo — language-detected formatters and linters on commit, typecheck and tests on push, gitleaks secret scan through podman. Use when the user wants pre-commit, commit hooks, lint-staged or husky equivalents, commit-time formatting, or secret scanning before a commit.
---

# Setup pre-commit

Install the `pre-commit` framework and write its config from per-language blocks. Assemble it with the script, never by hand: spliced YAML is where the wrong indentation, the second `repos:` key, and the hook that never fires come from.

Every hook runs a tool the repo already has. pre-commit orchestrates; it never downloads, builds or installs one, so a missing tool fails that hook with the tool's own error rather than quietly filling in. Listing those missing tools for the user is part of the job.

## What the target repo gets

- `.pre-commit-config.yaml` — blocks for every language the repo uses, unioned when it is polyglot.
- `.pre-commit-hooks/` — wrapper scripts for the tools that run in podman, plus the pin check. Commit them with the config.
- `.markdownlint-cli2.jsonc` — only when markdown is present and no config exists yet.
- `.pre-commit-extra.yaml` — optional, repo-written: hooks that only make sense in that one repo (e.g. its own test script). The assembler indents it under `repos:`, so `--force` keeps it and the file stays valid YAML on its own.

The commit stage runs staged-only formatters and fast linters plus a staged secret scan. The push stage runs repo-wide typecheck and tests plus a scan of the pushed commits. Full-history scanning is a `manual`-stage hook.

## Tools it expects

| Block      | Needs on PATH (or the path named)                       |
| ---------- | ------------------------------------------------------- |
| generic    | `git`                                                   |
| python     | `ruff`; `mypy` and `pytest` when the repo declares them |
| go         | `gofmt`, `go`                                           |
| typescript | `node_modules/.bin/eslint`, `node_modules/.bin/tsc`     |
| prettier   | `prettier`                                              |
| markdown   | `markdownlint-cli2`                                     |
| bash       | `shellcheck`, `shfmt`                                   |
| dockerfile | `podman`                                                |
| terraform  | `terraform`                                             |
| container  | `podman`                                                |

## Steps

### 1. Assemble

Run `bash <this skill's dir>/scripts/assemble.sh -C <repo>`.

It detects languages from repo markers, writes the config, copies the wrappers, and finishes with `pre-commit validate-config`. Read its summary back to the user: which languages it found and which hooks are now active.

Done when `pre-commit validate-config` passes.

### 2. Install

`pre-commit install` — the config sets `default_install_hook_types`, so this one command installs both the commit and push hooks.

Done when `.git/hooks/pre-commit` and `.git/hooks/pre-push` exist.

### 3. Verify

`pre-commit run --all-files` and report what it rewrote, what failed, and every tool it could not find. Stop there — leave the commit to the user's own commit workflow.

Done when every hook has passed, or its missing tool is named for the user to install.

## Reference

**Blocks.** One file per language in `blocks/`, each a fragment that sits under `repos:`. The `-push` variants carry `stages: [pre-push]` and are added only when the repo declares the tool they need. Adding a language means adding its block files plus one detection line in the assembler. Nothing here is version-pinned: the tool on PATH is the version you test with, so `pre-commit autoupdate` has nothing to do.

**Container hooks.** `gitleaks.sh` and `hadolint.sh` run their tool with `podman run`, because pre-commit's `docker_image` language hardcodes the `docker` binary. They hold their own pinned image tag — the only pins in the config. When podman is missing or cannot run containers, gitleaks warns and skips: it is a safety net, and no single missing tool should block every commit. hadolint fails instead, because it was chosen deliberately and a silently skipped lint gate is a green light nobody earned.

**Pin check.** `pre-commit run --hook-stage manual pin-check` prints each wrapper's image tag against the newest tag in its registry. It always succeeds; it reports, it does not gate.

**Full history.** `pre-commit run --hook-stage manual gitleaks-history`.

**Dropped on purpose.** The trailing-whitespace, end-of-file, YAML/JSON/TOML parse and large-file checks live in a Python package pre-commit would install, so only `git diff --cached --check` survives — it covers whitespace and leftover conflict markers. Put the rest in CI, or hand-write a local hook for them.
