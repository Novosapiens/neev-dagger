#!/usr/bin/env bash
# Tests against a real Dagger engine, calling the module in tests/module.
# Needs dagger, jq and a container runtime for the engine. Usage: tests/engine.sh
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
plugin="$root/neev-dagger"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$root" || exit 1
export DAGGER_NO_NAG=1

failed=0 passed=0
check() { # check NAME WANT_STATUS [WANT_TEXT] -- env...
  local name="$1" want="$2" text="$3"; shift 4
  env PLUGIN_MODULE=tests/module "$@" "$plugin" >"$work/out" 2>&1; local status=$?
  if [[ "$status" != "$want" ]]; then
    echo "FAIL $name: status $status, want $want"; tail -20 "$work/out"; failed=$((failed + 1)); return
  fi
  if [[ -n "$text" ]] && ! grep -qF -- "$text" "$work/out"; then
    echo "FAIL $name: '$text' not in output"; tail -20 "$work/out"; failed=$((failed + 1)); return
  fi
  echo "ok   $name"; passed=$((passed + 1))
}

check "hello" 0 "hi, x" -- PLUGIN_FUNCTION=hello PLUGIN_MODULE_ARGS='{"greeting":"hi"}' PLUGIN_ARGS='{"name":"x"}'
check "failing function fails the step with its status" 3 "failing on purpose" -- PLUGIN_FUNCTION=fail PLUGIN_ARGS='{"code":3}'
sha="$(printf %s s3cr3t-value | { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1)"
check "secret reaches the function" 0 "secret ok" -- PLUGIN_FUNCTION=check-secret \
  PLUGIN_ARGS="{\"want-sha-256\":\"$sha\"}" PLUGIN_SECRETS='{"token":"s3cr3t-value"}'
if grep -qF "s3cr3t-value" "$work/out"; then echo "FAIL secret printed in the log"; failed=$((failed + 1)); fi
check "wrong secret fails" 1 "" -- PLUGIN_FUNCTION=check-secret \
  PLUGIN_ARGS='{"want-sha-256":"0000"}' PLUGIN_SECRETS='{"token":"s3cr3t-value"}'
check "export writes the folder" 0 "" -- PLUGIN_FUNCTION=report PLUGIN_EXPORT="$work/out1"
if [[ "$(cat "$work/out1/result.txt" 2>/dev/null)" == "report" ]]; then echo "ok   export content"; passed=$((passed + 1));
else echo "FAIL export: $work/out1/result.txt missing"; failed=$((failed + 1)); fi
check "exit_code_file sets the status" 4 "status from" -- PLUGIN_FUNCTION=report PLUGIN_ARGS='{"code":4}' \
  PLUGIN_EXPORT="$work/out2" PLUGIN_EXIT_CODE_FILE=exit-code
check "unreachable engine fails fast, naming it" 2 "engine tcp://127.0.0.1:1 not reachable" -- PLUGIN_FUNCTION=hello \
  PLUGIN_ARGS='{"name":"x"}' PLUGIN_ENGINE=tcp://127.0.0.1:1

echo
echo "$passed passed, $failed failed"
[[ $failed -eq 0 ]]
