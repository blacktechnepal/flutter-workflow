#!/usr/bin/env bash
# A universal APK for side-loading, derived from the release .aab so Dart is
# not compiled twice. Needs AAB, APK_OUT and the ANDROID_KEYSTORE_* env from
# actions/setup-android. bundletool is cached per version in $CI_ROOT/tools.
set -euo pipefail
BUNDLETOOL_VERSION=1.18.1
jar="${CI_ROOT:-$RUNNER_TEMP}/tools/bundletool-$BUNDLETOOL_VERSION.jar"
if [ ! -f "$jar" ]; then
  mkdir -p "$(dirname "$jar")"
  curl --proto '=https' --tlsv1.2 -sSfL -o "$jar.part" \
    "https://github.com/google/bundletool/releases/download/$BUNDLETOOL_VERSION/bundletool-all-$BUNDLETOOL_VERSION.jar"
  mv "$jar.part" "$jar"
fi
[ -f "$AAB" ] || { echo "::error::Missing $AAB: the release did not produce a bundle"; exit 1; }
work=$(mktemp -d "$RUNNER_TEMP/apk.XXXXXX")
# Passwords go through files, not argv, so they stay out of `ps` and the log.
printf '%s' "$ANDROID_KEYSTORE_PASSWORD" > "$work/ks_pass"
printf '%s' "$ANDROID_KEYSTORE_PRIVATE_KEY_PASSWORD" > "$work/key_pass"
java -jar "$jar" build-apks \
  --bundle="$AAB" --output="$work/app.apks" --mode=universal \
  --ks="$ANDROID_KEYSTORE_PATH" --ks-pass="file:$work/ks_pass" \
  --ks-key-alias="$ANDROID_KEYSTORE_ALIAS" --key-pass="file:$work/key_pass"
mkdir -p "$(dirname "$APK_OUT")"
unzip -p "$work/app.apks" universal.apk > "$APK_OUT"
rm -rf "$work"
ls -lh "$APK_OUT"
