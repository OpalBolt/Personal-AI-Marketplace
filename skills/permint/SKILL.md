---
name: permint
description: Use when a sandboxed session needs GitHub credentials — a git push, a gh call, a GH_TOKEN need — or a Fetch fails.
---

# permint: GitHub credentials for this sandboxed session

`PERMINT_GRANT` set means the Session is live and the Service socket is
granted to this sandbox. There is no token file — nothing to cat. The
Session token crosses to you only on a **Fetch**: `permint token` prints
it on stdout, fresh at each call.

## Steps

1. **`git push` needs nothing.** Push as usual — the credential helper
   rides the environment and Fetches for you. The push behaves exactly as
   it does outside the sandbox.
2. **`gh` and raw API calls take the Fetch.** Fetch at the moment of the
   call — an idle token is already revoked, and this Fetch mints a fresh
   one:

   ```console
   GH_TOKEN="$(permint token)" gh issue create --repo <owner>/<repo> --title "..."
   ```

   No `gh` on PATH? The same Fetch feeds the API directly:

   ```console
   curl -H "Authorization: Bearer $(permint token)" \
       https://api.github.com/repos/<owner>/<repo>/issues
   ```

3. **A failed Fetch is one loud line.** Flag that line to the operator and
   stop — the job is done when the operator has it, not when a retry
   succeeds. Do not loop, do not work around. Two lines carry the fix:
   - `PERMINT_GRANT is unset, no Grant to connect to` — this launch is
     tokenless: no Session was opened for it. Usual cause: Bitwarden
     not logged in at launch. The operator logs in and relaunches — the
     fix is a relaunch, not a sandbox change.
   - `Bitwarden cache expired — run permint login` — the operator runs
     `permint login` on the host; the next Fetch mints a fresh one.

## Reference

- `permint status` — host-side, for the operator: time left on the
  token, mint count. In the sandbox it fails on `sessions/` by design:
  the Grant is one socket, never that directory. A denial there is the
  contract at work, not a fault to remediate.
- **`gh` config**: leave `GH_CONFIG_DIR` as the Launcher set it. It
  points `gh` at a scratch dir on purpose — `~/.config/gh` holds the
  host's own login and stays out of reach.
- **Repo scope**: the token reaches exactly one repo — the one this
  Session was opened for. Any other repo fails.
- The token is short-lived: it dies on idle or at session end; the next
  Fetch mints a fresh one.
- Read the token only at use time, inside the command substitution — the
  value never lands in output, logs, or files.
