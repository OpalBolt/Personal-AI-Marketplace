#!/usr/bin/env bash
set -euo pipefail

# Scoped, short-lived SCM session tokens: gate, Host, secret cache, Refresher,
# Recipe dispatch, exit cleanup, status (spec: .scratch/scm-token/spec.md). Fail closed everywhere:
# a closed gate is one line on stderr, nothing on stdout, exit 0 — the launch
# continues without a session token.

self="${BASH_SOURCE[0]}" # the Refresher re-execs this file detached, so it spawns from this path
self_dir="${self%/*}"
[ "$self_dir" != "$self" ] || self_dir=.

usage() {
	echo "usage: token.sh session-start <pid> <repo-dir> | token.sh session-stop <pid> | token.sh status [<pid>] | token.sh --selftest" >&2
	exit 2
}

gate_closed() { # why — one stderr line, no stdout, exit 0; never touches Bitwarden
	echo "token: gate closed — $1" >&2
	exit 0
}

mint_failed() { # why — the gate passed but nothing minted: one stderr line, no session file, exit 1
	echo "token: mint failed — $1" >&2
	exit 1
}

host_from_url() { # git remote url → Host hostname, scp and url forms
	local url="$1"
	case "$url" in
	*://*)
		url="${url#*://}" # https://host/path and ssh://git@host/path
		url="${url%%/*}"
		url="${url#*@}"
		;;
	*)
		url="${url%%:*}" # scp form git@host:path
		url="${url#*@}"
		;;
	esac
	[ -n "$url" ] && printf '%s\n' "$url"
}

scm_from_host() { # host — the one SCM map: sets scm and scm_reason, returns 1 when nothing maps
	# why — one map line per SCM: adding one is a case line here plus a recipes/<scm>.sh file
	case "$1" in
	github.com) scm=github ;;
	*)
		scm_reason="no Recipe for Host $1"
		return 1
		;;
	esac
}

scm_from_repo() { # repo — Host from the origin url plus the SCM map: sets scm_host, scm and scm_reason
	local repo="$1" url
	scm_reason="no origin remote in $repo"
	if ! url="$(git -C "$repo" remote get-url origin 2>/dev/null)"; then
		return 1
	fi
	scm_reason="no Host in origin url $url"
	scm_host="$(host_from_url "$url")" || return 1
	scm_from_host "$scm_host" || return 1
}

mint_token() { # host, scm, pid — the cache fill, the Recipe mint, the session file write
	# why — one mint path for session_start and the Refresher's re-mints
	# results travel as globals: mint_error on failure, mint_token_file and mint_expiry on success
	local host="$1" scm="$2" pid="$3"
	local runtime="$XDG_RUNTIME_DIR/scm-token"
	local recipes="${SCM_TOKEN_RECIPES:-$self_dir/recipes}" # the one test seam: the selftest points this at fake Recipes
	local secret="$runtime/secrets/$host.secret" params="$runtime/secrets/$host.params"
	local minted token key item notes fields
	[ -f "$recipes/$scm.sh" ] || {
		mint_error="no Recipe file $recipes/$scm.sh"
		return 1
	}
	# why — sourced, not executed: scm_mint runs in this shell and returns the minted line
	# shellcheck disable=SC1090 # the Recipe file is picked at runtime by Host
	. "$recipes/$scm.sh"
	if [ ! -f "$secret" ]; then # first mint of the day: fill the cache from Bitwarden so one unlock serves the day
		if [ -n "${BW_SESSION:-}" ]; then
			key="$BW_SESSION"
		elif ! key="$(bw unlock --raw 2>/dev/null)" || [ -z "$key" ]; then
			mint_error="no BW_SESSION and bw unlock failed"
			return 1
		fi
		if ! item="$(BW_SESSION="$key" bw get item "scm-token/$host" 2>/dev/null)"; then
			mint_error="bw lookup scm-token/$host failed"
			return 1
		fi
		notes="$(jq -er '.notes | select(length > 0)' <<<"$item" 2>/dev/null)" || {
			mint_error="bw item scm-token/$host has no notes"
			return 1
		}
		fields="$(jq -r '.fields[]? | "\(.name)=\(.value)"' <<<"$item" 2>/dev/null)" || {
			mint_error="bw item scm-token/$host has unreadable fields"
			return 1
		}
		# params first, secret last: the secret is the refill trigger, so a partial write heals on the next mint
		(umask 077 && printf '%s\n' "$fields" >"$params" && printf '%s\n' "$notes" >"$secret") || {
			mint_error="cannot write the secret cache for $host"
			return 1
		}
	fi
	minted="$(scm_mint "$host" "$secret" "$params")" || {
		mint_error="scm_mint for $scm exited nonzero"
		return 1
	}
	case "$minted" in # the Recipe contract: one line, <token>TAB<expiry epoch>
	'' | *$'\n'*)
		mint_error="scm_mint for $scm printed no single line"
		return 1
		;;
	esac
	IFS=$'\t' read -r token mint_expiry <<<"$minted"
	[ -n "$token" ] || {
		mint_error="scm_mint for $scm printed no token"
		return 1
	}
	case "$mint_expiry" in # an exact integer: a stray CR must not abort the Refresher's arithmetic
	'' | *[!0-9]*)
		mint_error="scm_mint for $scm printed expiry '${mint_expiry:-empty}', not an epoch"
		return 1
		;;
	esac
	mint_token_file="$runtime/sessions/$pid/$host.token"
	(umask 077 && printf '%s\n' "$token" >"$mint_token_file") || {
		mint_error="cannot write $mint_token_file"
		return 1
	}
}

refresher() { # pid, repo, expiry — re-mint ten minutes before expiry; a failed re-mint retries every minute
	# every cycle re-derives Host and SCM so a remote may change mid-session
	local pid="$1" repo="$2" expiry="$3"
	local runtime="$XDG_RUNTIME_DIR/scm-token"
	local delay
	while :; do
		delay=$((expiry - $(date +%s) - 600))
		[ "$delay" -ge 1 ] || delay=1 # an expiry inside the margin, as in the selftest, re-mints on the next wake
		sleep "$delay"
		while :; do # every wake checks the session dir first, retries included, so a removed session always ends the loop
			[ -d "$runtime/sessions/$pid" ] || exit 0
			if ! scm_from_repo "$repo"; then
				printf 'token: re-mint failed — %s\n' "$scm_reason"
				sleep 60
				continue
			fi
			if ! mint_token "$scm_host" "$scm" "$pid"; then
				printf 'token: re-mint failed — %s\n' "$mint_error" # the spawn redirects land this in refresher.log
				sleep 60
				continue
			fi
			expiry=$mint_expiry
			# keep status's time-left fresh: the file session_start wrote, not in the spec layout block
			(umask 077 && printf '%s\n' "$expiry" >"$runtime/sessions/$pid/expiry")
			break
		done
	done
}

refresher_start() { # pid, repo, expiry — spawn the re-mint loop detached from the terminal
	local pid="$1" repo="$2" expiry="$3"
	local dir="$XDG_RUNTIME_DIR/scm-token/sessions/$pid"
	# why — stdin from /dev/null and stdout+stderr in the log keep all three off the TTY; nohup outlives the launcher
	nohup bash "$self" _refresher "$pid" "$repo" "$expiry" </dev/null >>"$dir/refresher.log" 2>&1 &
	printf '%s\n' "$!" >"$dir/refresher.pid"
}

session_start() { # pid, repo-dir — the gate, the Host, the layout, the Recipe mint, the detached Refresher
	local pid="$1" repo="$2" info value
	info="$repo/.scratch/projectinfo.md"
	if [ ! -f "$info" ]; then
		gate_closed "no token source line — no $info"
	fi
	value="$(sed -n 's/^token source:[[:space:]]*//p' "$info" | head -n1)"
	value="${value%%[[:space:]]*}" # the first word; a trailing — comment is allowed
	[ "$value" = scm-token ] || gate_closed "token source '${value:-missing}' mints nothing"
	scm_from_repo "$repo" || gate_closed "$scm_reason"
	[ -n "${XDG_RUNTIME_DIR:-}" ] || gate_closed "XDG_RUNTIME_DIR is unset"
	local runtime="$XDG_RUNTIME_DIR/scm-token"
	if ! mkdir -p "$runtime/secrets" "$runtime/sessions/$pid" 2>/dev/null ||
		! chmod 0700 "$runtime"; then
		gate_closed "cannot create $runtime"
	fi
	if ! mint_token "$scm_host" "$scm" "$pid"; then
		mint_failed "$mint_error"
	fi
	# expiry feeds status's time-left: not in the spec layout block, never granted to the sandbox
	(umask 077 && printf '%s\n' "$mint_expiry" >"$runtime/sessions/$pid/expiry")
	refresher_start "$pid" "$repo" "$mint_expiry"
	printf '%s\n' "$mint_token_file" # absolute path — the Launcher grants exactly this one file
}

session_stop() { # pid — kill the Refresher, revoke the session token, delete the session dir
	# why — exit cleanup is best-effort by contract: nothing-exists is one stderr line with exit 0,
	# a revoke gap is one stderr line, and the Launcher's exit never fails at cleanup
	local pid="$1"
	case "$pid" in # a pid is a plain integer: anything else must never reach rm -rf
	'' | *[!0-9]*)
		printf 'token: session-stop — pid %s is not a pid, nothing to clean\n' "$pid" >&2
		exit 0
		;;
	esac
	local dir="${XDG_RUNTIME_DIR:-}/scm-token/sessions/$pid"
	if [ ! -d "$dir" ]; then
		echo "token: session-stop — no session for pid $pid, nothing to clean" >&2
		exit 0
	fi
	local f rpid token_file=""
	if [ -f "$dir/refresher.pid" ] && IFS= read -r rpid <"$dir/refresher.pid" && kill -0 "$rpid" 2>/dev/null; then
		kill "$rpid" 2>/dev/null || true # a kill that races is harmless: the dir-gone check ends the loop anyway
	fi
	for f in "$dir"/*.token; do
		if [ -f "$f" ]; then # the file name carries the Host, so the stop needs no repo
			token_file="$f"
			break
		fi
	done
	if [ -n "$token_file" ]; then
		revoke_token "$token_file" || true # the revoke must never abort the cleanup
	fi
	rm -rf "$dir"
}

revoke_token() { # token-file — best-effort: skip silently without scm_revoke, one stderr line on any gap
	local file="$1" host recipes token
	host="${file##*/}"
	host="${host%.token}"
	recipes="${SCM_TOKEN_RECIPES:-$self_dir/recipes}"
	if ! scm_from_host "$host" || [ ! -f "$recipes/$scm.sh" ]; then
		echo "token: session-stop — no Recipe for Host $host, skipping the revoke" >&2
		return 0
	fi
	# why — sourced, not executed: scm_revoke runs in this shell where declare -F can see it
	# shellcheck disable=SC1090 # the Recipe file is picked at runtime by Host
	. "$recipes/$scm.sh"
	declare -F scm_revoke >/dev/null || return 0 # a Recipe without revoke skips silently by design
	IFS= read -r token <"$file"
	scm_revoke "$host" "$token" || echo "token: session-stop — scm_revoke for $host failed, the session dir is deleted anyway" >&2
}

session_status() { # [pid] — Host, time left, Refresher PID, the last re-mint error; never the token value
	local pid="${1:-}" runtime="${XDG_RUNTIME_DIR:-}/scm-token"
	local dir f best="" host="-" expiry now left="-" rpid="-" line
	if [ -n "$pid" ]; then
		case "$pid" in # a pid is a plain integer, as session-stop: fail closed before any path is built
		*[!0-9]*)
			echo "token: status — pid $pid is not a pid" >&2
			exit 1
			;;
		esac
		dir="$runtime/sessions/$pid"
	else
		for f in "$runtime"/sessions/*/; do # the newest dir by mtime: pids are not monotonic
			[ -d "$f" ] || continue
			if [ -z "$best" ] || [ "$f" -nt "$best" ]; then
				best="$f"
			fi
		done
		[ -n "$best" ] || {
			echo "token: status — no session" >&2
			exit 1
		}
		dir="${best%/}"
	fi
	[ -d "$dir" ] || {
		echo "token: status — no session for pid $pid" >&2
		exit 1
	}
	for f in "$dir"/*.token; do # the file name carries the Host, as session-stop
		if [ -f "$f" ]; then
			host="${f##*/}"
			host="${host%.token}"
			break
		fi
	done
	if [ -f "$dir/expiry" ] && IFS= read -r expiry <"$dir/expiry"; then
		case "$expiry" in
		'' | *[!0-9]*) ;; # an unreadable expiry keeps the dash
		*)
			now="$(date +%s)"
			left=$((expiry - now))
			[ "$left" -ge 0 ] || left=0 # expired reads 0m
			left="$((left / 60))m"      # floor minutes
			;;
		esac
	fi
	if [ -f "$dir/refresher.pid" ] && IFS= read -r rpid <"$dir/refresher.pid" && kill -0 "$rpid" 2>/dev/null; then
		: # a live refresher keeps its pid
	else
		rpid="-" # missing or dead: a dash, never a stale number
	fi
	printf 'Host: %s\nTime left: %s\nRefresher PID: %s\n' "$host" "$left" "$rpid"
	if [ -f "$dir/refresher.log" ]; then # the last failed re-mint, verbatim from the log
		line="$(grep 're-mint failed' "$dir/refresher.log" | tail -n1 || true)"
		if [ -n "$line" ]; then
			printf '%s\n' "$line"
		fi
	fi
}

selftest() { # offline: fixture repos, a fake bw, a fake sleep, a fake Recipe, a private runtime dir
	local fail=0 desc repo pid status rt token_file
	tmp="$(mktemp -d)"              # global: the EXIT trap cleans it after this returns
	trap 'reap; rm -rf "$tmp"' EXIT # reap is defined below; by trap time every spawned Refresher has a pid file here

	unset DISPLAY WAYLAND_DISPLAY BW_SESSION # the launch env: headless, stdin not a terminal, no vault session
	export XDG_RUNTIME_DIR="$tmp/xdg"
	mkdir -p "$XDG_RUNTIME_DIR"

	# the fake bw is first on PATH, so no case can reach the real vault or the network:
	# every call is logged, and the flag files steer unlock and lookup failures per case
	mkdir "$tmp/bin"
	cat >"$tmp/bin/bw" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$tmp/bw-calls"
case "\$1 \$2" in
"unlock --raw")
	[ -e "$tmp/bw-unlock-fails" ] && exit 1
	printf 'fakesession\n'
	;;
"get item"*)
	[ -e "$tmp/bw-item-fails" ] && exit 1
	cat "$tmp/item.json"
	;;
esac
EOF
	chmod +x "$tmp/bin/bw"
	# the fake sleep keeps the Refresher cases fast: every short wait shrinks to a fraction, and a
	# far-expiry wait parks until the fixture goes away, so parked refreshers mint nothing and reaping stays exact
	cat >"$tmp/bin/sleep" <<EOF
#!/usr/bin/env bash
PATH="\${PATH#*:}" # the real sleep, not this fake again
d=\${1:-0}
if [ "\${d%%.*}" -gt 3600 ]; then
	while [ -d "$tmp" ]; do
		sleep 0.1
	done
	exit 0
fi
printf '%s\n' "sleep \$*" >>"$tmp/sleep-calls"
exec sleep 0.02
EOF
	chmod +x "$tmp/bin/sleep"
	PATH="$tmp/bin:$PATH"

	# the Recipe seam: SCM_TOKEN_RECIPES points the dispatch at fake Recipes
	mkdir "$tmp/recipes"
	cat >"$tmp/recipes/github.sh" <<EOF
scm_mint() { # fake Recipe: log the three arguments and the params it got, mint a fixed token
	printf '%s\n' "\$1 \$2 \$3" >>"$tmp/mint-args"
	cp "\$3" "$tmp/mint-params"
	printf 'faketoken\t9999999999\n'
}
EOF
	export SCM_TOKEN_RECIPES="$tmp/recipes"

	fixture() { # name, token-source line; an empty line leaves no projectinfo
		mkdir -p "$tmp/$1/.scratch"
		git -C "$tmp/$1" init -q
		if [ -n "$2" ]; then
			printf '%s\n' "$2" >"$tmp/$1/.scratch/projectinfo.md"
		fi
	}

	closed() { # description, repo — exit 0, nothing on stdout
		desc="$1" repo="$2"
		status=0
		bash "$self" session-start 4242 "$repo" >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
		[ "$status" -eq 0 ] || {
			echo "selftest: $desc exited $status"
			fail=1
		}
		[ ! -s "$tmp/out" ] || {
			echo "selftest: $desc wrote to stdout"
			fail=1
		}
	}

	open_ok() { # description, repo, pid — the fake mint ran: absolute token path on stdout, 0600 file with the token
		desc="$1" repo="$2" pid="$3"
		status=0
		bash "$self" session-start "$pid" "$repo" >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
		[ "$status" -eq 0 ] || {
			echo "selftest: $desc exited $status"
			fail=1
		}
		rt="$XDG_RUNTIME_DIR/scm-token"
		token_file="$rt/sessions/$pid/github.com.token"
		[ "$(cat "$tmp/out")" = "$token_file" ] || {
			echo "selftest: $desc printed '$(cat "$tmp/out")', not $token_file"
			fail=1
		}
		[ ! -s "$tmp/err" ] || {
			echo "selftest: $desc wrote to stderr"
			fail=1
		}
		[ -d "$rt/secrets" ] || {
			echo "selftest: $desc made no secrets/"
			fail=1
		}
		[ -d "$rt/sessions/$pid" ] || {
			echo "selftest: $desc made no sessions/$pid/"
			fail=1
		}
		[ "$(stat -c %a "$rt")" = 700 ] || {
			echo "selftest: $desc left $rt at mode $(stat -c %a "$rt")"
			fail=1
		}
		[ -f "$token_file" ] || {
			echo "selftest: $desc wrote no session file"
			fail=1
		}
		[ "$(stat -c %a "$token_file")" = 600 ] || {
			echo "selftest: $desc left the token file at mode $(stat -c %a "$token_file")"
			fail=1
		}
		[ "$(cat "$token_file")" = faketoken ] || {
			echo "selftest: $desc minted '$(cat "$token_file")', not faketoken"
			fail=1
		}
	}

	reap() { # kill every Refresher a case left behind, via its pid file
		local f pid
		for f in "$XDG_RUNTIME_DIR"/scm-token/sessions/*/refresher.pid; do
			[ -f "$f" ] || continue
			IFS= read -r pid <"$f" || continue
			kill "$pid" 2>/dev/null || true
		done
	}

	poll() { # description, command… — rerun the command until it passes, about five seconds at the most
		desc="$1"
		shift
		local i=0
		while [ "$i" -lt 100 ]; do
			"$@" && return 0
			sleep 0.05
			i=$((i + 1))
		done
		echo "selftest: $desc never happened"
		fail=1
	}

	token_changed() { [ "$(cat "$1")" != "$2" ]; }
	log_failures() { [ "$(grep -c 're-mint failed' "$1")" -ge "$2" ]; }
	gone() { ! kill -0 "$1" 2>/dev/null; }

	stopped() { # description, pid, refresher-pid — a clean stop: exit 0, silent, dir gone, refresher gone
		desc="$1"
		status=0
		bash "$self" session-stop "$2" >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
		[ "$status" -eq 0 ] || {
			echo "selftest: $desc exited $status"
			fail=1
		}
		[ ! -s "$tmp/out" ] || {
			echo "selftest: $desc wrote to stdout"
			fail=1
		}
		[ ! -s "$tmp/err" ] || {
			echo "selftest: $desc wrote to stderr"
			fail=1
		}
		[ ! -e "$rt/sessions/$2" ] || {
			echo "selftest: $desc left the session dir"
			fail=1
		}
		poll "$desc: the refresher died" gone "$3"
	}

	fixture noinfo ''
	fixture none 'token source: none — tracker is scratch'
	fixture unknown 'token source: TODO(owner) — where GH_TOKEN comes from'
	fixture noremote 'token source: scm-token'
	fixture ok 'token source: scm-token'
	git -C "$tmp/ok" remote add origin git@github.com:owner/repo.git
	fixture okhttps 'token source: scm-token'
	git -C "$tmp/okhttps" remote add origin https://github.com/owner/repo.git

	closed 'missing projectinfo' "$tmp/noinfo"
	closed 'token source none' "$tmp/none"
	closed 'unknown token source' "$tmp/unknown"
	[ ! -e "$tmp/bw-calls" ] || {
		echo "selftest: a closed gate called bw"
		fail=1
	}

	closed 'no origin remote' "$tmp/noremote"
	[ -s "$tmp/err" ] || {
		echo "selftest: no origin remote printed no stderr line"
		fail=1
	}
	[ ! -e "$XDG_RUNTIME_DIR/scm-token" ] || {
		echo "selftest: no origin remote built the layout"
		fail=1
	}

	# the first mint fills the cache from the fake vault; BW_SESSION is set so nothing prompts
	rt="$XDG_RUNTIME_DIR/scm-token"
	secret_file="$rt/secrets/github.com.secret"
	params_file="$rt/secrets/github.com.params"
	expect_params="$(printf 'APP_ID=app-123\nINSTALLATION_ID=inst-456')"
	export BW_SESSION=fakesession
	cat >"$tmp/item.json" <<'EOF'
{"notes":"fakesecret","fields":[{"name":"APP_ID","value":"app-123"},{"name":"INSTALLATION_ID","value":"inst-456"}]}
EOF

	open_ok 'first mint fills the cache' "$tmp/ok" 4242
	reap # the case's Refresher parks on the far expiry; kill it so nothing outlives the case
	[ "$(cat "$tmp/bw-calls")" = "get item scm-token/github.com" ] || {
		echo "selftest: the first mint called bw: $(cat "$tmp/bw-calls")"
		fail=1
	}
	[ "$(stat -c %a "$secret_file")" = 600 ] || {
		echo "selftest: the secret cache is at mode $(stat -c %a "$secret_file")"
		fail=1
	}
	[ "$(cat "$secret_file")" = fakesecret ] || {
		echo "selftest: the secret cache holds '$(cat "$secret_file")'"
		fail=1
	}
	[ "$(stat -c %a "$params_file")" = 600 ] || {
		echo "selftest: the params cache is at mode $(stat -c %a "$params_file")"
		fail=1
	}
	[ "$(cat "$params_file")" = "$expect_params" ] || {
		echo "selftest: the params cache holds '$(cat "$params_file")'"
		fail=1
	}
	[ "$(cat "$tmp/mint-params")" = "$expect_params" ] || {
		echo "selftest: the Recipe got params '$(cat "$tmp/mint-params")'"
		fail=1
	}

	open_ok 'https remote reads the cache' "$tmp/okhttps" 43
	reap
	open_ok 'second mint reads the cache' "$tmp/ok" 4243
	reap
	[ "$(wc -l <"$tmp/bw-calls")" -eq 1 ] || {
		echo "selftest: a cached mint called bw again: $(cat "$tmp/bw-calls")"
		fail=1
	}
	[ "$(wc -l <"$tmp/mint-args")" -eq 3 ] || {
		echo "selftest: the fake Recipe was called $(wc -l <"$tmp/mint-args") times, not three"
		fail=1
	}
	[ "$(head -n1 "$tmp/mint-args")" = "github.com $secret_file $params_file" ] || {
		echo "selftest: the fake Recipe got '$(head -n1 "$tmp/mint-args")'"
		fail=1
	}

	mint_fail() { # description, fake scm_mint body — exit 1, one stderr line, no session file
		desc="$1"
		cat >"$tmp/recipes/github.sh" <<EOF
scm_mint() { $2 ; }
EOF
		status=0
		bash "$self" session-start 7777 "$tmp/ok" >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
		[ "$status" -eq 1 ] || {
			echo "selftest: $desc exited $status"
			fail=1
		}
		[ ! -s "$tmp/out" ] || {
			echo "selftest: $desc wrote to stdout"
			fail=1
		}
		[ "$(wc -l <"$tmp/err")" -eq 1 ] || {
			echo "selftest: $desc printed $(wc -l <"$tmp/err") lines on stderr"
			fail=1
		}
		[ ! -e "$rt/sessions/7777/github.com.token" ] || {
			echo "selftest: $desc left a session file"
			fail=1
		}
	}

	mint_fail 'silent mint' ':'
	mint_fail 'broken mint' 'return 1'
	mint_fail 'non-numeric expiry' "printf 'faketoken\\t9999999999\\r'"

	fill_fail() { # description, repo, pid — a failed cache fill: exit 1, one stderr line, no cache, no session file
		desc="$1" repo="$2" pid="$3"
		status=0
		bash "$self" session-start "$pid" "$repo" >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
		[ "$status" -eq 1 ] || {
			echo "selftest: $desc exited $status"
			fail=1
		}
		[ ! -s "$tmp/out" ] || {
			echo "selftest: $desc wrote to stdout"
			fail=1
		}
		[ "$(wc -l <"$tmp/err")" -eq 1 ] || {
			echo "selftest: $desc printed $(wc -l <"$tmp/err") lines on stderr"
			fail=1
		}
		[ ! -e "$rt/secrets/github.com.secret" ] || {
			echo "selftest: $desc left a secret file"
			fail=1
		}
		[ ! -e "$rt/secrets/github.com.params" ] || {
			echo "selftest: $desc left a params file"
			fail=1
		}
		[ ! -e "$rt/sessions/$pid/github.com.token" ] || {
			echo "selftest: $desc left a session file"
			fail=1
		}
	}

	# a failed lookup leaves nothing behind
	rm -f "$secret_file" "$params_file"
	touch "$tmp/bw-item-fails"
	fill_fail 'failed bw lookup' "$tmp/ok" 5001
	rm "$tmp/bw-item-fails"

	# empty notes is a lookup failure too: nothing is written
	cat >"$tmp/item.json" <<'EOF'
{"notes":"","fields":[{"name":"APP_ID","value":"app-123"}]}
EOF
	fill_fail 'empty notes' "$tmp/ok" 5003

	# no BW_SESSION and a failed unlock leaves nothing behind
	unset BW_SESSION
	touch "$tmp/bw-unlock-fails"
	fill_fail 'failed unlock' "$tmp/ok" 5002
	rm "$tmp/bw-unlock-fails"

	fixture unknownhost 'token source: scm-token'
	git -C "$tmp/unknownhost" remote add origin git@git.example.org:owner/repo.git
	closed 'unknown Host' "$tmp/unknownhost"
	[ ! -e "$rt/sessions/4242/git.example.org.token" ] || {
		echo "selftest: unknown Host left a session file"
		fail=1
	}

	# --- the Refresher: re-mint before expiry, survive a failed mint, die with the session dir ---

	# per-call tokens expiring at now+2s: the wake margin is already past, so the loop runs flat out
	# while the fake sleep shrinks its waits; the flag file holds the failure across three sightings
	# and removes itself on the third, holding that mint until the test releases the retry
	cat >"$tmp/recipes/github.sh" <<EOF
scm_mint() {
	local n f
	n=\$(( \$(cat "$tmp/mint-count" 2>/dev/null || echo 0) + 1 ))
	printf '%s\n' "\$n" >"$tmp/mint-count"
	if [ -e "$tmp/mint-fails" ]; then
		f=\$(( \$(cat "$tmp/mint-fails" 2>/dev/null || echo 0) + 1 ))
		printf '%s\n' "\$f" >"$tmp/mint-fails"
		printf 'failed %s\n' "\$n" >>"$tmp/ref-mints"
		if [ "\$f" -ge 3 ]; then
			rm -f "$tmp/mint-fails"
			while [ ! -e "$tmp/mint-release" ] && [ -d "$tmp" ]; do
				sleep 0.05
			done
		fi
		return 1
	fi
	printf 'tok%s\t%s\n' "\$n" "\$(( \$(date +%s) + 2 ))"
}
EOF
	rm -f "$tmp/mint-count" "$tmp/ref-mints" "$tmp/bw-calls" "$tmp/sleep-calls" "$tmp/mint-fails" "$tmp/mint-release"
	export BW_SESSION=fakesession # the failed-unlock case unset it
	cat >"$tmp/item.json" <<'EOF'
{"notes":"fakesecret","fields":[{"name":"APP_ID","value":"app-123"},{"name":"INSTALLATION_ID","value":"inst-456"}]}
EOF

	# a short-expiry session: the refresher replaces the token well before the fake expiry
	status=0
	bash "$self" session-start 6001 "$tmp/ok" >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
	[ "$status" -eq 0 ] || {
		echo "selftest: refresher session-start exited $status"
		fail=1
	}
	[ ! -s "$tmp/err" ] || {
		echo "selftest: refresher session-start wrote to stderr"
		fail=1
	}
	token6001="$rt/sessions/6001/github.com.token"
	log6001="$rt/sessions/6001/refresher.log"
	[ "$(cat "$tmp/out")" = "$token6001" ] || {
		echo "selftest: refresher session-start printed '$(cat "$tmp/out")'"
		fail=1
	}
	[ -f "$rt/sessions/6001/refresher.pid" ] || {
		echo "selftest: refresher session-start wrote no refresher.pid"
		fail=1
	}
	[ -f "$log6001" ] || {
		echo "selftest: refresher session-start wrote no refresher.log"
		fail=1
	}
	rpid6001="$(cat "$rt/sessions/6001/refresher.pid")"
	# detached: stdin from /dev/null, stdout and stderr in the log
	[ "$(readlink "/proc/$rpid6001/fd/0")" = /dev/null ] || {
		echo "selftest: refresher stdin is $(readlink "/proc/$rpid6001/fd/0" 2>/dev/null), not /dev/null"
		fail=1
	}
	[ "$(readlink "/proc/$rpid6001/fd/1")" = "$log6001" ] || {
		echo "selftest: refresher stdout is $(readlink "/proc/$rpid6001/fd/1" 2>/dev/null), not the log"
		fail=1
	}
	[ "$(readlink "/proc/$rpid6001/fd/2")" = "$log6001" ] || {
		echo "selftest: refresher stderr is $(readlink "/proc/$rpid6001/fd/2" 2>/dev/null), not the log"
		fail=1
	}
	before="$(cat "$token6001")"
	poll 'the refresher replaced the token' token_changed "$token6001" "$before"
	[ "$(stat -c %a "$token6001")" = 600 ] || {
		echo "selftest: the re-mint left the token file at mode $(stat -c %a "$token6001")"
		fail=1
	}
	# status of a live session: the expiry file it reads, Host, minutes left, the live Refresher PID
	[ -f "$rt/sessions/6001/expiry" ] || {
		echo "selftest: the live session wrote no expiry file"
		fail=1
	}
	status=0
	bash "$self" status 6001 >"$tmp/status-6001" 2>"$tmp/err" </dev/null || status=$?
	[ "$status" -eq 0 ] || {
		echo "selftest: status 6001 exited $status"
		fail=1
	}
	[ ! -s "$tmp/err" ] || {
		echo "selftest: status 6001 wrote to stderr"
		fail=1
	}
	grep -qx 'Host: github.com' "$tmp/status-6001" || {
		echo "selftest: status 6001 shows no Host: $(cat "$tmp/status-6001")"
		fail=1
	}
	grep -Eqx 'Time left: [0-9]+m' "$tmp/status-6001" || {
		echo "selftest: status 6001 shows no minutes left: $(cat "$tmp/status-6001")"
		fail=1
	}
	grep -qx "Refresher PID: $rpid6001" "$tmp/status-6001" || {
		echo "selftest: status 6001 shows no live Refresher PID: $(cat "$tmp/status-6001")"
		fail=1
	}
	reap # one live loop at a time, so the failure flag below lands in the right log

	# a failing re-mint: the failure holds across three wakes, the old file stays until the
	# flag clears, the log gains one error per failure, and the retry after that wins
	status=0
	bash "$self" session-start 6002 "$tmp/ok" >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
	[ "$status" -eq 0 ] || {
		echo "selftest: failing-mint session-start exited $status"
		fail=1
	}
	token6002="$rt/sessions/6002/github.com.token"
	log6002="$rt/sessions/6002/refresher.log"
	# frozen before the first failure: this is the content a failed re-mint must keep
	frozen="$(cat "$token6002")"
	touch "$tmp/mint-fails"
	poll 'two re-mint failures hit the log' log_failures "$log6002" 2
	# the third sighting is held by the fake until the test releases it, so no mint can win here
	[ "$(cat "$token6002")" = "$frozen" ] || {
		echo "selftest: the failed re-mint did not keep the old session file"
		fail=1
	}
	touch "$tmp/mint-release"
	poll 'the retry minted a new token' token_changed "$token6002" "$frozen"
	[ "$(grep -c 're-mint failed' "$log6002")" -eq 3 ] || {
		echo "selftest: expected three failures in the log, got $(grep -c 're-mint failed' "$log6002")"
		fail=1
	}
	[ "$(grep -c '^failed' "$tmp/ref-mints")" -eq 3 ] || {
		echo "selftest: expected three failed mints, got $(grep -c '^failed' "$tmp/ref-mints")"
		fail=1
	}
	grep -qx 'sleep 60' "$tmp/sleep-calls" || {
		echo "selftest: the failed re-mint did not wait a minute: $(cat "$tmp/sleep-calls" 2>/dev/null)"
		fail=1
	}
	[ "$(cat "$tmp/bw-calls")" = "get item scm-token/github.com" ] || {
		echo "selftest: a warm-cache re-mint called bw: $(cat "$tmp/bw-calls")"
		fail=1
	}
	# status during failed re-mints: the LAST error appears verbatim, the refresher still alive
	status=0
	bash "$self" status 6002 >"$tmp/status-6002" 2>"$tmp/err" </dev/null || status=$?
	[ "$status" -eq 0 ] || {
		echo "selftest: status 6002 exited $status"
		fail=1
	}
	[ ! -s "$tmp/err" ] || {
		echo "selftest: status 6002 wrote to stderr"
		fail=1
	}
	rpid6002="$(cat "$rt/sessions/6002/refresher.pid")"
	grep -qx "Refresher PID: $rpid6002" "$tmp/status-6002" || {
		echo "selftest: status 6002 shows no live Refresher PID: $(cat "$tmp/status-6002")"
		fail=1
	}
	last_error="$(grep 're-mint failed' "$log6002" | tail -n1)"
	grep -Fx "$last_error" "$tmp/status-6002" || {
		echo "selftest: status 6002 lacks the last re-mint error '$last_error': $(cat "$tmp/status-6002")"
		fail=1
	}

	# no pid: the newest session dir wins — 6003 is gone, and 6002's refresher is the only live one
	status=0
	bash "$self" status >"$tmp/status-newest" 2>"$tmp/err" </dev/null || status=$?
	[ "$status" -eq 0 ] || {
		echo "selftest: status with no pid exited $status"
		fail=1
	}
	[ ! -s "$tmp/err" ] || {
		echo "selftest: status with no pid wrote to stderr"
		fail=1
	}
	grep -qx "Refresher PID: $rpid6002" "$tmp/status-newest" || {
		echo "selftest: status with no pid missed the newest session: $(cat "$tmp/status-newest")"
		fail=1
	}
	reap

	# removing the session dir ends the loop within one wake
	status=0
	bash "$self" session-start 6003 "$tmp/ok" >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
	[ "$status" -eq 0 ] || {
		echo "selftest: exit-case session-start exited $status"
		fail=1
	}
	rpid6003="$(cat "$rt/sessions/6003/refresher.pid")"
	kill -0 "$rpid6003" 2>/dev/null || {
		echo "selftest: the 6003 refresher died before its dir was removed"
		fail=1
	}
	rm -rf "$rt/sessions/6003"
	poll 'the refresher exited with its session dir' gone "$rpid6003"

	reap # anything still looping dies here and at the EXIT trap

	# --- session-stop: a live teardown, a Recipe without revoke, idempotence on nothing ---

	# the Recipe mints a far expiry and revokes, so the Refresher parks alive under the fake
	# sleep: deleting the dir cannot end it, only the kill in session-stop can — a strong check
	cat >"$tmp/recipes/github.sh" <<EOF
scm_mint() {
	printf 'faketoken\t9999999999\n'
}
scm_revoke() { # log the revoke call, so the stop asserts host and the exact token content
	printf '%s\n' "\$1 \$2" >>"$tmp/revoke-args"
}
EOF
	rm -f "$tmp/revoke-args"

	open_ok 'stop-case live session' "$tmp/ok" 7001
	rpid7001="$(cat "$rt/sessions/7001/refresher.pid")"
	kill -0 "$rpid7001" 2>/dev/null || {
		echo "selftest: the 7001 refresher died before session-stop"
		fail=1
	}
	stopped 'session-stop with revoke' 7001 "$rpid7001"
	[ "$(cat "$tmp/revoke-args")" = "github.com faketoken" ] || {
		echo "selftest: the revoke recorded '$(cat "$tmp/revoke-args")', not 'github.com faketoken'"
		fail=1
	}

	# a Recipe without scm_revoke: the same teardown, silently, with no revoke record
	cat >"$tmp/recipes/github.sh" <<EOF
scm_mint() {
	printf 'faketoken\t9999999999\n'
}
EOF

	open_ok 'stop-case no-revoke session' "$tmp/ok" 7002
	rpid7002="$(cat "$rt/sessions/7002/refresher.pid")"
	kill -0 "$rpid7002" 2>/dev/null || {
		echo "selftest: the 7002 refresher died before session-stop"
		fail=1
	}
	stopped 'session-stop without revoke' 7002 "$rpid7002"
	[ "$(cat "$tmp/revoke-args")" = "github.com faketoken" ] || {
		echo "selftest: the no-revoke stop changed the revoke log: $(cat "$tmp/revoke-args")"
		fail=1
	}

	# nothing left: the second stop, and a stop with no runtime dir at all, are one line, exit 0
	status=0
	bash "$self" session-stop 7002 >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
	[ "$status" -eq 0 ] || {
		echo "selftest: the second session-stop exited $status"
		fail=1
	}
	[ ! -s "$tmp/out" ] || {
		echo "selftest: the second session-stop wrote to stdout"
		fail=1
	}
	[ "$(wc -l <"$tmp/err")" -eq 1 ] || {
		echo "selftest: the second session-stop printed $(wc -l <"$tmp/err") lines on stderr"
		fail=1
	}
	status=0
	env -u XDG_RUNTIME_DIR bash "$self" session-stop 7003 >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
	[ "$status" -eq 0 ] || {
		echo "selftest: session-stop with no runtime dir exited $status"
		fail=1
	}
	[ ! -s "$tmp/out" ] || {
		echo "selftest: session-stop with no runtime dir wrote to stdout"
		fail=1
	}
	[ "$(wc -l <"$tmp/err")" -eq 1 ] || {
		echo "selftest: session-stop with no runtime dir printed $(wc -l <"$tmp/err") lines on stderr"
		fail=1
	}

	# a pid that is not a pid: rejected before anything is looked at, the runtime dir survives
	status=0
	bash "$self" session-stop ../../.. >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
	[ "$status" -eq 0 ] || {
		echo "selftest: session-stop ../../.. exited $status"
		fail=1
	}
	[ ! -s "$tmp/out" ] || {
		echo "selftest: session-stop ../../.. wrote to stdout"
		fail=1
	}
	[ "$(wc -l <"$tmp/err")" -eq 1 ] || {
		echo "selftest: session-stop ../../.. printed $(wc -l <"$tmp/err") lines on stderr"
		fail=1
	}
	[ -d "$rt" ] || {
		echo "selftest: session-stop ../../.. removed the runtime dir"
		fail=1
	}

	# --- status with no session: one stderr line, exit 1, and a pid that is not a pid ---

	# no runtime dir at all
	status=0
	env -u XDG_RUNTIME_DIR bash "$self" status >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
	[ "$status" -eq 1 ] || {
		echo "selftest: status with no runtime dir exited $status"
		fail=1
	}
	[ ! -s "$tmp/out" ] || {
		echo "selftest: status with no runtime dir wrote to stdout"
		fail=1
	}
	[ "$(wc -l <"$tmp/err")" -eq 1 ] || {
		echo "selftest: status with no runtime dir printed $(wc -l <"$tmp/err") lines on stderr"
		fail=1
	}

	# a runtime dir with no session dirs
	mkdir "$tmp/empty-xdg"
	status=0
	XDG_RUNTIME_DIR="$tmp/empty-xdg" bash "$self" status >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
	[ "$status" -eq 1 ] || {
		echo "selftest: status with no sessions exited $status"
		fail=1
	}
	[ ! -s "$tmp/out" ] || {
		echo "selftest: status with no sessions wrote to stdout"
		fail=1
	}
	[ "$(wc -l <"$tmp/err")" -eq 1 ] || {
		echo "selftest: status with no sessions printed $(wc -l <"$tmp/err") lines on stderr"
		fail=1
	}

	# an explicit pid with no session, and a pid that is not a pid: one line, exit 1
	status=0
	bash "$self" status 999999 >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
	[ "$status" -eq 1 ] || {
		echo "selftest: status 999999 exited $status"
		fail=1
	}
	[ "$(wc -l <"$tmp/err")" -eq 1 ] || {
		echo "selftest: status 999999 printed $(wc -l <"$tmp/err") lines on stderr"
		fail=1
	}
	status=0
	bash "$self" status ../../.. >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
	[ "$status" -eq 1 ] || {
		echo "selftest: status ../../.. exited $status"
		fail=1
	}
	[ "$(wc -l <"$tmp/err")" -eq 1 ] || {
		echo "selftest: status ../../.. printed $(wc -l <"$tmp/err") lines on stderr"
		fail=1
	}
	[ -d "$rt" ] || {
		echo "selftest: status ../../.. removed the runtime dir"
		fail=1
	}

	# no status output may ever carry a token value: every captured output, both fake token forms
	cat "$tmp/status-6001" "$tmp/status-6002" "$tmp/status-newest" >"$tmp/status-all"
	if grep -Eq 'faketoken|tok[0-9]' "$tmp/status-all"; then
		echo "selftest: status printed the token value"
		fail=1
	fi

	[ "$fail" -eq 0 ] || {
		echo "token.sh: selftest failed"
		exit 1
	}
	echo "token.sh: selftest ok"
}

case "${1:-}" in
session-start)
	[ $# -eq 3 ] || usage
	session_start "$2" "$3"
	;;
_refresher) # internal: the detached re-mint loop spawned by session_start, not in the usage text
	[ $# -eq 4 ] || usage
	refresher "$2" "$3" "$4"
	;;
session-stop)
	[ $# -eq 2 ] || usage
	session_stop "$2"
	;;
status)
	[ $# -le 2 ] || usage
	session_status "${2:-}"
	;;
--selftest)
	[ $# -eq 1 ] || usage
	selftest
	;;
*) usage ;;
esac
