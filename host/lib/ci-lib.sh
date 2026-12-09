# shellcheck shell=bash
# Helpers shared by the runner hooks, ci-janitor and the composite actions.
#
# Must run under the bash 3.2 that ships with macOS and under GNU or BSD
# tools: no associative arrays, mapfile, ${var,,}, `du --max-depth`,
# `stat -c` or `find -printf`.

ci_log() { printf '[ci] %s\n' "$*" >&2; }

# Free space on the filesystem holding $1, in whole GB.
ci_free_gb() {
  df -Pk "${1:-/}" 2>/dev/null | awk 'NR == 2 { print int($4 / 1048576) }'
}

# Size of $1 in whole GB, 0 when missing.
ci_size_gb() {
  if [ ! -e "$1" ]; then
    echo 0
    return
  fi
  du -sk "$1" 2>/dev/null | awk '{ print int($1 / 1048576) }'
}

ci_pid_alive() { [ -n "${1:-}" ] && kill -0 "$1" 2>/dev/null; }

# True when $1 exists and was last modified more than $2 days ago.
ci_older_than_days() {
  [ -e "$1" ] && [ -n "$(find "$1" -maxdepth 0 -mtime +"$2" 2>/dev/null)" ]
}

# The PID of the Runner.Worker running this job, found by walking up the
# process tree. Falls back to the parent PID outside a runner.
ci_worker_pid() {
  local pid=$$ cmd hops=0
  while [ -n "$pid" ] && [ "$pid" -gt 1 ] && [ "$hops" -lt 12 ]; do
    cmd=$(ps -o command= -p "$pid" 2>/dev/null || true)
    case $cmd in
      *Runner.Worker*)
        echo "$pid"
        return 0
        ;;
    esac
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
    hops=$((hops + 1))
  done
  echo "$PPID"
}

# Locks are directories: `mkdir` is atomic on every filesystem we use and
# needs no `flock` (macOS has none). The directory holds the owner's PID,
# so a lock whose owner died is taken over instead of blocking forever.
#
# ci_lock_try DIR OWNER_PID: take the lock once. Returns 0 when taken.
ci_lock_try() {
  local dir=$1 owner=$2 holder
  if mkdir "$dir" 2>/dev/null; then
    echo "$owner" > "$dir/pid"
    return 0
  fi
  holder=$(cat "$dir/pid" 2>/dev/null || true)
  if [ -z "$holder" ]; then
    # Being created this instant, or its creator died before writing the
    # PID. Only the second case is still empty a minute later.
    if [ -n "$(find "$dir" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then
      rm -rf "$dir"
    fi
    return 1
  fi
  if ! ci_pid_alive "$holder"; then
    ci_log "Taking over $dir: its owner (pid $holder) is gone"
    rm -rf "$dir"
    if mkdir "$dir" 2>/dev/null; then
      echo "$owner" > "$dir/pid"
      return 0
    fi
  fi
  return 1
}

# ci_lock_wait DIR OWNER_PID TIMEOUT_SECONDS [MESSAGE]: wait for the lock.
ci_lock_wait() {
  local dir=$1 owner=$2 timeout=$3 message=${4:-} waited=0
  mkdir -p "$(dirname "$dir")"
  while ! ci_lock_try "$dir" "$owner"; do
    if [ "$waited" -eq 0 ] && [ -n "$message" ]; then
      ci_log "$message"
    fi
    if [ "$waited" -ge "$timeout" ]; then
      return 1
    fi
    sleep 5
    waited=$((waited + 5))
  done
}

# ci_lock_release DIR OWNER_PID: release the lock if OWNER_PID holds it.
ci_lock_release() {
  local dir=$1 owner=$2
  if [ "$(cat "$dir/pid" 2>/dev/null || true)" = "$owner" ]; then
    rm -rf "$dir"
  fi
}

# Loads /opt/ci/ci.conf (or $CI_ROOT/ci.conf) and fills in defaults.
ci_load_conf() {
  CI_ROOT=${CI_ROOT:-/opt/ci}
  if [ -f "$CI_ROOT/ci.conf" ]; then
    # shellcheck source=/dev/null
    . "$CI_ROOT/ci.conf"
  fi
  CI_MAX_JOBS=${CI_MAX_JOBS:-1}
  CI_LOCK_TIMEOUT=${CI_LOCK_TIMEOUT:-10800}
  CI_MIN_FREE_GB=${CI_MIN_FREE_GB:-40}
  CI_HARD_MIN_FREE_GB=${CI_HARD_MIN_FREE_GB:-25}
  CI_RUNNER_DIRS=${CI_RUNNER_DIRS:-"$HOME/actions-runner*"}
  CI_GRADLE_HOME=${CI_GRADLE_HOME:-$CI_ROOT/gradle}
  CI_PUB_CACHE=${CI_PUB_CACHE:-$CI_ROOT/pub-cache}
}
