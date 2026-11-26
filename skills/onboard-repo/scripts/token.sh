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

session_start() { # pid, repo-dir — the gate runs first, then the Host, then the layout
	local pid="$1" repo="$2" info value url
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
	host_from_url "$url" >/dev/null || gate_closed "no Host in origin url $url"
	[ -n "${XDG_RUNTIME_DIR:-}" ] || gate_closed "XDG_RUNTIME_DIR is unset"
	local runtime="$XDG_RUNTIME_DIR/scm-token"
	# Nothing mints yet: later slices add the secret cache, the Recipe dispatch
	# and the Refresher beneath sessions/<pid>/.
	if ! mkdir -p "$runtime/secrets" "$runtime/sessions/$pid" 2>/dev/null ||
		! chmod 0700 "$runtime"; then
		gate_closed "cannot create $runtime"
	fi
}

selftest() { # offline: fixture repos, a fake bw, a private runtime dir
	local fail=0 self="${BASH_SOURCE[0]}" desc repo pid status rt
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

	open_ok() { # description, repo, pid — layout at 0700 with secrets/ and sessions/<pid>/, nothing printed
		desc="$1" repo="$2" pid="$3"
		status=0
		bash "$self" session-start "$pid" "$repo" >"$tmp/out" 2>"$tmp/err" </dev/null || status=$?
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
		rt="$XDG_RUNTIME_DIR/scm-token"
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

	open_ok 'scp remote' "$tmp/ok" 4242
	open_ok 'https remote' "$tmp/okhttps" 43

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
