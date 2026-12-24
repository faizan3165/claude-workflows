#!/usr/bin/env bash
# Runs the real server detection from the dev-servers mod in this system's sh, against a real server.
set -u
cd "$(dirname "$0")/.."
T=$(mktemp -d); server=
trap '[ -z "$server" ] || kill "$server" 2>/dev/null; rm -rf "$T"' EXIT
fail=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
has_line() { printf '%s\n' "$2" | grep -q "$3" && ok "$1" || bad "$1 (got: $2)"; }
for tool in lsof pgrep perl; do command -v "$tool" >/dev/null || { bad "$tool is missing"; exit 1; }; done

script() { perl -0777 -ne 'BEGIN { $name = shift } /export const \Q$name\E = `\n(.*?)`/s or exit 1; $_ = $1; s/\\\\/\\/g; print' "$1" plugins/dev-servers/hooks/servers.ts; }
PROBE=$(script PROBE) && SERVICE_PROBE=$(script SERVICE_PROBE) || { bad "the scripts are not in servers.ts"; exit 1; }
probe() { sh -c "$PROBE" probe "$@" 2>/dev/null; }

log=$T/task.output
perl -MIO::Socket::INET -e 'setpgrp; $s = IO::Socket::INET->new(Listen => 1, LocalAddr => "127.0.0.1") or die; $| = 1; print $s->sockport, "\n"; sleep 60' >"$log" 2>&1 &
server=$!
for _ in $(seq 50); do [ -s "$log" ] && break; sleep 0.1; done
port=$(cat "$log")

first=$(probe "$log" -)
has_line "a running server is found by its log" "$first" "^alive	.*	$server\$"
has_line "its port is found" "$first" "^listen	.*	$port	"
has_line "its command is found" "$first" "^cmd	.*perl"
has_line "it is found again by its group" "$(probe "$log" "$server")" "^listen	.*	$port	"
has_line "a service is found by its port" "$(sh -c "$SERVICE_PROBE" probe "$port")" "^up	$port\$"
kill "$server"; wait "$server" 2>/dev/null
[ -z "$(probe "$log" "$server")" ] && ok "a stopped server is gone" || bad "a stopped server is still there"
server=

exit $fail
