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
	[ -f "$secret" ] || mint_failed "no secret file $secret" # slice 03 replaces this branch with the Bitwarden cache fill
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

	unset DISPLAY WAYLAND_DISPLAY # the launch env: headless, stdin not a terminal
	export XDG_RUNTIME_DIR="$tmp/xdg"
	mkdir -p "$XDG_RUNTIME_DIR"

	# any bw call in this slice is a gate bug: the fake leaves a marker, mints nothing
	mkdir "$tmp/bin"
	cat >"$tmp/bin/bw" <<EOF
#!/usr/bin/env bash
touch "$tmp/bw-called"
EOF
	chmod +x "$tmp/bin/bw"
	PATH="$tmp/bin:$PATH"

	# the Recipe seam: SCM_TOKEN_RECIPES points the dispatch at fake Recipes
	mkdir "$tmp/recipes"
	cat >"$tmp/recipes/github.sh" <<EOF
scm_mint() { # fake Recipe: log the three arguments, mint a fixed token
	printf '%s\n' "\$1 \$2 \$3" >>"$tmp/mint-args"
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
	[ ! -e "$tmp/bw-called" ] || {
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

	# the mint reads the secret from disk; slice 03 replaces this with the cache fill
	mkdir -p "$XDG_RUNTIME_DIR/scm-token/secrets"
	printf 'fakesecret\n' >"$XDG_RUNTIME_DIR/scm-token/secrets/github.com.secret"

	open_ok 'scp remote' "$tmp/ok" 4242
	open_ok 'https remote' "$tmp/okhttps" 43
	[ "$(wc -l <"$tmp/mint-args")" -eq 2 ] || {
		echo "selftest: the fake Recipe was called $(wc -l <"$tmp/mint-args") times, not twice"
		fail=1
	}
	[ "$(head -n1 "$tmp/mint-args")" = "github.com $rt/secrets/github.com.secret $rt/secrets/github.com.params" ] || {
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
