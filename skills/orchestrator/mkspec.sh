#!/bin/bash
# Render the worker spec for one slice into <topic-dir>/orch/<slug>.worker.md.
# --fix renders a fix spec from reviewer findings into <slug>.fix.md instead,
# so the initial worker spec stays on disk.
# usage: mkspec.sh <repo> <topic-dir> <slice-file> [notes-file]
#        mkspec.sh --fix <repo> <topic-dir> <slice-file> <issues-file>
#        mkspec.sh --selftest
# env: TRUST_CMD  self-check command for the repo (optional)
#      PLAN_DOC   overall plan or glossary the worker reads first (optional)
set -euo pipefail

die() {
	echo "mkspec.sh: $*" >&2
	exit 1
}

# shared guardrails: the fix spec must carry these exactly as the worker spec does
guards() {
	cat <<EOT
## Rules
- The orchestrator owns version control. You never run git — not even read-only commands like status or diff.
- Lane discipline: touch only what this slice needs (its code, tests, and the docs it names). A one-hop fix to keep another file valid is allowed, marked \`# spill: <reason>\`. Anything further is a note, not a change.
- \`# spill:\` markers left by earlier plans are not yours to resolve; ignore them.
- Every acceptance criterion with a checkbox is required.

## Budget — hard rules
- Read only what you need: this spec, then the files the notes name. Never repeat an identical grep or read.
- Make your first edit within 20 tool calls. If after 40 tool calls you still have no edit, or you cannot decide something, STOP and report blocked with the exact question. A blocked report beats a loop.
- Aim for the smallest diff that meets the checkboxes.

## Self-check
$check

## Report
End with: status (done | partial | blocked), files changed, how each acceptance criterion is met, tool calls made, and any notes or spills.
EOT
}

selftest() {
	root=$(cd "$(dirname "$0")/../.." && pwd)
	mkdir -p "$root/.scratch"
	# fixture lives under .scratch: the sandbox only grants writes there
	fx=$(mktemp -d "$root/.scratch/mkspec-selftest.XXXXXX")
	trap 'rm -rf "$fx"' EXIT

	printf 'goal: alpha\n' >"$fx/01-alpha.md"
	printf 'a note\n' >"$fx/notes.md"
	printf 'the reviewer finding\n' >"$fx/issues.md"
	topic=$fx/topic

	# normal mode writes <slug>.worker.md
	"$0" . "$topic" "$fx/01-alpha.md" "$fx/notes.md" >/dev/null
	worker=$topic/orch/alpha.worker.md
	[ -f "$worker" ] || die "selftest: no worker spec"
	grep -q '^# Worker spec — alpha' "$worker" || die "selftest: worker title"
	grep -q 'a note' "$worker" || die "selftest: worker notes missing"

	# fix mode writes <slug>.fix.md and leaves the worker spec alone
	fixout=$("$0" --fix . "$topic" "$fx/01-alpha.md" "$fx/issues.md")
	fix=$topic/orch/alpha.fix.md
	[ "$fixout" = "$fix" ] || die "selftest: fix path '$fixout'"
	[ -f "$worker" ] || die "selftest: worker spec overwritten"
	grep -q '^# Fix spec — alpha' "$fix" || die "selftest: fix title"
	grep -q 'goal: alpha' "$fix" || die "selftest: fix lost the slice"
	grep -q 'the reviewer finding' "$fix" || die "selftest: fix lost the findings"

	# Rules, Budget, Self-check and Report match the worker spec byte for byte
	cmp <(sed -n '/^## Rules/,$p' "$worker") <(sed -n '/^## Rules/,$p' "$fix") \
		|| die "selftest: fix guardrails differ from worker"
	echo "mkspec selftest ok"
}

if [ "${1:-}" = --selftest ]; then
	selftest
	exit 0
fi

fix=0
if [ "${1:-}" = --fix ]; then
	fix=1
	shift
fi
repo=$1
topic=$2
slice=$3
extra=${4:-}

# drop the NN- prefix: scratch file names must never start with a digit,
# or slice discovery ([0-9][0-9]-*.md) would pick them up as slices
slug=$(basename "${slice%.md}")
slug=${slug#*-}

if [ -n "${TRUST_CMD:-}" ]; then
	check="Self-check: \`cd $repo && $TRUST_CMD\` must pass (baseline: all green)."
else
	check="No trust command for this repo. Verify your change another way and say how."
fi

mkdir -p "$topic/orch"
if [ "$fix" = 1 ]; then
	[ -n "$extra" ] || die "--fix needs an issues file"
	out="$topic/orch/$slug.fix.md"
	{
		cat <<EOT
# Fix spec — $slug

Repo: $repo. Work only in this repo.

## Your slice (goal, scope, acceptance criteria)
$(cat "$slice")

## Reviewer findings — the required fixes
$(cat "$extra")

## Context to read first
- The files the findings name, and nothing else. Follow existing patterns.

EOT
		guards
	} >"$out"
else
	out="$topic/orch/$slug.worker.md"
	{
		cat <<EOT
# Worker spec — $slug

Repo: $repo. Work only in this repo.

## Your slice (goal, scope, acceptance criteria)
$(cat "$slice")

## Implementation notes from the orchestrator
$([ -n "$extra" ] && cat "$extra" || echo "(none)")

## Context to read first
$([ -n "${PLAN_DOC:-}" ] && echo "- $PLAN_DOC — the overall plan this slice belongs to.")
- The files the notes name, and the code you will change. Follow existing patterns.

EOT
		guards
	} >"$out"
fi
echo "$out"
