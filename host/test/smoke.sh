#!/usr/bin/env bash
# shellcheck disable=SC2016 # check() bodies are eval'd later on purpose
# Exercises the hooks and ci-janitor against a throwaway CI_ROOT. Runs in
# self_test.yml on Linux and macOS (bash 3.2), and by hand on a machine
# before provisioning it: nothing outside the temp dir is touched.
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ci-smoke.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

fails=0
pass() { printf 'ok   %s\n' "$*"; }
fail() {
  printf 'FAIL %s\n' "$*"
  fails=$((fails + 1))
}
check() { # DESCRIPTION COMMAND...
  local what=$1
  shift
  if "$@"; then pass "$what"; else fail "$what"; fi
}

export CI_ROOT="$tmp/ci"
export HOME="$tmp/home"
mkdir -p "$CI_ROOT"/{lib,hooks,bin,flutter,locks/machine} "$HOME"
cp "$repo/host/lib/ci-lib.sh" "$CI_ROOT/lib/"
cp "$repo/host/hooks/"*.sh "$CI_ROOT/hooks/"
cp "$repo/host/bin/ci-janitor" "$CI_ROOT/bin/"
runner="$tmp/runners/actions-runner-test"
cat > "$CI_ROOT/ci.conf" << EOF
CI_MAX_JOBS=1
CI_MIN_FREE_GB=0
CI_HARD_MIN_FREE_GB=0
CI_LOCK_TIMEOUT=3
CI_RUNNER_DIRS="$tmp/runners/actions-runner*"
EOF

# A fake job workspace with build output and secrets left behind.
export GITHUB_WORKSPACE="$runner/_work/app/app"
export RUNNER_TEMP="$runner/_work/_temp"
export GITHUB_REPOSITORY=test/app GITHUB_WORKFLOW=smoke GITHUB_RUN_ID=1
mkdir -p "$GITHUB_WORKSPACE"/{build,.dart_tool,lib,android/.gradle,ios/Pods} \
  "$GITHUB_WORKSPACE/packages/ui/build" "$GITHUB_WORKSPACE/lib/build" "$RUNNER_TEMP"
touch "$GITHUB_WORKSPACE/.env" "$RUNNER_TEMP/upload-keystore.jks"

# --- lock primitives --------------------------------------------------------
# shellcheck source=host/lib/ci-lib.sh
. "$CI_ROOT/lib/ci-lib.sh"
check "lock: take a free lock" ci_lock_try "$tmp/l1" $$
check "lock: refuse a held lock" eval '! ci_lock_try "$tmp/l1" 1'
sleep 60 &
other=$!
check "lock: refuse release by non-owner" eval 'ci_lock_release "$tmp/l1" "$other"; [ -d "$tmp/l1" ]'
kill "$other" 2> /dev/null || true
wait "$other" 2> /dev/null || true
ci_lock_release "$tmp/l1" $$
check "lock: owner releases" eval '[ ! -d "$tmp/l1" ]'
mkdir "$tmp/l2" && echo "$other" > "$tmp/l2/pid" # $other is dead now
check "lock: take over from a dead owner" ci_lock_try "$tmp/l2" $$

# --- job-started / job-completed -------------------------------------------
check "job-started: takes the machine slot" bash "$CI_ROOT/hooks/job-started.sh"
check "job-started: slot recorded" eval '[ -f "$CI_ROOT/locks/machine/slot-1/job" ]'
check "job-started: workspace marked used" eval '[ -f "$runner/_work/app/.ci-last-used" ]'

# A second job (another process tree) must wait, then time out.
( sleep 120 ) &
holder=$!
echo "$holder" > "$CI_ROOT/locks/machine/slot-1/pid"
check "job-started: second job waits and times out" eval '! bash "$CI_ROOT/hooks/job-started.sh" > /dev/null'
kill "$holder" 2> /dev/null || true
wait "$holder" 2> /dev/null || true
check "job-started: takes a slot whose job died" bash "$CI_ROOT/hooks/job-started.sh"

check "job-completed: exits 0" bash "$CI_ROOT/hooks/job-completed.sh"
check "job-completed: build output gone" eval '[ ! -e "$GITHUB_WORKSPACE/build" ] && [ ! -e "$GITHUB_WORKSPACE/.dart_tool" ] && [ ! -e "$GITHUB_WORKSPACE/ios/Pods" ] && [ ! -e "$GITHUB_WORKSPACE/android/.gradle" ] && [ ! -e "$GITHUB_WORKSPACE/packages/ui/build" ]'
check "job-completed: .env and temp secrets gone" eval '[ ! -e "$GITHUB_WORKSPACE/.env" ] && [ ! -e "$RUNNER_TEMP/upload-keystore.jks" ]'
check "job-completed: nested tracked build/ kept" eval '[ -d "$GITHUB_WORKSPACE/lib/build" ]'
check "job-completed: slot released" eval '[ -z "$(ls "$CI_ROOT/locks/machine")" ]'

# --- ci-janitor ---------------------------------------------------------------
mkdir -p "$CI_ROOT/flutter/1.0.0" "$CI_ROOT/flutter/2.0.0" \
  "$runner/_work/stale" "$runner/_work/_tool" "$runner/_diag"
touch -t 202001010000 "$CI_ROOT/flutter/1.0.0/.last-used" "$runner/_work/stale" "$runner/_work/_tool"
touch "$CI_ROOT/flutter/2.0.0/.last-used"
touch -t 202001010000 "$runner/_diag/Worker_old.log"
touch "$runner/_diag/Worker_new.log"

check "janitor: dry run deletes nothing" eval '"$CI_ROOT/bin/ci-janitor" --dry-run > /dev/null && [ -d "$CI_ROOT/flutter/1.0.0" ]'
( sleep 120 ) &
holder=$!
mkdir -p "$CI_ROOT/locks/machine/slot-1" && echo "$holder" > "$CI_ROOT/locks/machine/slot-1/pid"
check "janitor: skips while a job runs" eval '"$CI_ROOT/bin/ci-janitor" > /dev/null && [ -d "$CI_ROOT/flutter/1.0.0" ]'
kill "$holder" 2> /dev/null || true
wait "$holder" 2> /dev/null || true
rm -rf "$CI_ROOT/locks/machine/slot-1"
check "janitor: full run exits 0" eval '"$CI_ROOT/bin/ci-janitor" > /dev/null'
check "janitor: old Flutter removed, recent kept" eval '[ ! -e "$CI_ROOT/flutter/1.0.0" ] && [ -d "$CI_ROOT/flutter/2.0.0" ]'
check "janitor: stale workspace removed, _tool kept" eval '[ ! -e "$runner/_work/stale" ] && [ -d "$runner/_work/_tool" ] && [ -d "$runner/_work/app" ]'
check "janitor: old runner log removed, new kept" eval '[ ! -e "$runner/_diag/Worker_old.log" ] && [ -e "$runner/_diag/Worker_new.log" ]'

echo
if [ "$fails" -gt 0 ]; then
  echo "$fails check(s) failed"
  exit 1
fi
echo "all checks passed"
