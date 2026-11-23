#!/usr/bin/env bash
set -euo pipefail

# gitleaks through podman. pre-commit cannot drive podman (its docker_image
# language hardcodes the docker binary), so the hook calls this script. The pin
# lives in IMAGE below; pin-check.sh reports newer tags.

IMAGE="docker.io/zricethezav/gitleaks:v8.30.1"

root() { git rev-parse --show-toplevel 2>/dev/null || pwd; }

scan() { # gitleaks arguments
	if ! command -v podman >/dev/null 2>&1; then
		# A safety net that blocks every commit on a missing tool gets removed by
		# the user, which protects nothing. Say so loudly instead.
		echo "gitleaks: podman not found — SECRET SCAN SKIPPED" >&2
		return 0
	fi
	if ! podman info >/dev/null 2>&1; then
		# Same reasoning: present but unusable (no runtime, unreadable config).
		echo "gitleaks: podman cannot run containers — SECRET SCAN SKIPPED" >&2
		return 0
	fi
	podman run --rm -v "$(root):/repo:Z" -w /repo "$IMAGE" "$@"
}

selftest() {
	local fail=0 out
	tmp="$(mktemp -d)" # global: the EXIT trap reads it after this function returns
	trap 'rm -rf "$tmp"' EXIT
	mkdir -p "$tmp/bin" "$tmp/empty"
	printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@"\n' >"$tmp/bin/podman"
	chmod +x "$tmp/bin/podman"

	has() { # label, needle, haystack
		if [[ "$3" == *"$2"* ]]; then return 0; fi
		echo "selftest: $1 (missing $2)"
		fail=1
	}
	lacks() {
		if [[ "$3" != *"$2"* ]]; then return 0; fi
		echo "selftest: $1 (unexpected $2)"
		fail=1
	}

	out="$(PATH="$tmp/bin:$PATH" bash "$0")"
	has "staged scan" "--staged" "$out"
	has "redacted" "--redact" "$out"

	out="$(PATH="$tmp/bin:$PATH" PRE_COMMIT_FROM_REF=aaa PRE_COMMIT_TO_REF=bbb \
		bash "$0" --push)"
	has "pushed range" "--log-opts=aaa..bbb" "$out"
	lacks "range scans are not staged" "--staged" "$out"

	out="$(PATH="$tmp/bin:$PATH" PRE_COMMIT_FROM_REF=0000000 PRE_COMMIT_TO_REF=bbb \
		bash "$0" --push)"
	lacks "new branch has no range" "--log-opts" "$out"
	has "new branch scans history" "git" "$out"

	out="$(PATH="$tmp/bin:$PATH" bash "$0" --history)"
	lacks "history is not staged" "--staged" "$out"

	# $BASH, not bash: an empty PATH would also hide the interpreter, and a
	# command-not-found would look like the failure we are testing for
	PATH="$tmp/empty" "$BASH" "$0" >/dev/null 2>&1 || {
		echo "selftest: missing podman should warn and pass"
		fail=1
	}

	printf '#!/usr/bin/env bash\nexit 125\n' >"$tmp/bin/podman"
	has "unusable podman warns" "SKIPPED" \
		"$(PATH="$tmp/bin:$PATH" bash "$0" 2>&1)"

	[ "$fail" -eq 0 ] || {
		echo "gitleaks.sh: selftest failed"
		exit 1
	}
	echo "gitleaks.sh: selftest ok"
}

case "${1:-}" in
--push)
	from="${PRE_COMMIT_FROM_REF:-}"
	to="${PRE_COMMIT_TO_REF:-}"
	if [ -z "$from" ] || [ -z "$to" ] || [[ "$from" =~ ^0+$ ]]; then
		scan git --redact --verbose
	else
		scan git --redact --verbose --log-opts="$from..$to"
	fi
	;;
--history) scan git --redact --verbose ;;
--selftest) selftest ;;
"") scan git --staged --redact --verbose ;;
*)
	echo "gitleaks: unknown mode $1" >&2
	exit 2
	;;
esac
