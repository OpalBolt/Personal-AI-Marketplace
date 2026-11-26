#!/usr/bin/env bash
set -euo pipefail

# The github Recipe: mint a scoped installation session token with the
# gh-token extension (Link-/gh-token) and revoke it over the API
# (spec: .scratch/scm-token/spec.md). Runtime deps: gh, jq, curl. Sourced by
# token.sh — every function stays side-effect free until called.

usage() {
	echo "usage: github.sh --selftest" >&2
	exit 2
}

die() { # one stderr line, exit 1 — token.sh turns it into its mint_failed contract
	echo "github: $*" >&2
	exit 1
}

scm_mint() { # host, secret file, params file → one stdout line: <token>TAB<expiry epoch>
	local host="$1" secret="$2" params="$3" line app_id='' installation_id=''
	local key value
	while IFS= read -r line || [ -n "$line" ]; do # KEY=VALUE lines; read, never source
		key="${line%%=*}"
		value="${line#*=}"
		case "$key" in
		APP_ID) app_id="$value" ;;
		INSTALLATION_ID) installation_id="$value" ;;
		esac
	done <"$params"
	[ -n "$app_id" ] || die "params $params has no APP_ID"
	[ -n "$installation_id" ] || die "params $params has no INSTALLATION_ID"
	gh token generate --help >/dev/null 2>&1 || { # the gh-token extension is a runtime dep
		echo "github: gh has no 'token generate' — install the gh-token extension (github.com/Link-/gh-token)" >&2
		return 1
	}
	if ! line="$(gh token generate --hostname "$host" --app-id "$app_id" \
		--installation-id "$installation_id" --key "$(cat "$secret")" |
		jq -r '[.token, (.expires_at | fromdateiso8601)] | @tsv')"; then
		die "gh token generate failed for $host"
	fi
	[ -n "$line" ] || die "gh token generate returned no token for $host"
	printf '%s\n' "$line"
}

scm_revoke() { # host, session token — DELETE /installation/token, authenticated with the token itself
	local host="$1" token="$2"
	curl -sf -X DELETE -H "Authorization: Bearer $token" \
		"https://api.github.com/installation/token" ||
		die "revoking the $host session token failed"
}

selftest() { # offline: fake gh and curl on PATH, fixtures in a temp dir
	local fail=0 self="${BASH_SOURCE[0]}" status err line epoch
	tmp="$(mktemp -d)" # global: the EXIT trap cleans it after this returns
	trap 'rm -rf "$tmp"' EXIT

	mkdir "$tmp/bin"
	cat >"$tmp/bin/gh" <<EOF
#!/usr/bin/env bash
for a; do printf '%s\n' "\$a" >>"$tmp/gh-argv"; done
printf '%s\n' '{"token":"gho_session","expires_at":"2026-07-18T12:00:00Z"}'
EOF
	cat >"$tmp/bin/curl" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$tmp/curl-argv"
EOF
	chmod +x "$tmp/bin/gh" "$tmp/bin/curl"
	PATH="$tmp/bin:$PATH" # no real gh or curl: no network, no auth

	mkdir "$tmp/fixtures"
	printf -- '-----BEGIN PRIVATE KEY-----\nabc\n-----END PRIVATE KEY-----\n' \
		>"$tmp/fixtures/github.com.secret"
	printf 'APP_ID=1234\nINSTALLATION_ID=5678\n' >"$tmp/fixtures/github.com.params"

	# sourcing defines the contract functions and prints nothing at source time
	status=0
	bash -c '. "$1"; type scm_mint >/dev/null && type scm_revoke >/dev/null' _ "$self" \
		>"$tmp/out" 2>"$tmp/err" || status=$?
	[ "$status" -eq 0 ] || {
		echo "selftest: sourcing exited $status"
		fail=1
	}
	[ ! -s "$tmp/out" ] || {
		echo "selftest: sourcing wrote to stdout"
		fail=1
	}
	[ ! -s "$tmp/err" ] || {
		echo "selftest: sourcing wrote to stderr"
		fail=1
	}

	# mint: the flags arrive with the exact fixture values, output is token TAB epoch
	status=0
	line="$(scm_mint github.com "$tmp/fixtures/github.com.secret" \
		"$tmp/fixtures/github.com.params")" || status=$?
	[ "$status" -eq 0 ] || {
		echo "selftest: scm_mint exited $status"
		fail=1
	}
	epoch="$(date -u -d '2026-07-18T12:00:00Z' +%s)"
	[ "$line" = "$(printf 'gho_session\t%s' "$epoch")" ] || {
		echo "selftest: scm_mint printed '$line', not gho_session TAB $epoch"
		fail=1
	}
	# the guard probe logs 'token generate --help' first, then the real mint call
	printf '%s\n' token generate --help token generate --hostname github.com \
		--app-id 1234 --installation-id 5678 \
		--key "$(cat "$tmp/fixtures/github.com.secret")" >"$tmp/expected"
	cmp -s "$tmp/gh-argv" "$tmp/expected" || {
		echo "selftest: gh argv was '$(tr '\n' ' ' <"$tmp/gh-argv")'"
		fail=1
	}

	# revoke: DELETE, the installation-token endpoint, the session token as Bearer
	status=0
	scm_revoke github.com gho_session || status=$?
	[ "$status" -eq 0 ] || {
		echo "selftest: scm_revoke exited $status"
		fail=1
	}
	[ "$(cat "$tmp/curl-argv")" = "-sf -X DELETE -H Authorization: Bearer gho_session https://api.github.com/installation/token" ] || {
		echo "selftest: curl argv was '$(cat "$tmp/curl-argv")'"
		fail=1
	}

	# revoke failure: one stderr line, exit 1
	printf '%s\n' '#!/usr/bin/env bash' 'exit 1' >"$tmp/bin/curl"
	chmod +x "$tmp/bin/curl"
	status=0
	err="$(scm_revoke github.com gho_session 2>&1)" || status=$?
	[ "$status" -eq 1 ] || {
		echo "selftest: failing scm_revoke exited $status"
		fail=1
	}
	[ "$(wc -l <<<"$err")" -eq 1 ] || {
		echo "selftest: failing scm_revoke printed '$err'"
		fail=1
	}

	# a gh without the token subcommand (extension missing): one clear stderr line, exit 1
	printf '%s\n' '#!/usr/bin/env bash' 'exit 1' >"$tmp/bin/gh"
	chmod +x "$tmp/bin/gh"
	status=0
	err="$(scm_mint github.com "$tmp/fixtures/github.com.secret" \
		"$tmp/fixtures/github.com.params" 2>&1)" || status=$?
	[ "$status" -eq 1 ] || {
		echo "selftest: extension-missing mint exited $status"
		fail=1
	}
	[ "$(wc -l <<<"$err")" -eq 1 ] || {
		echo "selftest: extension-missing mint printed '$err'"
		fail=1
	}
	grep -q 'gh-token' <<<"$err" || {
		echo "selftest: extension-missing line was '$err'"
		fail=1
	}

	[ "$fail" -eq 0 ] || {
		echo "github.sh: selftest failed"
		exit 1
	}
	echo "github.sh: selftest ok"
}

# sourced Recipes skip the dispatch: token.sh only wants the two functions
[ "${BASH_SOURCE[0]}" = "$0" ] || return 0

case "${1:-}" in
--selftest)
	[ $# -eq 1 ] || usage
	selftest
	;;
*) usage ;;
esac
