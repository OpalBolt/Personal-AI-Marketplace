# Gitleaks runs natively on its defaults, not through podman

Supersedes [0001](0001-container-hooks-use-wrapper-scripts.md): gitleaks
first, then hadolint left the containers. hadolint was the last container
hook, and podman is unreachable in the sandbox the work happens in, so its
lint gate could never run there. It now runs as `mise x hadolint@2.15.1 --
hadolint`: mise installs the binary user-space, no container runtime and no
root involved. No wrapper, no image pin, no pin check — the version sits in
the hook entry, the one pin left.

The editing environment is a nono sandbox, and an OS-level sandbox cannot reach
a container runtime. The podman-based scan degraded to a SKIPPED warning on
every commit there, so the safety net protected nothing where the work happens.
gitleaks now runs straight from the pre-commit entries — staged changes at
commit, full history at push — on the binary's embedded default rules, with no
wrapper script and no committed config.

A committed gitleaks.toml was tried and dropped: it re-created what the defaults
already ship, and its trigger — "the distro build has no embedded rules" — was
a false alarm. The test secrets were the documented EXAMPLE keys, which the
defaults allowlist on purpose. A repo that needs extra rules or allowlists adds
its own gitleaks.toml with `useDefault = true`, which extends the defaults.

## Considered options

- Keep podman and skip with a warning: already the behavior, and it made the scan dead weight inside the sandbox.
- Scan only the pushed range at push: needs PRE_COMMIT_FROM_REF plumbing in a wrapper; a full-history scan is one entry line.
