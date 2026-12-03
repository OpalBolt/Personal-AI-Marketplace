#!/bin/bash
# Render the reviewer spec for one slice into <topic-dir>/orch/<slug>.review.md.
# Expects the evidence file at <topic-dir>/orch/<slug>.evidence.md (see evidence.sh).
# usage: mkreview.sh <repo> <topic-dir> <slice-file> [--rereview <prior-issues-file>]
#        mkreview.sh --selftest
# A re-review checks only the prior issues and the fix; it does not hunt for new nits.
set -euo pipefail

die() {
	echo "mkreview.sh: $*" >&2
	exit 1
}

build() {
	repo=$1
	topic=$2
	slice=$3
	slug=$(basename "${slice%.md}")
	slug=${slug#*-}
	ev="$topic/orch/$slug.evidence.md"
	out="$topic/orch/$slug.review.md"

	case $# in
	3) prior= ;;
	5)
		[ "$4" = --rereview ] || die "unknown argument: $4"
		prior=$5
		[ -f "$prior" ] || die "no such issues file: $prior"
		;;
	*) die "usage: mkreview.sh <repo> <topic-dir> <slice-file> [--rereview <prior-issues-file>]" ;;
	esac

	if [ -n "$prior" ]; then
		scope="## Scope: re-review
This is a re-review after a fix round. Check ONLY: (a) every prior issue below
is fixed; (b) the fix introduced no regression and no unmet acceptance criterion.
Do NOT hunt for new edge-case nits outside the prior issues and the fix diff.

### Prior issues
$(cat "$prior")"
	else
		scope="## Scope: first review
Review the whole slice against its acceptance criteria."
	fi

	cat >"$out" <<EOT
# Review spec — $slug

Repo: $repo. You are read-only: you judge, you never edit.

REQUIRED READ FIRST: $ev — it holds the trust-command output and the full
committed diff for this slice. Do not ask for the diff; it is there.

## Slice under review
$(cat "$slice")

$scope

## Review on two axes, in one pass
1. Spec: is every checkbox acceptance criterion met by the diff? Name any unmet one.
2. Standards: bugs, unsafe behaviour, missing tests for new logic, needless code, out-of-lane changes (beyond one-hop, or \`# spill:\` markers without a reason).

## Blocking bar
Only these block: an unmet acceptance criterion, a real bug or unsafe behaviour,
or an out-of-lane change. Edge-case polish, style preferences and speculative
nits never block.

## Return
A verdict, not an essay. First line: \`VERDICT: approve\` or \`VERDICT: issues\`.
If issues, a numbered list: file:line — problem — required fix. Only blocking
issues go here. Then, optionally, a \`Notes:\` section for the non-blocking
polish. State how you confirmed the tests.
EOT
	echo "$out"
}

selftest() {
	root=$(cd "$(dirname "$0")/../.." && pwd)
	mkdir -p "$root/.scratch"
	# under .scratch: the sandbox only grants writes there
	fx=$(mktemp -d "$root/.scratch/mkreview-selftest.XXXXXX")
	trap 'rm -rf "$fx"' EXIT
	mkdir -p "$fx/orch"
	printf -- '- [ ] add the thing\n' >"$fx/01-alpha.md"
	printf 'f.txt:1 — missing the thing — add it\n' >"$fx/prior.md"

	expect() { grep -q "$2" "$1" || die "selftest: $1 lacks '$2'"; }

	# first review: whole-slice scope, no prior issues
	out=$(build "$fx" "$fx" "$fx/01-alpha.md")
	[ "$out" = "$fx/orch/alpha.review.md" ] || die "selftest: wrong output path '$out'"
	expect "$out" 'Scope: first review'
	expect "$out" 'add the thing'
	expect "$out" 'Only these block'
	expect "$out" 'VERDICT: approve'
	! grep -q 'Prior issues' "$out" || die "selftest: first review lists prior issues"

	# re-review: prior issues included, narrow scope, no nit hunting
	out=$(build "$fx" "$fx" "$fx/01-alpha.md" --rereview "$fx/prior.md")
	expect "$out" 'Scope: re-review'
	expect "$out" 'missing the thing'
	expect "$out" 'Do NOT hunt for new edge-case nits'
	expect "$out" 'Only these block'

	# bad arguments are refused
	if (build "$fx" "$fx" "$fx/01-alpha.md" --rereview "$fx/nope" 2>/dev/null); then
		die "selftest: missing issues file accepted"
	fi
	if (build "$fx" "$fx" "$fx/01-alpha.md" --bogus "$fx/prior.md" 2>/dev/null); then
		die "selftest: unknown flag accepted"
	fi
	echo ok
}

case ${1:-} in
--selftest) selftest ;;
*) build "$@" ;;
esac
