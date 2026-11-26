#!/usr/bin/env bash
set -euo pipefail

# Scoped, short-lived SCM session tokens: gate, Host, secret cache, Refresher,
# Recipe dispatch, exit cleanup, status (spec: .scratch/scm-token-DONE/spec.md). Fail closed
# everywhere: a closed gate is one line on stderr, nothing on stdout, exit 0 — the
# launch continues without a session token. The offline selftest lives in
# test/token-selftest.sh.

self="${BASH_SOURCE[0]}" # the Refresher re-execs this file detached, so it spawns from this path
self_dir="${self%/*}"
[ "$self_dir" != "$self" ] || self_dir=.

usage() {
	echo "usage: token.sh session-start <pid> <repo-dir> | token.sh session-stop <pid> | token.sh status [<pid>]" >&2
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
*) usage ;;
esac
