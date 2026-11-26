# Tokens

Agents push branches and open pull requests with a Session token. The
Launcher mints it outside the sandbox from a Minting secret in Bitwarden
and grants the sandbox exactly one file. The Minting secret never enters
the sandbox, and nothing in this repo prints or stores a Session token.
The token script (`token.sh`), the github Recipe, and the Launcher
(`hag`) live in this repo, in `scripts/`. The owner puts that directory
on the PATH — one symlink set into `~/scripts` — so one versioned copy
serves every repo and no tool config carries its own.

## The gate

The gate is the first thing `token.sh session-start` does. It reads the
`token source:` line from `.scratch/projectinfo.md` in the repo. Only the
value `scm-token` opens the gate. A missing file, the value `none`, or
any other value closes it: one line on stderr, nothing on stdout, exit 0.
The launch continues without a Session token. A closed gate never touches
Bitwarden.

## The two Token source values

`none` is the default. It mints nothing. `scm-token` makes the Launcher
mint. `onboard.sh` writes `scm-token` when the tracker is `github` or the
tier is `concurrent`, and `none` otherwise. It never rewrites a line the
owner edited. A repo that still carries the old `TODO(owner)` placeholder
keeps it. Onboarding reports that line as a manual step, because the gate
fails closed on it. Set `none` or `scm-token` by hand.

## The runtime layout

`session-start` creates `$XDG_RUNTIME_DIR/scm-token/` at mode 0700:

```text
scm-token/
  secrets/<host>.secret        the Minting secret, as-is. 0600. Until logout.
  secrets/<host>.params        KEY=VALUE lines, non-secret. 0600.
  sessions/<pid>/<host>.token  the Session token. 0600. The only granted file.
  sessions/<pid>/refresher.pid
  sessions/<pid>/refresher.log
  sessions/<pid>/expiry        the expiry epoch, for status.
```

The Host comes from `git remote get-url origin` in the repo. One
Bitwarden item per Host, named `scm-token/<host>`. The item's notes hold
the Minting secret. Its custom fields hold the non-secret parameters, for
GitHub the app id and the installation id. The cache fills once per day:
the token script takes `BW_SESSION` from the environment, or prompts once
with `bw unlock --raw`. Every later mint reads the cache, so the first
launch of the day prompts once. The cache stays on tmpfs until logout and
is never granted to the sandbox. `secrets/` and `sessions/` are separate
directories, so no grant can reach a Minting secret.

## The file contract

The Session token lives in a file, never in an environment variable.
`token.sh session-start <pid> <repo-dir>` prints one absolute path, the
path of the `<host>.token` file it wrote at mode 0600. Any CLI that needs
the Session token reads that same file: `gh` today, `forge` later. The
in-sandbox readers are a later PR. A re-mint replaces the file's contents
mid-session, so a long session picks up the fresh Session token without a
restart.

## Recipes

A Recipe is one file per SCM, in `scripts/recipes/`. A Recipe defines
`scm_mint`, which prints the Session token, a tab, and the expiry epoch
on one line.
It may define `scm_revoke`. The dispatch maps `github.com` to the github
Recipe. That Recipe mints with the `gh-token` extension
(`Link-/gh-token`) and revokes with `DELETE /installation/token`,
authenticated with the Session token itself. Adding an SCM is one Recipe
file plus its selftest. The Launcher, the Refresher, and the grant stay
untouched.

## The Refresher

`session-start` starts the Refresher, detached from the terminal, on the
owner's side of the sandbox. It sleeps until ten minutes before expiry,
re-mints from the cached Minting secret, and repeats. A failed re-mint
keeps the current Session token, logs the error to `refresher.log`, and
retries every minute. The Refresher exits when its session directory
disappears.

## Exit cleanup

When the agent exits, the Launcher calls `token.sh session-stop <pid>`.
It kills the Refresher, revokes the Session token when the Recipe can,
and deletes the session directory. It is safe to call when nothing
exists. A Recipe without `scm_revoke` skips the revoke.

## The grant

The Launcher passes exactly one flag to nono for the runtime directory:
`--read-file <session token path>`. Never a directory grant. The runtime
directory sits under `$XDG_RUNTIME_DIR`, which nono denies by default, so
the one `--read-file` stays the only way in. `/tmp` would not work,
because every sandbox could read the Session token there. The agent sees
one file and cannot walk the tree.

## The Launcher

`hag` starts a coding agent under nono. It calls `session-start` before
the exec. When that prints a path, it adds the one `--read-file` flag.
After `nono run` exits, it calls `session-stop`. `hag` came from the
dotfiles and now lives here beside `token.sh`. The owner symlinks
`scripts/hag` and `scripts/token.sh` into a PATH directory such as
`~/scripts` — one manual step, one copy.
`test/check.sh` runs the selftests of the token script, the github
Recipe, and the Launcher's offline proof.

## Status

`token.sh status [<pid>]` prints the Host, the time left, and the
Refresher PID, plus the last re-mint error when one exists. It never
prints the Session token value. Without a pid it reports the newest
session.

## Permissions

Scoped Session tokens only. Agents get exactly three permissions:

- **contents** — read and write, to push branches
- **pull requests** — read and write, to open and comment
- **issues** — write, to create, refine and comment

Nothing else. The Session token cannot touch repo settings or run
workflows, and it expires within the hour.

## Branch protection

A protected `main` stops a push to `main` and a merge. Public repos get
protection free. Private repos need GitHub Pro or Team. A free org has
the same limit. The token script never manages protection.

## No hand-made PAT

The Launcher mints only from the Minting secret. A hand-made personal
access token (PAT) is a route it never mints. A PAT lives for months and
sits in the sandbox, where leaks happen. See
[ADR 0003](adr/0003-minting-secret-stays-outside-the-sandbox.md).
