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

# hag has no .sh suffix, so the loop above misses it.
bash -n skills/onboard-repo/scripts/hag || {
	echo "syntax: skills/onboard-repo/scripts/hag"
	fail=1
}

for f in $(git ls-files '*.py'); do
	python3 -c 'import sys; compile(open(sys.argv[1]).read(), sys.argv[1], "exec")' "$f" ||
		{
			echo "syntax: $f"
			fail=1
		}
done

hag_proof() {
	# Offline proof for the Launcher. hag resolves its sibling token.sh from
	# its own location, so PATH shadowing cannot fake it: the proof copies hag
	# into a fixture dir beside a fake token.sh and runs the copy with a fake
	# nono first on PATH. The fake nono logs one argv element per line and
	# exits 42; the fake token.sh mints a path under a throwaway dir (unless
	# HAG_NO_MINT=1) and logs the pids session-stop gets.
	local tmp rc pid path n
	tmp=$(mktemp -d)

	cat >"$tmp/nono" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >>"$NONO_LOG"
exit 42
EOF
	cat >"$tmp/pi" <<'EOF'
#!/usr/bin/env bash
:
EOF
	chmod +x "$tmp/nono" "$tmp/pi"
	cat >"$tmp/token.sh" <<'EOF'
#!/usr/bin/env bash
case $1 in
session-start)
	[ -n "${HAG_NO_MINT:-}" ] || printf '%s\n' "$MINT_DIR/$2.token" ;;
session-stop)
	printf '%s\n' "$2" >>"$STOP_LOG" ;;
esac
EOF
	cp skills/onboard-repo/scripts/hag "$tmp/hag"

	rc=0
	HAG_NO_MINT='' MINT_DIR="$tmp/run" STOP_LOG="$tmp/stop.log" NONO_LOG="$tmp/nono-mint.log" \
		PATH="$tmp:$PATH" bash "$tmp/hag" pi </dev/null >/dev/null 2>&1 || rc=$?
	path=$(grep "^$tmp/run/" "$tmp/nono-mint.log" | head -1) || true
	pid=$(basename "${path:-x}" .token)
	n=$(grep -c -- --read-file "$tmp/nono-mint.log" || true)
	[ "$n" -eq 1 ] || {
		echo "hag proof: wanted one --read-file in the nono argv, got $n"
		fail=1
	}
	n=$(grep -c "^$tmp/run/" "$tmp/nono-mint.log" || true)
	[ "$n" -eq 1 ] || {
		echo "hag proof: wanted one runtime-dir element in the nono argv, got $n"
		fail=1
	}
	grep -A1 '^--read-file$' "$tmp/nono-mint.log" | grep -qxF "$path" || {
		echo "hag proof: --read-file is not immediately followed by the minted path"
		fail=1
	}
	[ "$rc" -eq 42 ] || {
		echo "hag proof: wanted nono's exit 42, got $rc"
		fail=1
	}
	[ "$(cat "$tmp/stop.log" 2>/dev/null)" = "$pid" ] || {
		echo "hag proof: session-stop wanted hag's pid $pid, got '$(cat "$tmp/stop.log" 2>/dev/null)'"
		fail=1
	}

	rc=0
	HAG_NO_MINT=1 MINT_DIR="$tmp/run" STOP_LOG="$tmp/stop2.log" NONO_LOG="$tmp/nono-silent.log" \
		PATH="$tmp:$PATH" bash "$tmp/hag" pi </dev/null >/dev/null 2>&1 || rc=$?
	n=$(grep -c -- --read-file "$tmp/nono-silent.log" || true)
	[ "$n" -eq 0 ] || {
		echo "hag proof: a silent token.sh still added --read-file"
		fail=1
	}
	n=$(grep -c "^$tmp/run/" "$tmp/nono-silent.log" || true)
	[ "$n" -eq 0 ] || {
		echo "hag proof: a silent token.sh still passed a runtime-dir element"
		fail=1
	}
	[ "$rc" -eq 42 ] || {
		echo "hag proof: silent run wanted nono's exit 42, got $rc"
		fail=1
	}

	rm -rf "$tmp"
}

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
hag_proof
selftest bash skills/onboard-repo/scripts/recipes/github.sh --selftest
for f in skills/retro/*/session.py skills/orchestrator/pi/canary.py; do
	selftest python3 "$f" --selftest
done

[ "$fail" -eq 0 ] || {
	echo "check.sh: failed"
	exit 1
}
echo "check.sh: ok"
