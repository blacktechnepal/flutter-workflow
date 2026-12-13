# Changelog

## Unreleased

## 1.1.4

- Apply only the freshly fetched App Store profiles in `setup-ios-signing`, so an Xcode-managed profile on the runner can't switch the archive to automatic signing and fail with "No signing certificate iOS Development"

## 1.1.3

- Search only the job's signing keychain in `setup-ios-signing`, so a locked login keychain's identities can't fail codesign with `errSecInternalComponent`; `cleanup` and the job-completed hook restore the login keychain's search list

## 1.1.2

- Install the app's NDK with sdkmanager in `setup-android` and repair a nested NDK install

## 1.1.1

- Match the iOS bundle id exactly when fetching signing files; add `extension-bundle-ids` for app extensions

## 1.1.0

- Add `shorebird` input to release workflows: `false` builds with plain `flutter build`
- Support apps without flavors: `flavor` defaults to empty, `entry-point` to `lib/main.dart`
- Take release notes from every `release_notes_<locale>.txt`, Codemagic-style; drop `release-notes-locale`
- Install codemagic-cli-tools in a venv on the system Python and Android command-line tools from Google, not Homebrew
- Read the runner version from the release redirect, not the rate-limited API

## 1.0.0

- Add `ios_release.yml`, `ios_patch.yml`, `android_release.yml`, `android_patch.yml`
- Add actions `setup-flutter`, `setup-xcode`, `setup-shorebird`, `setup-android`, `setup-ios-signing`, `bootstrap`, `cleanup`
- Add runner hooks: one-job-at-a-time machine lock, disk check, build output and secret cleanup
- Add `ci-janitor` with nightly LaunchAgent
- Add macOS `provision.sh` and `register-runner.sh`
- Add `self_test.yml`: shellcheck, actionlint, hook smoke test on Ubuntu and macOS
