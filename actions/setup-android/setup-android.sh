#!/usr/bin/env bash
set -euo pipefail

if ! java -version 2>&1 | grep -Eq "version \"${INPUT_JAVA_VERSION}[.\"]"; then
  echo "::error::JDK $INPUT_JAVA_VERSION not found (java -version: $(java -version 2>&1 | head -1)). Check JAVA_HOME in the runner's .env."
  exit 1
fi
if [ -z "${ANDROID_HOME:-}" ] || [ ! -d "$ANDROID_HOME/platform-tools" ]; then
  echo "::error::No Android SDK at ANDROID_HOME='${ANDROID_HOME:-}'. Run the host provision script."
  exit 1
fi
echo "JDK: $(java -version 2>&1 | head -1) · ANDROID_HOME=$ANDROID_HOME"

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
