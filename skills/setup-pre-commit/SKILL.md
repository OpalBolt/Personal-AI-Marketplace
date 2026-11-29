---
name: setup-pre-commit
description: Set up pre-commit hooks in a repo — language-detected formatters and linters on commit, typecheck and tests on push, gitleaks secret scan. Use when the user wants pre-commit, commit hooks, lint-staged or husky equivalents, commit-time formatting, or secret scanning before a commit.
---

# Setup pre-commit

Install the `pre-commit` framework and write its config from per-language blocks. Assemble it with the script, never by hand: spliced YAML is where the wrong indentation, the second `repos:` key, and the hook that never fires come from.

Every hook runs a tool the repo already has. pre-commit orchestrates; it never downloads, builds or installs one, so a missing tool fails that hook with the tool's own error rather than quietly filling in. Listing those missing tools for the user is part of the job.

## What the target repo gets

- `.pre-commit-config.yaml` — the skill's output, regenerated on every run: blocks
  for every language the repo uses, unioned when it is polyglot, with the skill
  version stamped in the header.
- `.markdownlint-cli2.jsonc` — only when markdown is present and no config exists yet.
- `.pre-commit-extra.yaml` — the repo's own, always kept: hooks that only make
  sense in that one repo (e.g. its own test script). The assembler indents it
  under `repos:`, and the file stays valid YAML on its own.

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
| dockerfile | `mise`                                                  |
| terraform  | `terraform`                                             |
| gitleaks   | `gitleaks`                                              |

## The push stage is hermetic

Every `pre-push` entry carries
`env GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null`. A push-stage hook
must not pass on config it did not create. A developer's `~/.gitconfig`
supplies a commit identity, credential helpers and `url.*.insteadOf`
rewrites, so a suite can pass on the machine that has them and fail where
they are missing. A test that needs git config writes its own, in a
temporary `HOME`.

The limit: a repo that fetches private dependencies through a rewrite or a
credential helper in the developer's config now fails at push. Put the
rewrite in the repo's config, not in a home directory.

## Steps

### 1. Assemble

Run `bash <this skill's dir>/scripts/assemble.sh -C <repo>`.

It detects languages from repo markers, writes the config, and finishes with
`pre-commit validate-config`. Read its summary back to the user: which
languages it found, which hooks are now active, and whether the config was
updated or already unchanged.

Rerunning is safe and needs no `--force`: the assembler regenerates the whole
config and writes only when it differs, so an up-to-date repo stays
byte-identical (mtime untouched) and a skill update lands on the next run.
`--force` rewrites without comparing. Rerun it after any skill update.

Done when `pre-commit validate-config` passes.

### 2. Install

`pre-commit install` — the config sets `default_install_hook_types`, so this one command installs both the commit and push hooks.

Done when `.git/hooks/pre-commit` and `.git/hooks/pre-push` exist.

### 3. Verify

`pre-commit run --all-files` and report what it rewrote, what failed, and every tool it could not find. Stop there — leave the commit to the user's own commit workflow.

Done when every hook has passed, or its missing tool is named for the user to install.

### 4. Report

End by naming what the owner must run by hand: every tool from the table above
missing on PATH (Verify already named them), `pre-commit install` when the
hooks are absent, and the `pre-commit run --all-files` failures that belong to
the owner's code, not the config.

## Reference

**Blocks.** One file per language in `blocks/`, each a fragment that sits under `repos:`. The `-push` variants carry `stages: [pre-push]` and are added only when the repo declares the tool they need. Adding a language means adding its block files plus one detection line in the assembler. Nothing here is version-pinned except hadolint's mise version: the tool on PATH is the version you test with, so `pre-commit autoupdate` has nothing to do.

**Secret scan.** `gitleaks` runs straight from the config entries on its embedded default rules: staged changes at commit, full history at push. It ran through podman until sandboxes that cannot host a container runtime turned every scan into a skip. A repo needing extra rules or allowlists adds its own `gitleaks.toml` with `useDefault = true`, which keeps the defaults loaded.

**hadolint.** Dockerfile repos lint with `mise x hadolint@2.15.1 -- hadolint --failure-threshold warning`: mise installs the binary user-space, which works where a container runtime is unreachable, and warnings or errors gate the commit while `info` findings only report. No wrapper, no image pin: the version in the entry is the whole pin, bumped by editing the line.

**Full history.** The push-stage hook scans the whole history, not just the pushed range: the range needs PRE_COMMIT_FROM_REF plumbing in a wrapper script, and a full scan is one entry line.

**Dropped on purpose.** The trailing-whitespace, end-of-file, YAML/JSON/TOML parse and large-file checks live in a Python package pre-commit would install, so only `git diff --cached --check` survives — it covers whitespace and leftover conflict markers. Put the rest in CI, or hand-write a local hook for them.
