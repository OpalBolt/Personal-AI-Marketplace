# Container hooks run through wrapper scripts, not pre-commit's docker language

> Superseded by [0002](0002-gitleaks-runs-natively.md).

pre-commit's `docker_image` and `docker` hook languages hardcode the `docker`
binary, so they cannot drive rootless podman, and upstream declined to change
it. Every hook whose tool lives in a container — gitleaks, hadolint — therefore
calls a small versioned wrapper script that runs `podman run` itself, which also
keeps the pinned image tag and the "podman is missing" guard in one readable
place instead of a 200-character YAML `entry:`.

## Considered options

- `podman-docker` shim: zero-maintenance, but a missing or misconfigured shim
  fails as invisible breakage rather than a clear error message.
- Upstream container hooks as-is: requires a running `docker` daemon, which is
  the thing podman was adopted to avoid.
