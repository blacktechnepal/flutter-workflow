#!/usr/bin/env bash
set -euo pipefail
v=$INPUT_VERSION
app=
for candidate in "/Applications/Xcode-$v.app" "/Applications/Xcode_$v.app"; do
  [ -d "$candidate" ] && app=$candidate && break
done
if [ -z "$app" ]; then
  installed=$(find /Applications -maxdepth 1 -name 'Xcode*.app' 2> /dev/null | tr '\n' ' ')
  echo "::error::Xcode $v is not installed on this runner. Installed: ${installed:-none}. Add it to host/macos/xcode-versions.txt and install it, or change xcode-version."
  exit 1
fi
dev="$app/Contents/Developer"
actual=$(DEVELOPER_DIR=$dev xcodebuild -version | awk 'NR == 1 { print $2 }')
case $actual in
  "$v" | "$v".*) ;;
  *)
    echo "::error::$app is Xcode $actual, not $v"
    exit 1
    ;;
esac
if ! DEVELOPER_DIR=$dev xcodebuild -checkFirstLaunchStatus > /dev/null 2>&1; then
  echo "::error::Xcode $v needs its first-launch setup: on the Mac run sudo DEVELOPER_DIR=$dev xcodebuild -runFirstLaunch"
  exit 1
fi
echo "DEVELOPER_DIR=$dev" >> "$GITHUB_ENV"
echo "Using Xcode $actual ($dev)"
