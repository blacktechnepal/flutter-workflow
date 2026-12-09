#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=host/lib/ci-lib.sh
. "$GITHUB_ACTION_PATH/../../host/lib/ci-lib.sh"
: "${CI_ROOT:?This runner is not provisioned (no CI_ROOT). See the Machine setup section of the flutter-workflow README.}"

if ! java -version 2>&1 | grep -Eq "version \"${INPUT_JAVA_VERSION}[.\"]"; then
  echo "::error::JDK $INPUT_JAVA_VERSION not found (java -version: $(java -version 2>&1 | head -1)). Check JAVA_HOME in the runner's .env."
  exit 1
fi
if [ -z "${ANDROID_HOME:-}" ] || [ ! -d "$ANDROID_HOME/platform-tools" ]; then
  echo "::error::No Android SDK at ANDROID_HOME='${ANDROID_HOME:-}'. Run the host provision script."
  exit 1
fi
echo "JDK: $(java -version 2>&1 | head -1) · ANDROID_HOME=$ANDROID_HOME"

# The NDK, installed here with sdkmanager rather than left to Gradle: Gradle
# installs it on first use, and an unzip that ends with more than one entry in
# the folder (a Finder .DS_Store is enough) leaves it nested one level too deep
# ("sdkmanager did not install NDK ..."). The version is the app's literal
# ndkVersion if it sets one, else Flutter's default.
ndk_version=''
for f in android/app/build.gradle.kts android/app/build.gradle; do
  [ -f "$f" ] || continue
  ndk_version=$(sed -nE 's/^[[:space:]]*ndkVersion[[:space:]]*=?[[:space:]]*"([0-9.]+)".*/\1/p' "$f" | head -1)
  break
done
flutter_ext="${FLUTTER_ROOT:-}/packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt"
if [ -z "$ndk_version" ] && [ -f "$flutter_ext" ]; then
  ndk_version=$(sed -nE 's/.*val ndkVersion: String = "([0-9.]+)".*/\1/p' "$flutter_ext" | head -1)
fi
if [ -n "$ndk_version" ]; then
  ndk="$ANDROID_HOME/ndk/$ndk_version"
  lock="$CI_ROOT/locks/android-sdk"
  ci_lock_wait "$lock" $$ 1800 "Another job is installing into the Android SDK; waiting" ||
    { echo "::error::Timed out waiting for the Android SDK lock"; exit 1; }
  trap 'ci_lock_release "$lock" $$' EXIT
  # Repair a nested install left by an earlier run.
  if [ ! -f "$ndk/source.properties" ] && [ -d "$ndk" ]; then
    nested=$(find "$ndk" -mindepth 2 -maxdepth 2 -name source.properties | head -1)
    if [ -n "$nested" ]; then
      echo "Repairing nested NDK install in $ndk"
      inner=$(dirname "$nested")
      find "$ndk" -mindepth 1 -maxdepth 1 ! -path "$inner" ! -name package.xml -exec rm -rf {} +
      find "$inner" -mindepth 1 -maxdepth 1 -exec mv {} "$ndk/" \;
      rmdir "$inner"
    else
      rm -rf "$ndk"
    fi
  fi
  if [ ! -f "$ndk/source.properties" ]; then
    sdkmanager="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
    [ -x "$sdkmanager" ] || { echo "::error::No sdkmanager in $ANDROID_HOME. Run the host provision script."; exit 1; }
    echo "Installing NDK $ndk_version"
    "$sdkmanager" --sdk_root="$ANDROID_HOME" "ndk;$ndk_version" > /dev/null
    nested=$(find "$ndk" -mindepth 2 -maxdepth 2 -name source.properties | head -1)
    if [ ! -f "$ndk/source.properties" ] && [ -n "$nested" ]; then
      inner=$(dirname "$nested")
      find "$ndk" -mindepth 1 -maxdepth 1 ! -path "$inner" ! -name package.xml -exec rm -rf {} +
      find "$inner" -mindepth 1 -maxdepth 1 -exec mv {} "$ndk/" \;
      rmdir "$inner"
    fi
    [ -f "$ndk/source.properties" ] || { echo "::error::NDK $ndk_version did not install into $ndk"; exit 1; }
  fi
  ci_lock_release "$lock" $$
  trap - EXIT
  echo "NDK: $ndk_version"
fi

if [ -n "$KEYSTORE_B64" ]; then
  keystore="$RUNNER_TEMP/upload-keystore.jks"
  printf '%s' "$KEYSTORE_B64" | base64 --decode > "$keystore"
  [ -s "$keystore" ] || { echo "::error::keystore decoded empty"; exit 1; }
  {
    echo "ANDROID_KEYSTORE_PATH=$keystore"
    echo "ANDROID_KEYSTORE_PASSWORD=$STORE_PASSWORD"
    echo "ANDROID_KEYSTORE_ALIAS=$KEY_ALIAS"
    echo "ANDROID_KEYSTORE_PRIVATE_KEY_PASSWORD=$KEY_PASSWORD"
  } >> "$GITHUB_ENV"
fi
