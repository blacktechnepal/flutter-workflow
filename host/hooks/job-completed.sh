#!/usr/bin/env bash
# Runner hook: runs after every job on this machine, whatever the repo.
# Set in each runner's .env as ACTIONS_RUNNER_HOOK_JOB_COMPLETED.
#
# Deletes build output and anything secret the job left behind, then
# releases the machine lock. Never fails the job: always exits 0.
set -u

CI_ROOT=${CI_ROOT:-/opt/ci}
# shellcheck source=host/lib/ci-lib.sh
. "$CI_ROOT/lib/ci-lib.sh"
ci_load_conf

# Build output. Only well-known generated folders at the app roots most
# repos use, never a broad `find`: a tracked folder named `build` deeper in
# the tree must survive. `actions/checkout` restores anything tracked.
ws=${GITHUB_WORKSPACE:-}
if [ -n "$ws" ] && [ -d "$ws" ]; then
  for base in "$ws" "$ws"/packages/* "$ws"/apps/*; do
    [ -d "$base" ] || continue
    rm -rf "$base/build" "$base/.dart_tool" \
      "$base/android/.gradle" "$base/android/app/build" \
      "$base/ios/Pods" "$base/ios/build" \
      "$base/.env"
  done
  rm -rf "$ws/.flutter-workflow"
fi

# Signing keychains a job created and did not delete (it was cancelled or
# crashed before its cleanup step). Put the login keychain back as default.
# Only ever touches keychains under $RUNNER_TEMP: the Mac may be shared
# with a person, whose own keychain choices are left alone.
if [ "$(uname -s)" = Darwin ] && [ -n "${RUNNER_TEMP:-}" ] && [ -d "$RUNNER_TEMP" ]; then
  default=$(security default-keychain -d user 2>/dev/null | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//')
  case $default in
    "$RUNNER_TEMP"/*)
      login="$HOME/Library/Keychains/login.keychain-db"
      [ -f "$login" ] && security default-keychain -d user -s "$login" 2>/dev/null
      [ -f "$login" ] && security list-keychains -d user -s "$login" 2>/dev/null
      ;;
  esac
  for kc in "$RUNNER_TEMP"/*.keychain-db; do
    [ -f "$kc" ] || continue
    security delete-keychain "$kc" 2>/dev/null || true
  done
fi

# Decoded keystores, certificates, export options.
if [ -n "${RUNNER_TEMP:-}" ] && [ -d "$RUNNER_TEMP" ]; then
  find "$RUNNER_TEMP" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true
fi

worker=$(ci_worker_pid)
for s in "$CI_ROOT"/locks/machine/slot-*; do
  [ -d "$s" ] && ci_lock_release "$s" "$worker"
done
exit 0
