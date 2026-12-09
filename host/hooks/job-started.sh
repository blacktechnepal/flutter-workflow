#!/usr/bin/env bash
# Runner hook: runs before every job on this machine, whatever the repo.
# Set in each runner's .env as ACTIONS_RUNNER_HOOK_JOB_STARTED.
#
# 1. Machine lock: at most CI_MAX_JOBS jobs at once across every runner
#    registration on this machine (GitHub's `concurrency:` is per repo).
# 2. Disk check: clean up when space is low, fail with a readable error
#    when cleaning is not enough.
set -uo pipefail

CI_ROOT=${CI_ROOT:-/opt/ci}
# shellcheck source=host/lib/ci-lib.sh
. "$CI_ROOT/lib/ci-lib.sh"
ci_load_conf

slots="$CI_ROOT/locks/machine"
mkdir -p "$slots"
worker=$(ci_worker_pid)
job="${GITHUB_REPOSITORY:-?} · ${GITHUB_WORKFLOW:-?} · run ${GITHUB_RUN_ID:-?}"

take_slot() {
  local i=1
  while [ "$i" -le "$CI_MAX_JOBS" ]; do
    if ci_lock_try "$slots/slot-$i" "$worker"; then
      echo "$job" > "$slots/slot-$i/job"
      echo "$slots/slot-$i"
      return 0
    fi
    i=$((i + 1))
  done
  return 1
}

release_slot() {
  local s
  for s in "$slots"/slot-*; do
    [ -d "$s" ] && ci_lock_release "$s" "$worker"
  done
}

start=$(date +%s)
announced=
while ! slot=$(take_slot); do
  if [ -z "$announced" ]; then
    echo "This machine runs ${CI_MAX_JOBS} job(s) at a time. Waiting for:"
    cat "$slots"/slot-*/job 2>/dev/null | sed 's/^/  /'
    announced=1
  fi
  if [ $(($(date +%s) - start)) -ge "$CI_LOCK_TIMEOUT" ]; then
    echo "::error::Waited ${CI_LOCK_TIMEOUT}s for this machine to be free. See $CI_ROOT/locks/machine."
    exit 1
  fi
  sleep 10
done
echo "Holding $slot for $job"

# ci-janitor removes workspaces whose repo has not run for a while.
if [ -n "${GITHUB_WORKSPACE:-}" ]; then
  repo_dir=$(dirname "$GITHUB_WORKSPACE")
  [ -d "$repo_dir" ] && touch "$repo_dir/.ci-last-used"
fi

disk_path=${GITHUB_WORKSPACE:-$CI_ROOT}
[ -d "$disk_path" ] || disk_path=$CI_ROOT
free=$(ci_free_gb "$disk_path")
if [ "${free:-0}" -lt "$CI_MIN_FREE_GB" ]; then
  echo "Only ${free} GB free (want ${CI_MIN_FREE_GB}); running ci-janitor --quick"
  "$CI_ROOT/bin/ci-janitor" --quick || true
  free=$(ci_free_gb "$disk_path")
fi
if [ "${free:-0}" -lt "$CI_HARD_MIN_FREE_GB" ]; then
  echo "::error::Runner disk low: ${free} GB free, need ${CI_HARD_MIN_FREE_GB}. Free space on this machine (ci-janitor --force, then see what else fills it)."
  release_slot
  exit 1
fi
echo "Disk: ${free} GB free"
exit 0
