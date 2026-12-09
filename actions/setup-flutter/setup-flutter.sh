#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=../../host/lib/ci-lib.sh
. "$GITHUB_ACTION_PATH/../../host/lib/ci-lib.sh"
: "${CI_ROOT:?This runner is not provisioned (no CI_ROOT). See the Machine setup section of the flutter-workflow README.}"

version=$INPUT_VERSION
if [ -z "$version" ]; then
  [ -f "$INPUT_VERSION_FILE" ] || { echo "::error::No Flutter version: pass 'flutter-version' or add $INPUT_VERSION_FILE"; exit 1; }
  version=$(jq -r '.flutter // .flutterSdkVersion // empty' "$INPUT_VERSION_FILE")
fi
if ! printf '%s' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+([.+-][0-9A-Za-z.]+)?$'; then
  echo "::error::'$version' is not a Flutter release version (channels are not supported: pin one)"
  exit 1
fi

root="$CI_ROOT/flutter/$version"
lock="$CI_ROOT/locks/flutter-$version"
ci_lock_wait "$lock" $$ 1800 "Another job is installing Flutter $version; waiting" ||
  { echo "::error::Timed out waiting for $lock"; exit 1; }
trap 'ci_lock_release "$lock" $$' EXIT

if [ ! -f "$root/.ci-complete" ]; then
  echo "Installing Flutter $version into $root"
  rm -rf "$root"
  git clone --quiet --depth 1 --branch "$version" https://github.com/flutter/flutter.git "$root"
fi
"$root/bin/flutter" --version
if [ -n "$INPUT_PRECACHE" ]; then
  flags=
  for p in $(printf '%s' "$INPUT_PRECACHE" | tr ',' ' '); do
    flags="$flags --$p"
  done
  # shellcheck disable=SC2086 # one word per platform
  "$root/bin/flutter" precache $flags
fi
touch "$root/.ci-complete" "$root/.last-used"

echo "$root/bin" >> "$GITHUB_PATH"
echo "${PUB_CACHE:-$HOME/.pub-cache}/bin" >> "$GITHUB_PATH"
echo "FLUTTER_ROOT=$root" >> "$GITHUB_ENV"
echo "version=$version" >> "$GITHUB_OUTPUT"
