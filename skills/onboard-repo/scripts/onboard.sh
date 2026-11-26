#!/usr/bin/env bash
set -euo pipefail

# Convergent onboarding for tiers solo, orchestrated and concurrent and
# trackers scratch and github, per docs/workflow-contract.md: .scratch/, its
# .gitignore entry, projectinfo.md, the AGENTS.md Workflow line, and at
# concurrent the worktree directories. Checks gh auth only when the
# tracker is github. Reads state, changes only differences, never
# overwrites user edits, never stores a token, never runs pre-commit
# or git.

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

onboard() { # repo, tier, tracker, protection — prints the closing report
	local repo="$1" tier="$2" tracker="$3" protection="$4" stamp
	local workflow="Workflow: $tier · tracker: $tracker · main $protection · details: .scratch/projectinfo.md"
	local r_scratch r_ignore r_info r_agents r_worktrees r_token="" m d paths_line token_line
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
			if [ "$tier" = concurrent ]; then
				echo 'paths: .scratch/worktrees/ — branch and subagent worktrees'
			elif [ "$tier" = orchestrated ]; then
				echo 'paths: .scratch/worktrees/ — orchestrator run worktrees'
			else
				echo 'paths: none — solo has no worktrees'
			fi
			if [ "$tracker" = github ] || [ "$tier" = concurrent ]; then
				echo 'token source: scm-token'
			else
				echo 'token source: none — tracker is scratch'
			fi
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

	# Tier convergence: concurrent needs the worktree dirs, solo needs
	# them gone — rmdir only empties them, a non-empty dir is a manual
	# step. Orchestrated owns its run dirs; onboard leaves them alone.
	local wt="$repo/.scratch/worktrees"
	if [ "$tier" = concurrent ]; then
		local -a made=()
		for d in branches subagents; do
			[ -d "$wt/$d" ] || made+=("$d/")
		done
		mkdir -p "$wt/branches" "$wt/subagents"
		if [ "${#made[@]}" -eq 0 ]; then
			r_worktrees=unchanged
		else
			r_worktrees="changed (created ${made[*]})"
		fi
	elif [ "$tier" = orchestrated ]; then
		r_worktrees=unchanged
	else
		local -a gone=() kept=()
		for d in branches subagents; do
			[ -d "$wt/$d" ] || continue
			if rmdir "$wt/$d" 2>/dev/null; then
				gone+=("$d/")
			else
				kept+=("$d")
			fi
		done
		rmdir "$wt" 2>/dev/null || true # goes too when the move emptied it
		for d in "${kept[@]}"; do
			manual+=(".scratch/worktrees/$d is not empty — tier $tier has no worktrees; clear it by hand if stale")
		done
		if [ "${#gone[@]}" -gt 0 ]; then
			r_worktrees="changed (removed ${gone[*]})"
		elif [ "${#kept[@]}" -gt 0 ]; then
			r_worktrees="unchanged (${kept[*]} kept, not empty)"
		else
			r_worktrees=unchanged
		fi
	fi

	# The paths line is the owner's, never rewritten — a mismatch with the
	# tier is reported, not fixed.
	paths_line="$(grep '^paths:' "$info" || true)"
	if [ -n "$paths_line" ] && [ "$tier" != solo ] && ! grep -q '.scratch/worktrees' <<<"$paths_line"; then
		manual+=("paths in .scratch/projectinfo.md names no worktrees — tier $tier expects .scratch/worktrees/; edit that line by hand")
	elif [ -n "$paths_line" ] && [ "$tier" = solo ] && grep -q '.scratch/worktrees' <<<"$paths_line"; then
		manual+=("paths in .scratch/projectinfo.md still names .scratch/worktrees — tier solo has no worktrees; edit that line by hand")
	fi

	# The token line is the owner's, never rewritten — a mismatch with
	# the tracker or the old placeholder is reported, not fixed. The
	# gate fails closed on TODO(owner), so every tracker and tier must
	# report it.
	token_line="$(grep '^token source:' "$info" || true)"
	if grep -q 'TODO(owner)' <<<"$token_line"; then
		manual+=("token source in .scratch/projectinfo.md is the old TODO(owner) placeholder — the gate fails closed on that value; set none or scm-token by hand")
	elif [ -n "$token_line" ] && [ "$tracker" = github ] && grep -q '^token source: none' <<<"$token_line"; then
		manual+=("token source in .scratch/projectinfo.md still says none — tracker github needs a token; edit that line by hand")
	fi

	# Token check: only when the tracker is github. Read only — a
	# missing or unauthenticated gh is a manual step for the owner; the
	# run never stores or echoes a token.
	if [ "$tracker" = github ]; then
		if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
			r_token=ok
		else
			r_token=missing
			manual+=("GH_TOKEN missing — mint a scoped token outside the sandbox and pass it in")
		fi
	fi

	if [ ! -e "$repo/.git/hooks/pre-commit" ]; then
		manual+=("pre-commit install — no commit hook yet (setup-pre-commit, step 2)")
	fi

	echo "onboard: tier $tier · tracker $tracker · main $protection"
	echo ".scratch/: $r_scratch"
	echo ".gitignore: $r_ignore"
	echo ".scratch/projectinfo.md: $r_info"
	echo "AGENTS.md: $r_agents"
	echo "worktrees: $r_worktrees"
	if [ -n "$r_token" ]; then
		echo "gh auth: $r_token"
	fi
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
	if bash "$HERE/scripts/onboard.sh" -C "$tmp/five" --tier bogus >/dev/null 2>&1; then
		echo "selftest: accepted an unsupported tier"
		fail=1
	fi

	# 6. solo → concurrent → solo: dirs appear at concurrent, everything
	# survives
	mkdir "$tmp/six"
	git -C "$tmp/six" init -q
	printf 'Workflow: solo · tracker: scratch · main open · details: .scratch/projectinfo.md\n' >"$tmp/six/AGENTS.md"
	bash "$HERE/scripts/onboard.sh" -C "$tmp/six" >/dev/null || fail=1
	echo 'notes: user-owned line' >>"$tmp/six/.scratch/projectinfo.md"
	bash "$HERE/scripts/onboard.sh" -C "$tmp/six" --tier concurrent >"$tmp/six-concurrent.out" || fail=1
	[ -d "$tmp/six/.scratch/worktrees/branches" ] || {
		echo "selftest: concurrent created no branches dir"
		fail=1
	}
	[ -d "$tmp/six/.scratch/worktrees/subagents" ] || {
		echo "selftest: concurrent created no subagents dir"
		fail=1
	}
	check "concurrent one-liner" "$tmp/six/AGENTS.md" \
		'^Workflow: concurrent · tracker: scratch · main open · details: \.scratch/projectinfo\.md$'
	check "stale solo paths flagged at concurrent" "$tmp/six-concurrent.out" 'names no worktrees'

	# 7. concurrent again: byte-identical files, report says unchanged
	mkdir "$tmp/snap6"
	cp "$tmp/six/.gitignore" "$tmp/six/AGENTS.md" "$tmp/snap6/"
	cp "$tmp/six/.scratch/projectinfo.md" "$tmp/snap6/projectinfo.md"
	bash "$HERE/scripts/onboard.sh" -C "$tmp/six" --tier concurrent >"$tmp/seven.out" || fail=1
	for f in .gitignore AGENTS.md .scratch/projectinfo.md; do
		cmp -s "$tmp/snap6/${f##*/}" "$tmp/six/$f" || {
			echo "selftest: concurrent rerun rewrote $f"
			fail=1
		}
	done
	check "concurrent rerun reports unchanged" "$tmp/seven.out" 'unchanged'

	bash "$HERE/scripts/onboard.sh" -C "$tmp/six" --tier solo >"$tmp/six-solo.out" || fail=1
	[ ! -e "$tmp/six/.scratch/worktrees" ] || {
		echo "selftest: solo left empty worktree dirs behind"
		fail=1
	}
	check "solo one-liner restored" "$tmp/six/AGENTS.md" \
		'^Workflow: solo · tracker: scratch · main open · details: \.scratch/projectinfo\.md$'
	check "user line survives every move" "$tmp/six/.scratch/projectinfo.md" \
		'^notes: user-owned line$'
	bash "$HERE/scripts/onboard.sh" -C "$tmp/six" --tier orchestrated >/dev/null || fail=1
	check "orchestrated one-liner" "$tmp/six/AGENTS.md" \
		'^Workflow: orchestrated · tracker: scratch · main open · details: \.scratch/projectinfo\.md$'
	[ ! -e "$tmp/six/.scratch/worktrees" ] || {
		echo "selftest: orchestrated created worktree dirs"
		fail=1
	}

	# 8. downgrade over a non-empty worktrees dir: kept, reported as manual
	mkdir "$tmp/eight"
	git -C "$tmp/eight" init -q
	bash "$HERE/scripts/onboard.sh" -C "$tmp/eight" >/dev/null || fail=1
	bash "$HERE/scripts/onboard.sh" -C "$tmp/eight" --tier concurrent >/dev/null || fail=1
	printf 'keep me\n' >"$tmp/eight/.scratch/worktrees/branches/wip.txt"
	bash "$HERE/scripts/onboard.sh" -C "$tmp/eight" --tier solo >"$tmp/eight.out" || fail=1
	check "non-empty dir kept" "$tmp/eight/.scratch/worktrees/branches/wip.txt" 'keep me'
	check "non-empty dir reported" "$tmp/eight.out" 'not empty'
	[ ! -e "$tmp/eight/.scratch/worktrees/subagents" ] || {
		echo "selftest: empty sibling dir not removed on downgrade"
		fail=1
	}

	# 9. the gh token check runs only when the tracker is github; scratch
	# never invokes gh in any tier. The fake gh logs every call and
	# prints a token value nothing may leak.
	mkdir "$tmp/bin"
	cat >"$tmp/bin/gh" <<EOF
#!/usr/bin/env bash
printf 'called\n' >>"$tmp/gh-calls"
echo 'gho_FAKELEAKTOKEN0000000000000000' # a token value gh might print
if [ "\${FAKE_GH_EXIT:-0}" -ne 0 ]; then
	echo "fake gh: staged auth failure" >&2
fi
exit "\${FAKE_GH_EXIT:-0}"
EOF
	chmod +x "$tmp/bin/gh"
	PATH="$tmp/bin:$PATH"

	mkdir "$tmp/nine"
	git -C "$tmp/nine" init -q
	FAKE_GH_EXIT=1 bash "$HERE/scripts/onboard.sh" -C "$tmp/nine" >"$tmp/nine.out" || fail=1
	bash "$HERE/scripts/onboard.sh" -C "$tmp/nine" --tier orchestrated >"$tmp/nine-b.out" || fail=1
	check "orchestrated scratch token source" "$tmp/nine/.scratch/projectinfo.md" '^token source: none'
	[ ! -e "$tmp/gh-calls" ] || {
		echo "selftest: scratch solo/orchestrated invoked gh"
		fail=1
	}
	if grep -q 'gh auth:' "$tmp/nine.out" "$tmp/nine-b.out"; then
		echo "selftest: scratch solo/orchestrated ran the token check"
		fail=1
	fi

	# tracker github, solo tier: the check runs; a good auth stays quiet
	mkdir "$tmp/ten"
	git -C "$tmp/ten" init -q
	bash "$HERE/scripts/onboard.sh" -C "$tmp/ten" --tracker github >"$tmp/ten.out" || fail=1
	check "github tracker auth ok" "$tmp/ten.out" 'gh auth: ok'
	check "github tracker token source line" "$tmp/ten/.scratch/projectinfo.md" '^token source: scm-token$'
	if grep -q 'GH_TOKEN missing' "$tmp/ten.out"; then
		echo "selftest: authed gh reported a missing token"
		fail=1
	fi

	# a failing auth is a manual step in the report
	FAKE_GH_EXIT=1 bash "$HERE/scripts/onboard.sh" -C "$tmp/ten" --tracker github >"$tmp/ten-fail.out" || fail=1
	check "failing auth is a manual step" "$tmp/ten-fail.out" 'GH_TOKEN missing'

	# tier concurrent never checks gh on the scratch tracker
	mkdir "$tmp/eleven"
	git -C "$tmp/eleven" init -q
	bash "$HERE/scripts/onboard.sh" -C "$tmp/eleven" --tier concurrent >"$tmp/eleven.out" || fail=1
	check "concurrent scratch token source" "$tmp/eleven/.scratch/projectinfo.md" '^token source: scm-token$'
	if grep -q 'gh auth:' "$tmp/eleven.out"; then
		echo "selftest: concurrent tier ran the token check at scratch"
		fail=1
	fi

	# a tracker move to github flags a stale "none" token line
	mkdir "$tmp/twelve"
	git -C "$tmp/twelve" init -q
	bash "$HERE/scripts/onboard.sh" -C "$tmp/twelve" >/dev/null || fail=1
	bash "$HERE/scripts/onboard.sh" -C "$tmp/twelve" --tracker github >"$tmp/twelve.out" || fail=1
	check "stale token line flagged on tracker move" "$tmp/twelve.out" 'still says none'

	# protection: picked at concurrent, refused below it
	mkdir "$tmp/thirteen"
	git -C "$tmp/thirteen" init -q
	bash "$HERE/scripts/onboard.sh" -C "$tmp/thirteen" --tier concurrent --protection protected >/dev/null || fail=1
	check "protected one-liner" "$tmp/thirteen/AGENTS.md" \
		'^Workflow: concurrent · tracker: scratch · main protected · details: \.scratch/projectinfo\.md$'
	if bash "$HERE/scripts/onboard.sh" -C "$tmp/thirteen" --tier solo --protection protected >/dev/null 2>&1; then
		echo "selftest: accepted protection below concurrent"
		fail=1
	fi

	# the old TODO(owner) placeholder survives a rerun untouched and is
	# reported as a manual step: the gate fails closed on it
	mkdir "$tmp/fourteen"
	git -C "$tmp/fourteen" init -q
	bash "$HERE/scripts/onboard.sh" -C "$tmp/fourteen" >/dev/null || fail=1
	sed -i 's/^token source:.*/token source: TODO(owner) — where GH_TOKEN comes from (env or owner-exposed file)/' \
		"$tmp/fourteen/.scratch/projectinfo.md"
	cp "$tmp/fourteen/.scratch/projectinfo.md" "$tmp/snap14"
	bash "$HERE/scripts/onboard.sh" -C "$tmp/fourteen" >"$tmp/fourteen.out" || fail=1
	cmp -s "$tmp/snap14" "$tmp/fourteen/.scratch/projectinfo.md" || {
		echo "selftest: rerun rewrote the TODO(owner) token line"
		fail=1
	}
	check "TODO(owner) reported" "$tmp/fourteen.out" 'TODO(owner)'

	# a hand-edited token line survives a rerun
	mkdir "$tmp/fifteen"
	git -C "$tmp/fifteen" init -q
	bash "$HERE/scripts/onboard.sh" -C "$tmp/fifteen" >/dev/null || fail=1
	sed -i 's/^token source:.*/token source: scm-token — my pick/' "$tmp/fifteen/.scratch/projectinfo.md"
	cp "$tmp/fifteen/.scratch/projectinfo.md" "$tmp/snap15"
	bash "$HERE/scripts/onboard.sh" -C "$tmp/fifteen" >/dev/null || fail=1
	cmp -s "$tmp/snap15" "$tmp/fifteen/.scratch/projectinfo.md" || {
		echo "selftest: rerun rewrote a hand-edited token line"
		fail=1
	}

	# no token value may land in any written file
	if grep -rq --exclude-dir=.git 'gho_FAKELEAKTOKEN' "$tmp/nine" "$tmp/ten" "$tmp/eleven" "$tmp/twelve"; then
		echo "selftest: a token value leaked into a file"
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
protection=open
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
	--protection)
		protection="${2:?--protection needs a value}"
		shift 2
		;;
	--selftest)
		selftest
		exit 0
		;;
	-h | --help)
		echo "usage: onboard.sh -C <repo> [--tier solo|orchestrated|concurrent] [--tracker scratch|github] [--protection open|protected]"
		echo "       convergent: a rerun changes nothing and prints a report"
		exit 0
		;;
	*) die "unknown argument $1" ;;
	esac
done

case "$tier" in
solo | orchestrated | concurrent) ;;
*) die "unknown tier '$tier' — pick solo, orchestrated or concurrent" ;;
esac
case "$tracker" in
scratch | github) ;;
*) die "unknown tracker '$tracker' — pick scratch or github" ;;
esac
case "$protection" in
open | protected) ;;
*) die "unknown protection '$protection' — pick open or protected" ;;
esac
if [ "$protection" = protected ] && [ "$tier" != concurrent ]; then
	die "protection protected needs tier concurrent — solo and orchestrated are always main open"
fi

onboard "${target:-.}" "$tier" "$tracker" "$protection"
