#!/usr/bin/env bash
set -euo pipefail

# hadolint through podman. pre-commit cannot drive podman (its docker_image
# language hardcodes the docker binary), so the hook calls this script. The pin
# lives in IMAGE below; pin-check.sh reports newer tags.

IMAGE="docker.io/hadolint/hadolint:v2.15.1"

root() { git rev-parse --show-toplevel 2>/dev/null || pwd; }

selftest() {
  local fail=0 out
  tmp="$(mktemp -d)"  # global: the EXIT trap reads it after this function returns
  trap 'rm -rf "$tmp"' EXIT
  mkdir -p "$tmp/bin" "$tmp/empty"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@"\n' >"$tmp/bin/podman"
  chmod +x "$tmp/bin/podman"

  out="$(PATH="$tmp/bin:$PATH" bash "$0" Dockerfile)"
  if [[ "$out" != *"hadolint:v2.15.1"* ]]; then
    echo "selftest: pinned image not passed"; fail=1
  fi
  if [[ "$out" != *"Dockerfile"* ]]; then
    echo "selftest: filename not passed"; fail=1
  fi

  # deliberate lint gate: no podman means a red commit, not a silent pass
  if PATH="$tmp/empty" "$BASH" "$0" Dockerfile >/dev/null 2>&1; then
    echo "selftest: missing podman should fail"; fail=1
  fi

  [ "$fail" -eq 0 ] || { echo "hadolint.sh: selftest failed"; exit 1; }
  echo "hadolint.sh: selftest ok"
}

if [ "${1:-}" = "--selftest" ]; then selftest; exit 0; fi
if [ "$#" -eq 0 ]; then exit 0; fi

if ! command -v podman >/dev/null 2>&1; then
  echo "hadolint: podman not found — install podman, or drop the Dockerfile block." >&2
  exit 1
fi
exec podman run --rm -v "$(root):/repo:Z" -w /repo "$IMAGE" hadolint "$@"
