#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=../../host/lib/ci-lib.sh
. "$GITHUB_ACTION_PATH/../../host/lib/ci-lib.sh"
: "${CI_ROOT:?This runner is not provisioned (no CI_ROOT). See the Machine setup section of the flutter-workflow README.}"

# The CLI commit the Shorebird server in use speaks (CLI 1.6.140). Bump it
# together with the server, never ahead of it.
SHOREBIRD_CLI_SHA=a7d42977f3620014c683ccde51604492a50aefc4

if [ -z "${SHOREBIRD_TOKEN:-}" ]; then
  echo "::error::SHOREBIRD_TOKEN is empty: pass the SHOREBIRD_TOKEN secret to the workflow"
  exit 1
fi
[ -f shorebird.yaml ] || { echo "::error::shorebird.yaml is missing (run shorebird init and commit it)"; exit 1; }
if [ -n "$INPUT_FLAVOR" ] && ! grep -Eq "^[[:space:]]+$INPUT_FLAVOR:[[:space:]]*[0-9a-f-]+" shorebird.yaml; then
  echo "::error::shorebird.yaml has no '$INPUT_FLAVOR' flavor"
  exit 1
fi

home="$CI_ROOT/shorebird"
lock="$CI_ROOT/locks/shorebird"
ci_lock_wait "$lock" $$ 1800 "Another job is updating Shorebird; waiting" ||
  { echo "::error::Timed out waiting for $lock"; exit 1; }
trap 'ci_lock_release "$lock" $$' EXIT

if [ ! -d "$home/.git" ]; then
  rm -rf "$home"
  git clone --quiet https://github.com/shorebirdtech/shorebird.git "$home"
fi
if [ "$(git -C "$home" rev-parse HEAD)" != "$SHOREBIRD_CLI_SHA" ]; then
  git -C "$home" fetch --quiet origin "$SHOREBIRD_CLI_SHA"
  git -C "$home" -c advice.detachedHead=false checkout --quiet --force "$SHOREBIRD_CLI_SHA"
fi
"$home/bin/shorebird" --version
echo "$home/bin" >> "$GITHUB_PATH"
