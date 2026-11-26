#!/bin/bash
# Run the trust command and the slice diff into <topic-dir>/orch/<slug>.evidence.md.
# Prints the trust exit line; the output itself stays on disk, out of context.
# usage: evidence.sh <worktree> <topic-dir> <slice-file> <main>
#   Runs inside the Worktree, so the trust command sees the slice's own tree.
#   The diff starts at the Branch point — the merge-base with <main>'s HEAD —
#   so main's later commits stay out of it.
#        evidence.sh --selftest
# env: TRUST_CMD  the command that builds trust in this repo (default: skip)
set -euo pipefail

die() {
	echo "evidence.sh: $*" >&2
	exit 1
}

build() {
	wt=$1
	topic=$2
	slice=$3
	main=$4
	slug=$(basename "${slice%.md}")
	slug=${slug#*-}
	e="$topic/orch/$slug.evidence.md"

	cd "$wt"
	base=$(git merge-base HEAD "$(git -C "$main" rev-parse HEAD)")
	{
		echo "# Evidence $slug"
		echo
		echo "## Trust: ${TRUST_CMD:-none}"
		echo '```'
		if [ -n "${TRUST_CMD:-}" ]; then
			# pipefail off for this pipeline: a failing trust run is data, not an abort
			set +o pipefail
			timeout 900 bash -c "$TRUST_CMD" 2>&1 | tail -40
			rc=${PIPESTATUS[0]}
			set -o pipefail
			echo "exit=$rc"
		else
			echo "exit=0 (no trust command)"
		fi
		echo '```'
		echo
		echo "## git diff $base..HEAD"
		echo '```diff'
		git diff "$base..HEAD"
		echo '```'
	} >"$e"
	grep '^exit=' "$e"
}

selftest() {
	root=$(cd "$(dirname "$0")/../.." && pwd)
	mkdir -p "$root/.scratch"
	# fixture repo lives under .scratch: the sandbox only grants writes there
	fx=$(mktemp -d "$root/.scratch/evidence-selftest.XXXXXX")
	trap 'rm -rf "$fx"' EXIT
	worktree_sh=$(dirname "$0")/worktree.sh

	git -C "$fx" init -q
	git -C "$fx" config user.email t@t
	git -C "$fx" config user.name t
	echo .scratch/ >"$fx/.gitignore"
	echo base >"$fx/f.txt"
	git -C "$fx" add .
	git -C "$fx" commit -qm init
	base=$(git -C "$fx" rev-parse HEAD)

	topic=$fx/.scratch/topic
	mkdir -p "$topic/orch"
	echo '# slice' >"$topic/01-alpha.md"
	wt=$("$worktree_sh" new "$fx" t1 alpha)

	# the slice commits in the worktree, then main moves on its own
	echo slice >"$wt/g.txt"
	git -C "$wt" add .
	git -C "$wt" commit -qm "slice edit"
	echo main >>"$fx/f.txt"
	git -C "$fx" commit -qam "main edit"

	out=$(env TRUST_CMD=pwd "$0" "$wt" "$topic" "$topic/01-alpha.md" "$fx")
	[ "$out" = "exit=0" ] || die "selftest: want 'exit=0', got '$out'"
	e=$topic/orch/alpha.evidence.md
	grep -q "^## git diff $base" "$e" || die "selftest: diff does not start at the branch point"
	grep -q '^+slice' "$e" || die "selftest: slice change missing from the diff"
	! grep -q '^+main' "$e" || die "selftest: main's own commit leaked into the diff"
	grep -qF "$wt" "$e" || die "selftest: trust command did not run in the worktree"

	"$worktree_sh" clean "$fx" "$wt"
	echo ok
}

case ${1:-} in
--selftest) selftest ;;
*) build "$@" ;;
esac
