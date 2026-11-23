#!/usr/bin/env bash
set -euo pipefail

# Report each container hook's pinned image tag against the newest tag in its
# registry. Reports, never gates: an offline or curl-less machine still exits 0.

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

split_ref() { # ref -> "registry repo tag"
  local ref="$1" tag repo first
  tag="${ref##*:}"
  ref="${ref%:*}"
  first="${ref%%/*}"
  if [[ "$first" == *.* ]]; then repo="${ref#*/}"; else first="docker.io"; repo="$ref"; fi
  printf '%s %s %s\n' "$first" "$repo" "$tag"
}

pick_newest() { # pinned tag, JSON tags on stdin -> newest matching tag
  local pinned="$1" suffix
  suffix="${pinned##*[0-9]}"  # a variant suffix like -alpine must survive the filter
  grep -oE '"[A-Za-z0-9][A-Za-z0-9._-]*"' | tr -d '"' |
    grep -E "^v?[0-9]+(\.[0-9]+)+${suffix}\$" |
    sort -V | tail -1
}

tags_json() { # registry, repo
  case "$1" in
    docker.io)
      curl -fsSL --max-time 10 \
        "https://hub.docker.com/v2/repositories/$2/tags?page_size=100&ordering=last_updated"
      ;;
    ghcr.io)
      local token
      token="$(curl -fsSL --max-time 10 \
        "https://ghcr.io/token?scope=repository:$2:pull&service=ghcr.io" |
        sed -n 's/.*"token":"\([^"]*\)".*/\1/p')"
      [ -n "$token" ] || return 1
      curl -fsSL --max-time 10 -H "Authorization: Bearer $token" \
        "https://ghcr.io/v2/$2/tags/list"
      ;;
    *) return 1 ;;
  esac
}

main() {
  command -v curl >/dev/null 2>&1 ||
    { echo "pin-check: curl not found — pins not checked"; return 0; }

  local f ref registry repo pinned newest found=0 name
  for f in "$HERE"/*.sh; do
    name="$(basename "$f")"
    [ "$name" = "pin-check.sh" ] && continue
    while read -r ref; do
      [ -n "$ref" ] || continue
      read -r registry repo pinned <<<"$(split_ref "$ref")"
      found=1
      if ! newest="$(tags_json "$registry" "$repo" 2>/dev/null | pick_newest "$pinned")" ||
         [ -z "$newest" ]; then
        printf '%s: pinned %s (registry unavailable, not checked)\n' "$name" "$pinned"
      elif [ "$newest" = "$pinned" ]; then
        printf '%s: pinned %s (current)\n' "$name" "$pinned"
      else
        printf '%s: pinned %s, newest %s — bump IMAGE\n' "$name" "$pinned" "$newest"
      fi
    done < <(grep -o '^IMAGE="[^"]*"' "$f" 2>/dev/null | cut -d'"' -f2)
  done

  [ "$found" = 1 ] || echo "pin-check: no container hooks found in $HERE"
  echo "pin-check: only these images are pinned; host tools are whatever PATH has."
}

selftest() {
  local fail=0 hub suffix pinned
  t() {
    if [ "$2" = "$3" ]; then return 0; fi
    echo "selftest: $1 (want '$2', got '$3')"; fail=1
  }

  t "full ref" "docker.io zricethezav/gitleaks v8.30.1" \
    "$(split_ref docker.io/zricethezav/gitleaks:v8.30.1)"
  t "bare ref defaults to docker.io" "docker.io zricethezav/gitleaks v8.30.1" \
    "$(split_ref zricethezav/gitleaks:v8.30.1)"
  t "ghcr ref" "ghcr.io gitleaks/gitleaks v8.30.1" \
    "$(split_ref ghcr.io/gitleaks/gitleaks:v8.30.1)"
  t "no tag" "docker.io hadolint/hadolint latest" \
    "$(split_ref hadolint/hadolint:latest)"

  hub='{"results":[{"name":"latest"},{"name":"v8.29.0"},{"name":"v8.30.1"},{"name":"v8.30.0"}]}'
  t "newest wins" "v8.30.1" "$(printf '%s' "$hub" | pick_newest v8.29.0)"

  suffix='{"tags":["v2.15.1-debian","v2.15.1-alpine","v2.16.0"]}'
  t "variant suffix kept" "v2.15.1-alpine" "$(printf '%s' "$suffix" | pick_newest v2.15.1-alpine)"
  t "plain pin ignores variants" "v2.16.0" "$(printf '%s' "$suffix" | pick_newest v2.15.0)"

  [ "$fail" -eq 0 ] || { echo "pin-check.sh: selftest failed"; exit 1; }
  echo "pin-check.sh: selftest ok"
}

case "${1:-}" in
  --selftest) selftest ;;
  "") main ;;
  *) echo "pin-check: unknown argument $1" >&2; exit 2 ;;
esac
