# Tokens

Agents work the `github` tracker and open PRs with a token. The token is
scoped to the least an agent needs, minted by the owner outside the
sandbox, and refreshed for long sessions. This page documents the
mechanics: what the token may do, the two ways to mint one, and what
never enters the sandbox. No token value ever appears in this repo.

## Permissions

Scoped tokens only. Agents get exactly three permissions:

- **contents** — read and write, to push branches
- **pull requests** — read and write, to open and comment
- **issues** — write, to create, refine and comment

Nothing else. Humans merge; agents never do. The token cannot touch
repo settings, run workflows, or delete an issue. Merging into `main`
is stopped by branch protection, not the token; agents never close an
issue because that is the rule, not a limit of the scope.

## Two routes

**Fine-grained PAT first.** Start here. For one repo or a handful,
create a fine-grained personal access token limited to the repos in
play, with the permissions above and a short expiry. It is the smallest
thing that works and easy to revoke.

**GitHub App via `gh-token` later.** A PAT is one more secret with one
more expiry to babysit per batch of repos, and that chore grows with
the fleet. Once the repo count justifies it, mint short-lived
installation tokens from a GitHub App with the `gh-token` extension
instead. Same permissions, fresher tokens, no per-batch bookkeeping.

## Minting

Minting happens outside the sandbox. The owner creates or refreshes the
token in their own environment and passes `GH_TOKEN` in. The PEM that
signs App tokens and the secret store that holds it — Bitwarden or
similar — never enter the sandbox: the agent sees a token value and
nothing behind it. Nothing in this repo prints, stores or echoes a
token. `gh auth status` is the safe check: it confirms a token exists
and what scopes it has, without printing the token itself.

## Refresher

Both routes issue short-lived tokens — an App installation token dies
within the hour — so a session that outlives its token fails mid-push.
For sessions over an hour, an owner-side loop re-mints roughly every 50
minutes. It writes the fresh token to a file that nono exposes to the
sandbox read-only, and a one-line `gh` wrapper reads that file instead
of a stale environment value. The loop, the wrapper and the launcher
are the owner's, outside this repo — this repo only documents them.
