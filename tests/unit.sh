#!/usr/bin/env bash
# shellcheck disable=SC2015 # ok and fail always succeed, so A && ok || fail is safe here
# Fast tests: run the plugin against a fake dagger (tests/stub/dagger).
# No engine, no Woodpecker. Usage: tests/unit.sh
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
plugin="$root/neev-dagger"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export PATH="$root/tests/stub:$PATH" STUB_LOG="$work/stub.log"

failed=0 passed=0
fail() { echo "  FAIL: $*"; failed=$((failed + 1)); }
ok() { passed=$((passed + 1)); }
# run: clears every PLUGIN_ and STUB_ setting, then runs the plugin with the given env.
run() {
  rm -f "$STUB_LOG" "$STUB_LOG.pid"
  env -u PLUGIN_FUNCTION -u PLUGIN_ARGS -u PLUGIN_SECRETS -u PLUGIN_ENGINE \
    -u PLUGIN_EXPORT -u PLUGIN_EXIT_CODE_FILE -u PLUGIN_MODULE -u PLUGIN_MODULE_ARGS -u PLUGIN_ENGINE_CONNECT_TIMEOUT \
    -u STUB_EXIT -u STUB_SLEEP -u STUB_EXIT_CODE "$@" "$plugin" >"$work/out" 2>&1
}
expect_status() { [[ "$status" == "$1" ]] && ok || fail "$2: status $status, want $1"; }
expect_log() { grep -qxF -- "$1" "$STUB_LOG" && ok || fail "$2: '$1' not in dagger's call"; }
expect_out() { grep -qF -- "$1" "$work/out" && ok || fail "$2: '$1' not in output"; }
expect_no() { ! grep -qF -- "$1" "$2" && ok || fail "$3: '$1' found in $(basename "$2")"; }
args_line() { sed '/^--$/q' "$STUB_LOG" | sed '$d' | tr '\n' ' ' | sed 's/ $//'; }

echo "function and args"
run PLUGIN_FUNCTION=hello PLUGIN_ARGS='{"name":"x","n":2}'; status=$?
expect_status 0 "hello"
[[ "$(args_line)" == "--progress plain -vv call hello --name x --n 2" ]] && ok || fail "hello: called with '$(args_line)'"
expect_out "stub dagger output" "hello"

echo "module, module_args and a function chain"
run PLUGIN_MODULE=tests/module PLUGIN_MODULE_ARGS='{"greeting":"hi"}' PLUGIN_FUNCTION='report export' \
  PLUGIN_ARGS='{"code":1}'; status=$?
[[ "$(args_line)" == "--progress plain -vv -m tests/module call --greeting hi report --code 1 export" ]] && ok \
  || fail "chain: called with '$(args_line)'"

echo "argument values with spaces and quotes stay one argument"
run PLUGIN_FUNCTION=hello PLUGIN_ARGS='{"name":"a b \"c\""}'; status=$?
expect_log 'a b "c"' "spaces"

echo "missing function"
run; status=$?
expect_status 2 "no function"
expect_out "setting 'function' is required" "no function"

echo "args must be a map"
run PLUGIN_FUNCTION=hello PLUGIN_ARGS='a,b'; status=$?
expect_status 2 "bad args"

echo "a failing function fails the step with dagger's status"
run PLUGIN_FUNCTION=fail STUB_EXIT=3; status=$?
expect_status 3 "fail"
expect_out "stub dagger output" "fail"
expect_out "dagger failed with status 3" "fail"

echo "secrets go as env:// and never appear on the command line or in the log"
run PLUGIN_FUNCTION=check-secret PLUGIN_SECRETS='{"token":"s3cr3t-value"}'; status=$?
expect_status 0 "secret"
expect_log "env://NEEV_DAGGER_SECRET_1" "secret"
expect_log "NEEV_DAGGER_SECRET_1=s3cr3t-value" "secret reaches dagger's env"
expect_log "PLUGIN_SECRETS=<unset>" "plugin's copy removed"
expect_no "s3cr3t-value" "$work/out" "secret in log"
sed '/^--$/q' "$STUB_LOG" >"$work/argv"
expect_no "s3cr3t-value" "$work/argv" "secret on command line"

echo "engine"
run PLUGIN_FUNCTION=hello PLUGIN_ENGINE=docker-container://engine; status=$?
expect_status 0 "engine"
expect_log "RUNNER_HOST=docker-container://engine" "engine"
run PLUGIN_FUNCTION=hello PLUGIN_ENGINE=docker-container://engine STUB_EXIT=1; status=$?
expect_status 1 "engine failure"
expect_out "engine: docker-container://engine" "engine failure names the engine"
run PLUGIN_FUNCTION=hello PLUGIN_ENGINE=tcp://127.0.0.1:1 PLUGIN_ENGINE_CONNECT_TIMEOUT=5; status=$?
expect_status 2 "unreachable tcp engine"
expect_out "engine tcp://127.0.0.1:1 not reachable within 5s" "unreachable tcp engine"
[[ ! -e "$STUB_LOG" ]] && ok || fail "unreachable tcp engine: dagger was still called"

echo "export"
run PLUGIN_FUNCTION=report PLUGIN_EXPORT=out/; status=$?
[[ "$(args_line)" == "--progress plain -vv call report export --path out/" ]] && ok || fail "export: '$(args_line)'"

echo "exit_code_file"
cd "$work" || exit 1
run PLUGIN_FUNCTION=report PLUGIN_EXPORT="$work/out1" PLUGIN_EXIT_CODE_FILE=exit-code STUB_EXIT_CODE=5; status=$?
expect_status 5 "exit code 5"
run PLUGIN_FUNCTION=report PLUGIN_EXPORT="$work/out2" PLUGIN_EXIT_CODE_FILE=exit-code STUB_EXIT_CODE=0; status=$?
expect_status 0 "exit code 0"
run PLUGIN_FUNCTION=report PLUGIN_EXIT_CODE_FILE=exit-code; status=$?
expect_status 2 "exit_code_file without export"
cd "$root" || exit 1

echo "cancel stops dagger"
rm -f "$STUB_LOG.pid"
env PLUGIN_FUNCTION=hello STUB_SLEEP=30 "$plugin" >"$work/out" 2>&1 &
pid=$!
for _ in $(seq 50); do [[ -s "$STUB_LOG.pid" ]] && break; sleep 0.1; done
kill -TERM "$pid"
wait "$pid"; status=$?
expect_status 143 "cancel"
stub_pid="$(cat "$STUB_LOG.pid" 2>/dev/null)"
sleep 0.5
if [[ -n "$stub_pid" ]] && kill -0 "$stub_pid" 2>/dev/null; then
  fail "cancel: dagger (pid $stub_pid) still running"; kill -KILL "$stub_pid"
else ok; fi

echo
echo "$passed passed, $failed failed"
[[ $failed -eq 0 ]]
