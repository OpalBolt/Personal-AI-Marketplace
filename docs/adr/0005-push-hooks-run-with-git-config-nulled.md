# Push hooks run with the developer's git config nulled

A push-stage suite passed inside the agent sandbox and failed on the same push
outside it, where a live `gh` credential was reachable. The suite had read the
developer's real git config and passed on what it found there. A gate that
trusts ambient machine state reports on the machine, not on the code.

So every `pre-push` entry in `blocks/` starts with
`env GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null`. The hook sees no commit
identity, no credential helper and no `url.*.insteadOf` rewrite. A test that
needs git config writes its own, in a temporary `HOME`.

All seven push hooks carry it, including the four that run no project code
(`tsc`, `mypy`, `terraform validate`, the gitleaks history scan). One rule a
reader can grep beats a per-hook judgement about which hooks can reach git.

`GIT_CONFIG_NOSYSTEM=1` over `GIT_CONFIG_SYSTEM=/dev/null`: the same effect, and
it is the switch git documents. The path form reads as a location where the
intent is a switch.

## Considered options

- The env in the offending repo's `.pre-commit-extra.yaml`: fixes one repo, leaves the next one to rediscover the failure.
- Fix only the failing test: its root cause, and still the right first move for that test, but nothing stops the next suite from reading the same config.
- `GIT_CONFIG_SYSTEM=/dev/null`: works, undocumented, and says "a path" where the intent is "off".

## Consequences

- A test that creates commits in a temporary repo needs its own `user.name` and
  `user.email`, or it fails at push with "Author identity unknown". Setting them
  inside the temp repo is the fix.
- A repo whose private dependencies resolve through a credential helper or an
  `insteadOf` rewrite in the developer's config fails at push. The rewrite
  belongs in the repo's config, not in a home directory.
- `safe.directory` set in system or global config no longer applies, so a
  root-owned checkout can report "dubious ownership" at push.
- The assembler's selftest counts hermetic entries against `stages: [pre-push]`
  lines, so a new push hook without the prefix fails the selftest.
