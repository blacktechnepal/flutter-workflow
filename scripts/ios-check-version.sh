#!/usr/bin/env bash
# Fails in seconds, before any build, when Apple would reject the upload:
# the version name is already released or in review, or the build number
# is already used. Read-only. Needs BUNDLE_ID and the App Store Connect
# API key in the environment.
set -euo pipefail
pubspec=$(awk '/^version:[[:space:]]/ { print $2; exit }' pubspec.yaml)
name="${pubspec%%+*}"
build="${pubspec##*+}"

json_count() { python3 -c 'import json,sys; d=json.load(sys.stdin); d=d.get("data",d) if isinstance(d,dict) else d; print(len(d))'; }
json_first_id() { python3 -c 'import json,sys; d=json.load(sys.stdin); d=d.get("data",d) if isinstance(d,dict) else d; print(d[0]["id"])'; }

app_id=$(app-store-connect apps list \
  --bundle-id-identifier "$BUNDLE_ID" --strict-match-identifier --json | json_first_id)
echo "App Store Connect app id: $app_id"

for state in READY_FOR_SALE REPLACED_WITH_NEW_VERSION PENDING_DEVELOPER_RELEASE \
  PENDING_APPLE_RELEASE PROCESSING_FOR_APP_STORE DEVELOPER_REMOVED_FROM_SALE; do
  hits=$(app-store-connect apps list --app-id "$app_id" \
    --version-string "$name" --platform IOS --state "$state" --json 2> /dev/null | json_count || echo 0)
  if [ "$hits" != 0 ]; then
    echo "::error::Version $name is already $state on the App Store. Bump the version name and run again."
    exit 1
  fi
done

latest=$(app-store-connect get-latest-build-number "$app_id" --platform IOS)
echo "pubspec $pubspec · highest build on App Store Connect: $latest"
if [ "$build" -le "$latest" ]; then
  echo "::error::Build number $build is already used on App Store Connect (latest $latest). Bump pubspec and run again."
  exit 1
fi
