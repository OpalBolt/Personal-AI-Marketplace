#!/usr/bin/env bash
set -euo pipefail

# Everything this repo can verify alone: shell syntax, python syntax, and each
# script's own --selftest. Runs from .githooks/pre-commit and by hand.

cd "$(dirname "$0")/.."
fail=0

for f in $(git ls-files '*.sh'); do
	bash -n "$f" || {
		echo "syntax: $f"
		fail=1
	}
done

for f in $(git ls-files '*.py'); do
	python3 -c 'import sys; compile(open(sys.argv[1]).read(), sys.argv[1], "exec")' "$f" ||
		{
			echo "syntax: $f"
			fail=1
		}
done

selftest() {
	# A hook exports GIT_DIR and friends; the selftest builds its own fixture
	# repo, so the inherited values would point every nested git call back here.
	env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_PREFIX \
		-u GIT_COMMON_DIR -u GIT_OBJECT_DIRECTORY "$@" >/dev/null 2>&1 ||
		{
			echo "selftest: $*"
			fail=1
		}
}

selftest bash skills/orchestrator/worktree.sh --selftest
selftest bash skills/orchestrator/evidence.sh --selftest
selftest bash skills/setup-pre-commit/scripts/assemble.sh --selftest
selftest bash skills/onboard-repo/scripts/onboard.sh --selftest # spill: register the new skill's selftest
selftest bash skills/onboard-repo/scripts/token.sh --selftest
selftest bash skills/onboard-repo/scripts/recipes/github.sh --selftest
for f in skills/retro/*/session.py skills/orchestrator/pi/canary.py; do
	selftest python3 "$f" --selftest
done

[ "$fail" -eq 0 ] || {
	echo "check.sh: failed"
	exit 1
}
echo "check.sh: ok"
