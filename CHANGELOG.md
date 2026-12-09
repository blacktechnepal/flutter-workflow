# Changelog

## Unreleased

- Install codemagic-cli-tools in a venv on the system Python and Android command-line tools from Google, not Homebrew

## 1.0.0 (2026-12-09)

- Add `ios_release.yml`, `ios_patch.yml`, `android_release.yml`, `android_patch.yml`
- Add actions `setup-flutter`, `setup-xcode`, `setup-shorebird`, `setup-android`, `setup-ios-signing`, `bootstrap`, `cleanup`
- Add runner hooks: one-job-at-a-time machine lock, disk check, build output and secret cleanup
- Add `ci-janitor` with nightly LaunchAgent
- Add macOS `provision.sh` and `register-runner.sh`
- Add `self_test.yml`: shellcheck, actionlint, hook smoke test on Ubuntu and macOS
