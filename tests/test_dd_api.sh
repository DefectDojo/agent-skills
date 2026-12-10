#!/usr/bin/env bash
# Behavioral tests for dd-api against a stub DefectDojo.
#
# Deliberately dependency free (bash, curl, python3) so it runs identically on
# a laptop and in CI with nothing to install.
#
# Run: tests/test_dd_api.sh

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DD_API="$REPO_ROOT/plugins/connect/bin/dd-api"
STUB="$REPO_ROOT/tests/stub_dojo.py"

VALID_TOKEN="0123456789abcdef0123456789abcdef01234567"
SERVICE_TOKEN="ddsu_test_0123456789abcdef_0123456789abcdef"
WRONG_TOKEN="ffffffffffffffffffffffffffffffffffffffff"

PASS=0
FAIL=0
STUB_PID=""
WORK_DIR="$(mktemp -d)"

stop_stub() {
  if [ -n "$STUB_PID" ]; then
    kill "$STUB_PID" 2>/dev/null
    wait "$STUB_PID" 2>/dev/null
    STUB_PID=""
  fi
}

cleanup() {
  stop_stub
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

ok()   { PASS=$((PASS + 1)); printf '  ok   %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf '  FAIL %s\n     %s\n' "$1" "$2"; }

free_port() { python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()'; }

start_stub() {
  local mode="$1"
  stop_stub
  PORT="$(free_port)"
  python3 "$STUB" "$PORT" "$mode" &
  STUB_PID=$!
  export DD_BASE_URL="http://127.0.0.1:$PORT"
  for _ in $(seq 1 50); do
    curl -sf -o /dev/null "$DD_BASE_URL/api/v2/user_profile/" -H "Authorization: Token $VALID_TOKEN" && break
    curl -s -o /dev/null "$DD_BASE_URL/" && break
    sleep 0.1
  done
}

# Isolate all state: never touch the developer's real ~/.defectdojo
export DD_CONFIG_FILE="$WORK_DIR/config.json"
export DD_CACHE_DIR="$WORK_DIR/cache"

write_config() {
  printf '{\n  "url": "%s",\n  "token": "%s"\n}\n' "$1" "$2" > "$DD_CONFIG_FILE"
  chmod 600 "$DD_CONFIG_FILE"
}

clear_cache() { rm -rf "$DD_CACHE_DIR"; }

expect_exit() {
  local desc="$1" want="$2"; shift 2
  local out got
  out="$("$@" 2>&1)"; got=$?
  if [ "$got" -eq "$want" ]; then ok "$desc"
  else bad "$desc" "expected exit $want, got $got. Output: $(printf '%s' "$out" | head -3 | tr '\n' ' ')"; fi
}

expect_contains() {
  local desc="$1" needle="$2"; shift 2
  local out
  out="$("$@" 2>&1)"
  if printf '%s' "$out" | grep -qF "$needle"; then ok "$desc"
  else bad "$desc" "expected output to contain '$needle'. Got: $(printf '%s' "$out" | head -5 | tr '\n' ' ')"; fi
}

expect_not_contains() {
  local desc="$1" needle="$2"; shift 2
  local out
  out="$("$@" 2>&1)"
  if printf '%s' "$out" | grep -qF "$needle"; then
    bad "$desc" "output unexpectedly contained '$needle'"
  else ok "$desc"; fi
}

printf '\n== Pro instance ==\n'
start_stub pro
write_config "$DD_BASE_URL" "$VALID_TOKEN"
clear_cache
unset DD_API_TOKEN

expect_exit      "whoami succeeds against Pro"                0 "$DD_API" whoami
expect_contains  "whoami returns the user profile"            "tester" "$DD_API" whoami
expect_exit      "version succeeds"                           0 "$DD_API" version
expect_contains  "get passes through query strings"           "SQL Injection" "$DD_API" get "/api/v2/findings/?limit=5"
expect_exit      "close-finding succeeds"                     0 "$DD_API" close-finding 4711
expect_exit      "verify-finding succeeds"                    0 "$DD_API" verify-finding 4711
expect_exit      "note succeeds"                              0 "$DD_API" note 4711 "checked by tests"
expect_contains  "close-finding --note posts the note"        "recorded" "$DD_API" close-finding 4711 --note "fixed in 1.2.3"
expect_not_contains "a refused close writes no note"          "recorded" "$DD_API" close-finding 9999 --note "fixed in 1.2.3"
expect_exit      "a close whose note fails exits 8"          8 "$DD_API" close-finding 8888 --note "fixed in 1.2.3"
expect_contains  "a close whose note fails says it is closed" "IS CLOSED" "$DD_API" close-finding 8888 --note "fixed in 1.2.3"

printf '\n== Credential handling ==\n'
expect_contains  "config reports the token source"            "config.json" "$DD_API" config
expect_not_contains "config never prints the token"           "$VALID_TOKEN" "$DD_API" config
expect_not_contains "verbose output never prints the token"   "$VALID_TOKEN" "$DD_API" --verbose whoami

# Environment variable must win over the config file. Point the file at a
# deliberately wrong token: success proves the environment took priority.
write_config "$DD_BASE_URL" "$WRONG_TOKEN"
clear_cache
expect_exit      "DD_API_TOKEN overrides the config file"     0 env DD_API_TOKEN="$VALID_TOKEN" "$DD_API" whoami
expect_contains  "config names the environment as the source" "environment variable" env DD_API_TOKEN="$VALID_TOKEN" "$DD_API" config

# ...and with no override, the wrong token in the file must fail with exit 4.
# DefectDojo Pro answers 403 with code authentication_failed for a bad token.
expect_exit      "bad token exits 4"                          4 "$DD_API" whoami
expect_contains  "a 403 authentication_failed reads as a token problem" "rejected the API token" "$DD_API" whoami
expect_not_contains "a bad token is not blamed on the role"   "role does not permit" "$DD_API" whoami

rm -f "$DD_CONFIG_FILE"
clear_cache
expect_exit      "missing configuration exits 3"              3 env -u DD_BASE_URL -u DD_API_TOKEN "$DD_API" whoami

printf '\n== Edition gate ==\n'
start_stub oss
write_config "$DD_BASE_URL" "$VALID_TOKEN"
clear_cache
expect_exit      "open source instance exits 5"               5 "$DD_API" whoami
expect_contains  "open source refusal names Pro"              "requires DefectDojo Pro" "$DD_API" whoami
expect_contains  "open source refusal is explicit"            "not a DefectDojo Pro instance" "$DD_API" get "/api/v2/findings/"
expect_exit      "import is blocked on open source"           5 "$DD_API" import --file "$STUB" --scan-type "Generic Findings Import"

start_stub expired
write_config "$DD_BASE_URL" "$VALID_TOKEN"
clear_cache
expect_exit      "a rejected token during the edition probe reports auth, not edition" 4 "$DD_API" whoami
expect_contains  "the edition probe names the token"           "rejected the API token" "$DD_API" whoami

printf '\n== Error translation ==\n'
start_stub pro
write_config "$DD_BASE_URL" "$VALID_TOKEN"
clear_cache
expect_exit      "403 permission_denied exits 4"              4 "$DD_API" get /api/v2/forbidden/
expect_contains  "403 permission_denied reads as a role problem" "role does not permit" "$DD_API" get /api/v2/forbidden/
expect_not_contains "403 permission_denied is not blamed on the token" "rejected the API token" "$DD_API" get /api/v2/forbidden/
expect_exit      "403 feature_disabled exits 4"               4 "$DD_API" get /api/v2/feature-off/
expect_contains  "403 feature_disabled prints the detail"     "turned off on this instance" "$DD_API" get /api/v2/feature-off/
expect_not_contains "403 feature_disabled is not blamed on the role" "role does not permit" "$DD_API" get /api/v2/feature-off/
expect_exit      "an acceptance within one engagement succeeds" 0 "$DD_API" post /api/v2/risk_acceptance/ --data '{"name": "t", "owner": 1, "accepted_findings": [4712, 4714]}'
expect_contains  "a permission_denied 403 prints DefectDojo's reason" "multiple engagements" "$DD_API" post /api/v2/risk_acceptance/ --data '{"name": "t", "owner": 1, "accepted_findings": [4712, 4713]}'
expect_exit      "402 exits 6"                                6 "$DD_API" get /api/v2/licence-limit/
expect_contains  "402 is explained as a licence limit"        "licence" "$DD_API" get /api/v2/licence-limit/
expect_exit      "429 exits 6"                                6 "$DD_API" get /api/v2/throttled/
expect_contains  "429 is explained as rate limiting"          "rate limiting" "$DD_API" get /api/v2/throttled/

# A service-user token has underscores; the whole of it must be masked.
expect_exit      "a ddsu_ token is accepted"                  0 env DD_API_TOKEN="$SERVICE_TOKEN" "$DD_API" whoami
expect_not_contains "an echoed ddsu_ token is fully redacted" "0123456789abcdef" env DD_API_TOKEN="$SERVICE_TOKEN" "$DD_API" get /api/v2/echo-auth/
expect_contains  "the redaction marker replaces it"           "Token [redacted]" env DD_API_TOKEN="$SERVICE_TOKEN" "$DD_API" get /api/v2/echo-auth/

printf '\n== Binary download ==\n'
"$DD_API" download /api/v2/generated_reports/6/download/ --output "$WORK_DIR/report.pdf" 2>/dev/null
python3 "$STUB" --pdf-bytes > "$WORK_DIR/expected.pdf"
if cmp -s "$WORK_DIR/report.pdf" "$WORK_DIR/expected.pdf"; then ok "download is byte-exact, NULs included"
else bad "download is byte-exact, NULs included" "$(wc -c < "$WORK_DIR/report.pdf" 2>/dev/null) bytes vs $(wc -c < "$WORK_DIR/expected.pdf") expected"; fi
expect_exit      "a failed download exits 6"                  6 "$DD_API" download /api/v2/generated_reports/7/download/ --output "$WORK_DIR/notready.pdf"
if [ -e "$WORK_DIR/notready.pdf" ]; then bad "a failed download leaves no file behind" "found $WORK_DIR/notready.pdf"
else ok "a failed download leaves no file behind"; fi
expect_exit      "download without --output is a usage error" 2 "$DD_API" download /api/v2/generated_reports/6/download/
# perl's alarm stands in for timeout(1), which macOS lacks: a hang exits 142.
expect_exit      "--output with no value is a usage error, not a hang" 2 perl -e 'alarm 10; exec @ARGV' "$DD_API" download /api/v2/generated_reports/6/download/ --output
expect_exit      "--note with no value is a usage error, not a hang"   2 perl -e 'alarm 10; exec @ARGV' "$DD_API" close-finding 4711 --note
printf 'keep me' > "$WORK_DIR/existing.pdf"
"$DD_API" download /api/v2/generated_reports/7/download/ --output "$WORK_DIR/existing.pdf" 2>/dev/null
if [ "$(cat "$WORK_DIR/existing.pdf" 2>/dev/null)" = "keep me" ]; then ok "a failed download leaves an existing file untouched"
else bad "a failed download leaves an existing file untouched" "the file at --output was changed or removed"; fi
expect_exit      "a missing output directory is a usage error" 2 "$DD_API" download /api/v2/generated_reports/6/download/ --output "$WORK_DIR/no/such/dir/r.pdf"

printf '\n== Multipart bodies ==\n'
printf '{"bomFormat": "CycloneDX"}' > "$WORK_DIR/sbom.json"
expect_exit      "post --form is sent as multipart"           0 "$DD_API" post /api/v2/sbom-import/ --form "file=@$WORK_DIR/sbom.json" --form "scan_type=CycloneDX"
expect_exit      "a JSON body still gets the JSON content type" 6 "$DD_API" post /api/v2/sbom-import/ --data '{"scan_type": "CycloneDX"}'

# The semantic layer of the gate: a priority-ranked findings query must refuse
# an answer that carries no priority field, because that is what open source
# returns when the probe has been defeated (it ignores the ranking parameters
# instead of rejecting them).
printf '\n== Priority semantics ==\n'
start_stub pro
write_config "$DD_BASE_URL" "$VALID_TOKEN"
clear_cache
expect_exit      "bounded query passes when priority is present" 0 "$DD_API" get "/api/v2/findings/?active=true&priority_min=80&limit=5"
expect_contains  "bounded response carries the priority field"   '"priority"' "$DD_API" get "/api/v2/findings/?active=true&priority_min=80&limit=5"
# DefectDojo Pro accepts o=-priority from 3.4.0 (checked live on 3.6.0).
expect_exit      "o=-priority is accepted"                       0 "$DD_API" get "/api/v2/findings/?active=true&o=-priority&limit=5"
first_id="$("$DD_API" get "/api/v2/findings/?active=true&o=-priority&limit=5" | python3 -c 'import json,sys; print(json.load(sys.stdin)["results"][0]["id"])')"
if [ "$first_id" = "4712" ]; then ok "o=-priority puts the highest priority first"
else bad "o=-priority puts the highest priority first" "first id was $first_id, expected 4712"; fi
expect_exit      "an unknown parameter such as sort is refused"  6 "$DD_API" get "/api/v2/findings/?sort=priority"

start_stub no-priority
write_config "$DD_BASE_URL" "$VALID_TOKEN"
clear_cache
expect_exit      "unbounded answer to a bounded query exits 5"   5 "$DD_API" get "/api/v2/findings/?active=true&priority_min=80&limit=5"
expect_contains  "the refusal explains the missing ranking"      "without the priority field" "$DD_API" get "/api/v2/findings/?priority_min=80&active=true"
expect_exit      "plain findings query still passes"             0 "$DD_API" get "/api/v2/findings/?limit=5"

printf '\n== Import handling ==\n'
start_stub pro
write_config "$DD_BASE_URL" "$VALID_TOKEN"
clear_cache
printf '{"findings": []}' > "$WORK_DIR/scan.json"
# Verified against a live Pro instance: the importer wants snake_case field names
# and the stub now refuses anything else, so this proves the documented
# hyphenated flags are translated rather than passed through verbatim.
expect_exit      "hyphenated context flags reach the API as snake_case" 0 "$DD_API" import --file "$WORK_DIR/scan.json" --scan-type "Generic Findings Import" --product-name "Smoke Product" --engagement-name "Smoke Engagement" --auto_create_context true
expect_exit      "synchronous import succeeds"                0 "$DD_API" import --file "$WORK_DIR/scan.json" --scan-type "Generic Findings Import"
expect_not_contains "synchronous import does not wait"        "waiting for import" "$DD_API" import --file "$WORK_DIR/scan.json" --scan-type "Generic Findings Import"
expect_exit      "import without a file is a usage error"     2 "$DD_API" import --scan-type "Generic Findings Import"

start_stub pro-async
write_config "$DD_BASE_URL" "$VALID_TOKEN"
clear_cache
expect_contains  "background import is detected from the response" "background processing" \
                 "$DD_API" import --file "$WORK_DIR/scan.json" --scan-type "Generic Findings Import"
expect_contains  "background import polls to completion"      "import finished" \
                 "$DD_API" import --file "$WORK_DIR/scan.json" --scan-type "Generic Findings Import"
expect_exit      "background import returns 0 once processed" 0 \
                 "$DD_API" import --file "$WORK_DIR/scan.json" --scan-type "Generic Findings Import"
expect_not_contains "--no-poll returns without waiting"       "waiting for import" \
                 "$DD_API" import --file "$WORK_DIR/scan.json" --scan-type "Generic Findings Import" --no-poll

start_stub pro-failing
write_config "$DD_BASE_URL" "$VALID_TOKEN"
clear_cache
expect_exit      "failed background import exits non-zero"    6 \
                 "$DD_API" import --file "$WORK_DIR/scan.json" --scan-type "Generic Findings Import"

printf '\n== Usage ==\n'
start_stub pro
write_config "$DD_BASE_URL" "$VALID_TOKEN"
clear_cache
expect_exit      "help exits 0"                               0 "$DD_API" --help
expect_exit      "unknown command is a usage error"           2 "$DD_API" frobnicate
expect_exit      "get without a path is a usage error"        2 "$DD_API" get

printf '\n%s passed, %s failed\n\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
