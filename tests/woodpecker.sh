#!/usr/bin/env bash
# End-to-end tests: run the plugin as a Woodpecker step with woodpecker-cli exec
# on the local backend, where a plugin is an executable on PATH.
# Needs woodpecker-cli, dagger, jq and a container runtime. Usage: tests/woodpecker.sh
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$root" || exit 1
export PATH="$root:$PATH" DAGGER_NO_NAG=1
secret=s3cr3t-value

failed=0 passed=0
# exec_case NAME PIPELINE WANT(pass|fail) TEXT [extra woodpecker-cli args...]
exec_case() {
  local name="$1" file="$2" want="$3" text="$4" got=pass; shift 4
  woodpecker-cli exec --backend-engine local --repo-path "$root" "$@" \
    "tests/woodpecker/$file" >"$work/out" 2>&1 || got=fail
  if [[ "$got" != "$want" ]]; then
    echo "FAIL $name: pipeline ${got}ed, want $want"; tail -25 "$work/out"; failed=$((failed + 1)); return 1
  fi
  if [[ -n "$text" ]] && ! grep -qF -- "$text" "$work/out"; then
    echo "FAIL $name: '$text' not in the log"; tail -25 "$work/out"; failed=$((failed + 1)); return 1
  fi
  echo "ok   $name"; passed=$((passed + 1))
}

exec_case "plugin found on PATH, settings and args reach dagger" hello.yml pass "hi, woodpecker"
exec_case "failing function fails the step" fail.yml fail "dagger failed with status 3"
exec_case "from_secret reaches the function as a Dagger secret" secret.yml pass "secret ok" \
  --secrets "test_token=$secret"
if grep -qF "$secret" "$work/out"; then echo "FAIL secret printed in the log"; failed=$((failed + 1)); fi
exec_case "export and exit_code_file" report.yml pass "status from out/report/exit-code: 0"

# Woodpecker's timeout must stop dagger too. Use the fake dagger, which sleeps
# and writes its pid, so this needs no engine.
stub_log="$work/stub.log"
PATH="$root/tests/stub:$PATH" STUB_LOG="$stub_log" STUB_SLEEP=300 \
  exec_case "Woodpecker's timeout stops the step" timeout.yml fail "" --timeout 10s
sleep 2
stub_pid="$(cat "$stub_log.pid" 2>/dev/null)"
if [[ -z "$stub_pid" ]]; then
  echo "FAIL timeout: the fake dagger never started"; failed=$((failed + 1))
elif kill -0 "$stub_pid" 2>/dev/null; then
  echo "FAIL timeout: dagger (pid $stub_pid) still running after the step was stopped"
  kill -KILL "$stub_pid"; failed=$((failed + 1))
else
  echo "ok   no dagger process left after the timeout"; passed=$((passed + 1))
fi

echo
echo "$passed passed, $failed failed"
[[ $failed -eq 0 ]]
