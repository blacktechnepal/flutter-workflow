# flutter-workflow

Reusable GitHub Actions workflows and self-hosted runner tooling for Flutter apps that ship with Shorebird. It's built for two kinds of runner:

| Runner | Builds | Labels |
| --- | --- | --- |
| macOS | iOS, and Android when asked | `self-hosted`, `macOS`, `X64`/`ARM64` (automatic) + `ios`, `android` |
| Linux | Android (default) | `self-hosted`, `Linux`, `X64` (automatic) + `android` |

Two layers:

1. **`host/`: the machines.** One tool location (`/opt/ci`), runner hooks that run around **every** job (a one-job-at-a-time machine lock, a disk check, cleanup of build output and secrets), and a nightly `ci-janitor`. They apply to every repo on the machine, whether or not it uses the workflows below.
2. **`.github/workflows/` + `actions/`: what apps call.** Reusable workflows for Shorebird releases and patches on Android and iOS, and the composite actions they are built from. Apps opt in and pin a major tag (`@v1`).

The repo is public so that apps in any org can call it. It holds no secrets: every secret comes from the calling repo.

To set up a runner, see [Machine setup](#machine-setup).

## Workflows

| Workflow | Does |
| --- | --- |
| `ios_release.yml` | `shorebird release ios` → upload to App Store Connect → submit for review, held for a manual release |
| `ios_patch.yml` | `shorebird patch ios` |
| `android_release.yml` | `shorebird release android` → Google Play, plus a universal APK artifact |
| `android_patch.yml` | `shorebird patch android` |

Every workflow takes these inputs:

| Input | Default | |
| --- | --- | --- |
| `flavor` | `''` | `--flavor` (and the iOS scheme). Empty = an app without flavors |
| `entry-point` | `lib/main.dart` | `--target` |
| `working-directory` | `.` | where the app's `pubspec.yaml` is |
| `flutter-version` | `''` | empty = the app's `.fvmrc` |
| `melos` | `false` | `melos bootstrap` after `flutter pub get` |
| `pre-command` | `''` | shell, right after checkout: checks that should fail in seconds |
| `prepare-command` | `''` | shell, after dependencies: codegen, analysis, app checks |
| `workflow-ref` | `v1` | ref of this repo to take the actions from. **Keep it equal to the ref after `@` in `uses:`**, for example when testing a branch. |
| `runs-on` | see the machines table | JSON array of labels |
| `timeout-minutes` | 45–90 | |

Release workflows also take `shorebird` (default `true`). `false` builds with plain `flutter build appbundle` / `flutter build ipa` and never contacts the Shorebird server: use it for test builds that must not register a release.

They also take these secrets: `SHOREBIRD_TOKEN` (needed unless `shorebird` is `false`) and `DOT_ENV` (optional: the whole `.env` file, written before the build and deleted after it).

iOS workflows also take these inputs and secrets:

- **Inputs:**
  - `bundle-id` (matched exactly) and `extension-bundle-ids` (app extensions, if any)
  - `xcode-version` (installed on the Mac as `/Applications/Xcode-<version>.app`)
  - `xcode-project` (default `ios/Runner.xcodeproj`)
  - release only: `upload`, `submit-to-app-store`, `release-type` (`MANUAL`), `check-version`, `release-notes`, `shorebird`
  - patch only: `release-version`, `allow-asset-diffs`
- **Secrets:**
  - `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY_IDENTIFIER`, `APP_STORE_CONNECT_PRIVATE_KEY`: an App Store Connect API key with the App Manager role
  - `CERTIFICATE_PRIVATE_KEY`: the private key of the Apple Distribution certificate. With a new key, the first run creates a new certificate.

**Release notes.** `release-notes` is a glob, default `release_notes_*.txt` in `working-directory`. Each file is named `<anything>_<locale>.txt` (the Codemagic convention, e.g. `release_notes_en-US.txt`, `release_notes_ne-NP.txt`) and becomes that locale's "What's new" on Google Play and, when submitting for review, on the App Store. No matching file is not an error; an empty `release-notes` turns it off.

Android workflows also take these inputs and secrets:

- **Inputs:**
  - `package-name`
  - `runner`: `linux` or `macos`
  - release only: `upload`, `play-track` (`production`), `play-user-fraction`, `build-apk`, `release-notes`, `shorebird`
  - patch only: `release-version`, `track`
- **Secrets:**
  - `ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`
  - `PLAY_SERVICE_ACCOUNT_JSON` (release only)
- **What the app's `build.gradle(.kts)` must read:** `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEYSTORE_ALIAS` and `ANDROID_KEYSTORE_PRIVATE_KEY_PASSWORD` from the environment.

Secrets are passed one by one: `secrets: inherit` does not work across orgs.

### Example: iOS release

```yaml
name: iOS release
on:
  push:
    branches: [prod]
concurrency:
  group: ios-release
  cancel-in-progress: true
jobs:
  release:
    uses: <owner>/flutter-workflow/.github/workflows/ios_release.yml@v1
    with:
      flavor: prod
      entry-point: lib/main_prod.dart
      bundle-id: com.example.app
      xcode-version: '26.3'
      melos: true
      prepare-command: flutter gen-l10n && melos run codegen && melos run analyze
    secrets:
      SHOREBIRD_TOKEN: ${{ secrets.SHOREBIRD_TOKEN }}
      APP_STORE_CONNECT_ISSUER_ID: ${{ secrets.APP_STORE_CONNECT_ISSUER_ID }}
      APP_STORE_CONNECT_KEY_IDENTIFIER: ${{ secrets.APP_STORE_CONNECT_KEY_IDENTIFIER }}
      APP_STORE_CONNECT_PRIVATE_KEY: ${{ secrets.APP_STORE_CONNECT_PRIVATE_KEY }}
      CERTIFICATE_PRIVATE_KEY: ${{ secrets.CERTIFICATE_PRIVATE_KEY }}
      DOT_ENV: ${{ secrets.DOT_ENV }}
```

To test a branch of this repo, use `...ios_release.yml@my-branch` and pass `workflow-ref: my-branch`.

## Rules that keep this working

- **Never `runs-on: self-hosted` alone** in any app. Name the machine (`[self-hosted, linux]` or `[self-hosted, macos]`), or a job can land on the wrong one.
- **A patch builds on the same machine type and Xcode as its release.** A different toolchain can make an unchanged app look like a native change.
- **Pins live here, versions live in the app.** This repo pins the tools that must match across apps:
  - Shorebird CLI: `actions/setup-shorebird/setup-shorebird.sh`, kept equal to the Shorebird server in use and never ahead of it
  - codemagic-cli-tools and JDK: `host/macos/provision.sh`
  - Xcode versions installed: `host/macos/xcode-versions.txt`
  - bundletool: `scripts/android-build-apk.sh`
  - third-party actions: pinned by commit SHA

  Each app chooses its own Flutter version (`.fvmrc`) and Xcode version (input).
- **Host changes are not delivered by `@v1`.** After changing anything in `host/`, run `host/macos/provision.sh` on each Mac again.

## Versioning

Tags are semver (`v1.2.0`), and the major tag `v1` moves to the latest `v1.x`. A breaking input change becomes `v2`, and `v1` keeps working until every app has moved. Every change gets a line in `CHANGELOG.md`.

To release `v1.x.y`: merge to `master`, then run `git tag v1.x.y && git tag -f v1 && git push origin v1.x.y && git push -f origin v1`.

## Layout

```
.github/workflows/   reusable workflows + self_test.yml (GitHub-hosted runners only)
actions/             setup-flutter, setup-xcode, setup-shorebird, setup-android,
                     setup-ios-signing, bootstrap, cleanup
scripts/             step scripts the workflows run
host/lib/            ci-lib.sh: locks, disk helpers (bash 3.2 + BSD/GNU safe)
host/hooks/          job-started.sh, job-completed.sh
host/bin/            ci-janitor
host/macos/          provision.sh, register-runner.sh, xcode-versions.txt, janitor LaunchAgent
host/test/           smoke.sh: hooks and janitor against a temp dir
```

`host/test/smoke.sh` touches nothing outside a temp dir. Run it with `/bin/bash host/test/smoke.sh` on a machine before provisioning it.

## Machine setup

### macOS runner

The runner user has to be logged in at the screen, because code signing needs that session. Use automatic login, and keep FileVault off so the Mac can log in by itself after a reboot.

1. **With sudo, once.** Replace `<runner-user>` with the account the runner runs as.

   ```bash
   sudo mkdir -p /opt/ci && sudo chown <runner-user>:staff /opt/ci
   sudo pmset -a disksleep 0 sleep 0 autorestart 1
   sudo DEVELOPER_DIR=/Applications/Xcode-<v>.app/Contents/Developer xcodebuild -runFirstLaunch
   sudo DEVELOPER_DIR=/Applications/Xcode-<v>.app/Contents/Developer xcodebuild -license accept
   ```

2. **In System Settings:**
   - Users & Groups: automatically log in as the runner user.
   - Software Update: turn off automatic macOS and App Store updates.

3. **As the runner user:**

   ```bash
   git clone https://github.com/<owner>/flutter-workflow.git ~/flutter-workflow && cd ~/flutter-workflow
   /bin/bash host/test/smoke.sh       # hooks + janitor in a temp dir
   host/macos/provision.sh            # tools, /opt/ci, janitor; prints what is left to do by hand
   ```

4. **An org admin:**
   - Settings → Actions → Runner groups: turn **"Allow public repositories" off**, so this public repo can never run jobs on the machine directly.
   - Get a registration token: Settings → Actions → Runners → New runner, or `gh api -X POST orgs/<org>/actions/runners/registration-token -q .token`.

5. **Register the runner**, at the Mac, logged in as the runner user:

   ```bash
   host/macos/register-runner.sh --url https://github.com/<org> --token <token>
   ```

   Repeat for each org. All registrations share one machine lock (`CI_MAX_JOBS` in `/opt/ci/ci.conf`).

**Before you register:** change any `runs-on: self-hosted` in existing workflows to name its machine. Otherwise those jobs can land on the new runner.

### Operating it

| Task | How |
| --- | --- |
| What's running | `cat /opt/ci/locks/machine/slot-*/job` |
| Janitor | log in `/opt/ci/janitor.log`; preview with `/opt/ci/bin/ci-janitor --dry-run` |
| Restart a runner | `cd ~/actions-runner-<org> && ./svc.sh stop && ./svc.sh start` |
| Add an Xcode | install as `/Applications/Xcode-<v>.app`, list it in `host/macos/xcode-versions.txt`, re-run `provision.sh` |
| Update hooks/janitor | `git pull && host/macos/provision.sh` |

### Linux runner

Not scripted yet.

