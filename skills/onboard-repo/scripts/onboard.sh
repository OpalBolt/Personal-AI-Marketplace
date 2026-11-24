#!/usr/bin/env bash
set -euo pipefail

# Convergent onboarding for tier solo + tracker scratch, per
# docs/workflow-contract.md: .scratch/, its .gitignore entry,
# projectinfo.md, the AGENTS.md Workflow line. Reads state, changes only
# differences, never overwrites user edits, never runs pre-commit or git.

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

die() {
	echo "onboard: $*" >&2
	exit 1
}

skill_version() { # digest of this skill's files; a skill update bumps it
	local -a files=()
	mapfile -t files < <(
		find "$HERE" -maxdepth 2 -type f \
			\( -name SKILL.md -o -name 'tier-*.md' -o -name 'tracker-*.md' \
			-o -path "$HERE/scripts/*" \) | sort
	)
	# shellcheck disable=SC2002  # one digest over every file, not one per file
	cat "${files[@]}" | sha256sum | cut -c1-12
}

append_line() { # file, line — append when missing; 1 when already there
	local f="$1" line="$2"
	if grep -qxF -- "$line" "$f" 2>/dev/null; then
		return 1
	fi
	if [ -s "$f" ] && [ -n "$(tail -c1 "$f")" ]; then
		printf '\n' >>"$f" # no trailing newline: start a fresh line
	fi
	printf '%s\n' "$line" >>"$f"
}

set_line() { # file, prefix, line — exactly one prefix line, equal to line
	local f="$1" prefix="$2" line="$3" tmp count
	if [ ! -f "$f" ]; then
		printf '%s\n' "$line" >"$f"
		return 0
	fi
	count=$(grep -c "^$prefix" "$f" || true) # grep -c prints 0 on no match
	if [ "$count" -eq 1 ] && grep -qxF -- "$line" "$f"; then
		return 1 # already the one and only prefix line
	fi
	tmp="$(mktemp)"
	awk -v line="$line" -v re="^$prefix" '
		$0 ~ re && !done { print line; done = 1; next }
		$0 ~ re { next }
		{ print }
		END { if (!done) print line }
	' "$f" >"$tmp"
	cat "$tmp" >"$f" # keep the file's own mode; mktemp would force 0600
	rm -f "$tmp"
}

onboard() { # repo, tier, tracker — prints the closing report
	local repo="$1" tier="$2" tracker="$3" stamp
	local workflow="Workflow: $tier · tracker: $tracker · main open · details: .scratch/projectinfo.md"
	local r_scratch r_ignore r_info r_agents m
	local -a manual=()

	[ -d "$repo" ] || die "$repo is not a directory"
	[ -e "$repo/.git" ] || die "$repo is not a git repository — git init first"
	stamp="$(skill_version)"

	if [ -d "$repo/.scratch" ]; then
		r_scratch=unchanged
	else
		mkdir -p "$repo/.scratch"
		r_scratch="changed (created)"
	fi

	if append_line "$repo/.gitignore" '.scratch/'; then
		r_ignore="changed (appended .scratch/)"
	else
		r_ignore=unchanged
	fi

	local info="$repo/.scratch/projectinfo.md"
	if [ ! -f "$info" ]; then
		{
			echo '# Project info'
			echo
			echo 'Untracked details behind the Workflow line in AGENTS.md.'
			echo 'The onboard-repo skill owns only the skill-version line; every other'
			echo 'line is yours to edit.'
			echo
			echo 'commands: TODO(owner) — test and lint commands for this repo'
			echo 'paths: none — solo has no worktrees'
			echo 'token source: none — tracker is scratch'
			echo "skill-version: $stamp"
		} >"$info"
		r_info="changed (created)"
	elif set_line "$info" 'skill-version:' "skill-version: $stamp"; then
		r_info="changed (updated skill-version)"
	else
		r_info=unchanged
	fi

	if set_line "$repo/AGENTS.md" 'Workflow:' "$workflow"; then
		r_agents=changed
	else
		r_agents=unchanged
	fi

	if [ ! -e "$repo/.git/hooks/pre-commit" ]; then
		manual+=("pre-commit install — no commit hook yet (setup-pre-commit, step 2)")
	fi

	echo "onboard: tier $tier · tracker $tracker"
	echo ".scratch/: $r_scratch"
	echo ".gitignore: $r_ignore"
	echo ".scratch/projectinfo.md: $r_info"
	echo "AGENTS.md: $r_agents"
	if [ "${#manual[@]}" -eq 0 ]; then
		echo "manual: none"
	else
		echo "manual:"
		for m in "${manual[@]}"; do
			echo "- $m"
		done
	fi
}

selftest() {
	local fail=0 stamp f
	stamp="$(skill_version)"
	tmp="$(mktemp -d)" # global: the EXIT trap cleans it after this returns
	trap 'rm -rf "$tmp"' EXIT

	check() { # description, file, expected text
		if ! grep -q -- "$3" "$2"; then
			echo "selftest: $1 (missing $3)"
			fail=1
		fi
	}

	# 1. bare repo: every file appears
	mkdir "$tmp/one"
	git -C "$tmp/one" init -q
	bash "$HERE/scripts/onboard.sh" -C "$tmp/one" >"$tmp/one.out" || fail=1
	[ -d "$tmp/one/.scratch" ] || {
		echo "selftest: .scratch/ missing"
		fail=1
	}
	check "gitignore entry" "$tmp/one/.gitignore" '^\.scratch/$'
	check "projectinfo commands" "$tmp/one/.scratch/projectinfo.md" '^commands:'
	check "projectinfo paths" "$tmp/one/.scratch/projectinfo.md" '^paths: none'
	check "projectinfo token source" "$tmp/one/.scratch/projectinfo.md" '^token source: none'
	check "projectinfo stamp" "$tmp/one/.scratch/projectinfo.md" "^skill-version: $stamp$"
	check "agents one-liner" "$tmp/one/AGENTS.md" \
		'^Workflow: solo · tracker: scratch · main open · details: \.scratch/projectinfo\.md$'
	check "report names the manual step" "$tmp/one.out" 'pre-commit install'

	# 2. rerun: every file byte-identical, report says unchanged
	mkdir "$tmp/snap"
	cp "$tmp/one/.gitignore" "$tmp/one/AGENTS.md" "$tmp/snap/"
	cp "$tmp/one/.scratch/projectinfo.md" "$tmp/snap/projectinfo.md"
	bash "$HERE/scripts/onboard.sh" -C "$tmp/one" >"$tmp/two.out" || fail=1
	for f in .gitignore AGENTS.md .scratch/projectinfo.md; do
		cmp -s "$tmp/snap/${f##*/}" "$tmp/one/$f" || {
			echo "selftest: rerun rewrote $f"
			fail=1
		}
	done
	check "rerun reports unchanged" "$tmp/two.out" 'unchanged'

	# 3. a user line in projectinfo.md survives, stamp stays put
	echo 'notes: user-owned line' >>"$tmp/one/.scratch/projectinfo.md"
	grep '^skill-version:' "$tmp/one/.scratch/projectinfo.md" >"$tmp/stamp.before"
	bash "$HERE/scripts/onboard.sh" -C "$tmp/one" >/dev/null || fail=1
	check "user line survives" "$tmp/one/.scratch/projectinfo.md" '^notes: user-owned line$'
	grep '^skill-version:' "$tmp/one/.scratch/projectinfo.md" >"$tmp/stamp.after"
	cmp -s "$tmp/stamp.before" "$tmp/stamp.after" || {
		echo "selftest: stamp moved without a skill update"
		fail=1
	}

	# 4. a stale stamp is restored, every other line untouched
	sed -i 's/^skill-version:.*/skill-version: deadbeefcafe/' "$tmp/one/.scratch/projectinfo.md"
	cp "$tmp/one/.scratch/projectinfo.md" "$tmp/stale.md"
	bash "$HERE/scripts/onboard.sh" -C "$tmp/one" >"$tmp/four.out" || fail=1
	check "stale stamp restored" "$tmp/one/.scratch/projectinfo.md" "^skill-version: $stamp$"
	check "stamp update reported" "$tmp/four.out" 'updated skill-version'
	diff <(grep -v '^skill-version:' "$tmp/stale.md") \
		<(grep -v '^skill-version:' "$tmp/one/.scratch/projectinfo.md") || {
		echo "selftest: stamp update rewrote user lines"
		fail=1
	}

	# 5. .gitignore already listing .scratch/ keeps its lines as they were
	mkdir "$tmp/five"
	git -C "$tmp/five" init -q
	printf 'build/\n.scratch/\nnode_modules/\n' >"$tmp/five/.gitignore"
	printf 'build/\n.scratch/\nnode_modules/\n' >"$tmp/five.want"
	bash "$HERE/scripts/onboard.sh" -C "$tmp/five" >/dev/null || fail=1
	cmp -s "$tmp/five/.gitignore" "$tmp/five.want" || {
		echo "selftest: rewrote or duplicated .gitignore lines"
		fail=1
	}

	# unsupported settings are refused, not guessed at
	if bash "$HERE/scripts/onboard.sh" -C "$tmp/five" --tier full >/dev/null 2>&1; then
		echo "selftest: accepted an unsupported tier"
		fail=1
	fi

	[ "$fail" -eq 0 ] || {
		echo "onboard.sh: selftest failed"
		exit 1
	}
	echo "onboard.sh: selftest ok"
}

tier=solo
tracker=scratch
target=""
while [ $# -gt 0 ]; do
	case "$1" in
	-C)
		target="${2:?-C needs a path}"
		shift 2
		;;
	--tier)
		tier="${2:?--tier needs a value}"
		shift 2
		;;
	--tracker)
		tracker="${2:?--tracker needs a value}"
		shift 2
		;;
	--selftest)
		selftest
		exit 0
		;;
	-h | --help)
		echo "usage: onboard.sh -C <repo> [--tier solo] [--tracker scratch]"
		echo "       convergent: a rerun changes nothing and prints a report"
		exit 0
		;;
	*) die "unknown argument $1" ;;
	esac
done

[ "$tier" = solo ] ||
	die "tier '$tier' is supported from slice 04 — this skill implements only solo"
[ "$tracker" = scratch ] ||
	die "tracker '$tracker' is supported from slice 05 — this skill implements only scratch"

onboard "${target:-.}" "$tier" "$tracker"
