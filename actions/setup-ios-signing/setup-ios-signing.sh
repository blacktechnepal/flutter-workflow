#!/usr/bin/env bash
set -euo pipefail

for tool in keychain app-store-connect xcode-project; do
  command -v "$tool" > /dev/null || { echo "::error::$tool not found: run host/macos/provision.sh on this runner"; exit 1; }
done
for var in APP_STORE_CONNECT_ISSUER_ID APP_STORE_CONNECT_KEY_IDENTIFIER APP_STORE_CONNECT_PRIVATE_KEY CERTIFICATE_PRIVATE_KEY; do
  if [ -z "${!var:-}" ]; then
    echo "::error::$var is empty: pass the secret to the workflow"
    exit 1
  fi
done

keychain_path="$RUNNER_TEMP/ci-signing.keychain-db"
certificates="$RUNNER_TEMP/certificates"
export_options="$RUNNER_TEMP/export_options.plist"

# Makes the temporary keychain the default for this session until
# actions/cleanup (or the job-completed hook) restores the login keychain.
keychain initialize --path "$keychain_path"
echo "CI_KEYCHAIN=$keychain_path" >> "$GITHUB_ENV"
# Search only this keychain (plus System, for Apple's root certificates).
# Left in the list, the login keychain's own identities (a personal "Apple
# Development" cert) win for projects that sign with "iPhone Developer", and
# a locked login keychain then fails codesign with errSecInternalComponent.
security list-keychains -d user -s "$keychain_path" /Library/Keychains/System.keychain

# With --create, a distribution certificate is created for
# CERTIFICATE_PRIVATE_KEY when none exists for that key yet.
# Exact ids only: by default a bundle id also matches every id that starts
# with it, which would create profiles for unrelated apps such as a
# com.example.app.beta sibling.
app-store-connect fetch-signing-files "$BUNDLE_ID" \
  --platform IOS --type IOS_APP_STORE --create --strict-match-identifier \
  --certificates-dir "$certificates"
# Extensions share the certificate; only their profiles are kept.
for id in ${EXTENSION_BUNDLE_IDS//,/ }; do
  app-store-connect fetch-signing-files "$id" \
    --platform IOS --type IOS_APP_STORE --create --strict-match-identifier \
    --certificates-dir "$RUNNER_TEMP/extension-certificates"
done
rm -rf "$RUNNER_TEMP/extension-certificates"
keychain add-certificates --path "$keychain_path" --certificate "$certificates/*.p12"

# manageAppVersionAndBuildNumber=false: Xcode must not rewrite the build
# number at export, or the build stops matching its Shorebird release.
xcode-project use-profiles \
  --project "$XCODE_PROJECT" \
  --export-options-plist "$export_options" \
  --custom-export-options '{"manageAppVersionAndBuildNumber": false}'

rm -rf "$certificates"
echo "export-options-plist=$export_options" >> "$GITHUB_OUTPUT"
