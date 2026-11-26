#!/usr/bin/env bash
set -euo pipefail

# Scoped, short-lived SCM session tokens: gate, Host, secret cache, Refresher,
# Recipe dispatch (spec: .scratch/scm-token/spec.md). Fail closed everywhere:
# a closed gate is one line on stderr, nothing on stdout, exit 0 — the launch
# continues without a session token.

usage() {
	echo "usage: token.sh session-start <pid> <repo-dir> | token.sh --selftest" >&2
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

session_start() { # pid, repo-dir — the gate, the Host, the layout, then the Recipe mint
	local pid="$1" repo="$2" info value url host scm self_dir recipes
	local secret params minted token expiry token_file
	local key item notes fields
	info="$repo/.scratch/projectinfo.md"
	if [ ! -f "$info" ]; then
		gate_closed "no token source line — no $info"
	fi
	value="$(sed -n 's/^token source:[[:space:]]*//p' "$info" | head -n1)"
	value="${value%%[[:space:]]*}" # the first word; a trailing — comment is allowed
	[ "$value" = scm-token ] || gate_closed "token source '${value:-missing}' mints nothing"
	if ! url="$(git -C "$repo" remote get-url origin 2>/dev/null)"; then
		gate_closed "no origin remote in $repo"
	fi
	if ! host="$(host_from_url "$url")"; then
		gate_closed "no Host in origin url $url"
	fi
	[ -n "${XDG_RUNTIME_DIR:-}" ] || gate_closed "XDG_RUNTIME_DIR is unset"
	local runtime="$XDG_RUNTIME_DIR/scm-token"
	if ! mkdir -p "$runtime/secrets" "$runtime/sessions/$pid" 2>/dev/null ||
		! chmod 0700 "$runtime"; then
		gate_closed "cannot create $runtime"
	fi
	case "$host" in # one Recipe per SCM: adding one is a map line plus a recipes/<scm>.sh file
	github.com) scm=github ;;
	*) gate_closed "no Recipe for Host $host" ;;
	esac
	self_dir="${BASH_SOURCE[0]%/*}"
	[ "$self_dir" != "${BASH_SOURCE[0]}" ] || self_dir=.
	recipes="${SCM_TOKEN_RECIPES:-$self_dir/recipes}" # the one test seam: the selftest points this at fake Recipes
	secret="$runtime/secrets/$host.secret"
	params="$runtime/secrets/$host.params"
	[ -f "$recipes/$scm.sh" ] || mint_failed "no Recipe file $recipes/$scm.sh"
	# why — sourced, not executed: scm_mint runs in this shell and returns the minted line
	# shellcheck disable=SC1090 # the Recipe file is picked at runtime by Host
	. "$recipes/$scm.sh"
	if [ ! -f "$secret" ]; then # first mint of the day: fill the cache from Bitwarden so one unlock serves the day
		if [ -n "${BW_SESSION:-}" ]; then
			key="$BW_SESSION"
		elif ! key="$(bw unlock --raw 2>/dev/null)" || [ -z "$key" ]; then
			mint_failed "no BW_SESSION and bw unlock failed"
		fi
		if ! item="$(BW_SESSION="$key" bw get item "scm-token/$host" 2>/dev/null)"; then
			mint_failed "bw lookup scm-token/$host failed"
		fi
		notes="$(jq -er '.notes | select(length > 0)' <<<"$item" 2>/dev/null)" || mint_failed "bw item scm-token/$host has no notes"
		fields="$(jq -r '.fields[]? | "\(.name)=\(.value)"' <<<"$item" 2>/dev/null)" ||
			mint_failed "bw item scm-token/$host has unreadable fields"
		# params first, secret last: the secret is the refill trigger, so a partial write heals on the next mint
		(umask 077 && printf '%s\n' "$fields" >"$params" && printf '%s\n' "$notes" >"$secret") ||
			mint_failed "cannot write the secret cache for $host"
	fi
	minted="$(scm_mint "$host" "$secret" "$params")" || mint_failed "scm_mint for $scm exited nonzero"
	case "$minted" in # the Recipe contract: one line, <token>TAB<expiry epoch>
	'' | *$'\n'*) mint_failed "scm_mint for $scm printed no single line" ;;
	esac
	IFS=$'\t' read -r token expiry <<<"$minted"
	[ -n "$token" ] && [ -n "$expiry" ] || mint_failed "scm_mint for $scm printed no token TAB expiry"
	token_file="$runtime/sessions/$pid/$host.token"
	(umask 077 && printf '%s\n' "$token" >"$token_file") || mint_failed "cannot write $token_file"
	printf '%s\n' "$token_file" # absolute path — the Launcher grants exactly this one file; the expiry stays for the Refresher
}

selftest() { # offline: fixture repos, a fake bw, a fake Recipe, a private runtime dir
	local fail=0 self="${BASH_SOURCE[0]}" desc repo pid status rt token_file
	tmp="$(mktemp -d)" # global: the EXIT trap cleans it after this returns
	trap 'rm -rf "$tmp"' EXIT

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
	open_ok 'second mint reads the cache' "$tmp/ok" 4243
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
--selftest)
	[ $# -eq 1 ] || usage
	selftest
	;;
# session-stop and status arrive in later slices; add them as new cases here
*) usage ;;
esac
