#!/usr/bin/env bash
set -euo pipefail

# The token script's offline selftest, extracted from scripts/token.sh so the
# production file stays readable. Runs fake bw, Recipes, and sleep against
# fixture repos and a private runtime dir; registered in test/check.sh.

self="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/token.sh"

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

selftest # run the whole offline suite
