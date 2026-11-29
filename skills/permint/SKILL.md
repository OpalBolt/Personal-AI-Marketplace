---
name: permint
description: Use when a sandboxed session needs GitHub credentials — a git push, a gh call, a GH_TOKEN need — and PERMINT_GRANT is in the environment.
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
   succeeds. Do not loop, do not work around.

## Reference

- `permint status` — Session state: time left on the token, mint count.
- **`gh` config**: leave `GH_CONFIG_DIR` as the Launcher set it. It
  points `gh` at a scratch dir on purpose — `~/.config/gh` holds the
  host's own login and stays out of reach.
- **Repo scope**: the token reaches exactly one repo — the one this
  Session was opened for. Any other repo fails.
- The token is short-lived: it dies on idle or at session end; the next
  Fetch mints a fresh one.
- Read the token only at use time, inside the command substitution — the
  value never lands in output, logs, or files.
