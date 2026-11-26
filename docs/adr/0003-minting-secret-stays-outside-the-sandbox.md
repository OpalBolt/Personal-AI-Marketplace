# The minting secret stays outside the sandbox

Agents open pull requests and issues with a session token that the owner
mints from a minting secret in Bitwarden: a GitHub App private key first, the
equivalent on GitLab or Forgejo later. The obvious route, a fine-grained PAT in
the agent's environment, puts a credential that lives for months in the place
most likely to leak it: a prompt injection, a stray `env`, a session log. A
leaked session token expires within the hour and reaches only the repos and
permissions it was minted for. The cost sits with the owner: a mint step before
`pi` starts, and a token that must be replaced before it expires during long
sessions.

## Considered options

- A fine-grained PAT in the agent's environment: one secret to create by hand per batch of repos, valid until someone revokes it, and it sits in the sandbox where leaks happen.
- The agent mints its own token: it then needs the Bitwarden session or the App key inside the sandbox, which gives a leak everything instead of one hour.
