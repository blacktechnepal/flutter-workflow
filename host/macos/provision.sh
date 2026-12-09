#!/usr/bin/env bash
# Sets this Mac up as a CI machine. Safe to run again: after pulling a new
# version of this repo (to install updated hooks and ci-janitor), and after
# registering a runner (register-runner.sh runs it for you).
#
#   host/macos/provision.sh                 everything
#   host/macos/provision.sh --runners-only  only each runner's .env/.path
#
# Run it as the user the runners run as, not root. /opt/ci must already
# exist and belong to that user (README, Machine setup: needs sudo).
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
host=$(dirname "$here")
CI_ROOT=${CI_ROOT:-/opt/ci}

# Pins. Bump here, then re-run this script on every Mac.
# codemagic-cli-tools must support the system Python (/usr/bin/python3).
CODEMAGIC_CLI_TOOLS_VERSION=0.73.2
JDK_MAJOR=17

runners_only=
case ${1:-} in
  --runners-only) runners_only=1 ;;
  "") ;;
  *)
    echo "usage: provision.sh [--runners-only]" >&2
    exit 2
    ;;
esac

step() { printf '\n==> %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; todo="${todo}\n  - $*"; }
die() {
  echo "error: $*" >&2
  exit 1
}
todo=

[ "$(uname -s)" = Darwin ] || die "this script is for macOS"
[ "$(id -u)" -ne 0 ] || die "run as the runner user, not root"
if [ ! -d "$CI_ROOT" ] || [ ! -w "$CI_ROOT" ]; then
  die "$CI_ROOT must exist and be writable by $(whoami). Run once:
  sudo mkdir -p $CI_ROOT && sudo chown $(whoami):staff $CI_ROOT"
fi
export PATH="/usr/local/bin:/opt/homebrew/bin:$HOME/.local/bin:$PATH"

# The PATH every runner (and so every job) starts with. A LaunchAgent gets
# a bare PATH, so the runner's .path file is the only place this is set.
CI_PATH="$CI_ROOT/bin:$HOME/.local/bin:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

java_home() { /usr/libexec/java_home -v "$JDK_MAJOR" 2>/dev/null; }

set_env() { # FILE KEY VALUE: set KEY=VALUE in a dotenv file, keep other lines
  local file=$1 key=$2 value=$3
  touch "$file"
  grep -v "^$key=" "$file" > "$file.tmp" || true
  echo "$key=$value" >> "$file.tmp"
  mv "$file.tmp" "$file"
}

job_running() {
  local s
  for s in "$CI_ROOT"/locks/machine/slot-*; do
    [ -d "$s" ] && kill -0 "$(cat "$s/pid" 2>/dev/null)" 2>/dev/null && return 0
  done
  return 1
}

configure_runners() {
  local conf_dirs dir found='' jh
  jh=$(java_home || true)
  # shellcheck source=/dev/null
  conf_dirs=$(. "$CI_ROOT/ci.conf" 2>/dev/null && echo "${CI_RUNNER_DIRS:-}")
  [ -n "$conf_dirs" ] || conf_dirs="$HOME/actions-runner*"
  # shellcheck disable=SC2086 # globs on purpose
  for dir in $conf_dirs; do
    [ -f "$dir/.runner" ] || continue
    found=1
    echo "runner: $dir"
    set_env "$dir/.env" CI_ROOT "$CI_ROOT"
    set_env "$dir/.env" ACTIONS_RUNNER_HOOK_JOB_STARTED "$CI_ROOT/hooks/job-started.sh"
    set_env "$dir/.env" ACTIONS_RUNNER_HOOK_JOB_COMPLETED "$CI_ROOT/hooks/job-completed.sh"
    set_env "$dir/.env" RUNNER_TOOL_CACHE "$CI_ROOT/toolcache"
    set_env "$dir/.env" ANDROID_HOME "$CI_ROOT/android-sdk"
    set_env "$dir/.env" ANDROID_SDK_ROOT "$CI_ROOT/android-sdk"
    set_env "$dir/.env" GRADLE_USER_HOME "$CI_ROOT/gradle"
    set_env "$dir/.env" PUB_CACHE "$CI_ROOT/pub-cache"
    set_env "$dir/.env" CP_HOME_DIR "$CI_ROOT/cocoapods"
    set_env "$dir/.env" LANG en_US.UTF-8
    set_env "$dir/.env" LC_ALL en_US.UTF-8
    [ -n "$jh" ] && set_env "$dir/.env" JAVA_HOME "$jh"
    echo "$CI_PATH" > "$dir/.path"

    if [ -x "$dir/svc.sh" ] && (cd "$dir" && ./svc.sh status >/dev/null 2>&1); then
      if job_running; then
        warn "restart $dir after the running job: cd $dir && ./svc.sh stop && ./svc.sh start"
      else
        (cd "$dir" && ./svc.sh stop >/dev/null 2>&1 || true; ./svc.sh start >/dev/null)
        echo "  restarted"
      fi
    fi
  done
  [ -n "$found" ] || echo "no registered runner found yet ($conf_dirs); run register-runner.sh"
}

if [ -n "$runners_only" ]; then
  step "Runner environment"
  configure_runners
  exit 0
fi

# Homebrew only fills gaps (jq, CocoaPods, JDK). The CI tools themselves are
# installed without it: on Intel Macs with a recent macOS, Homebrew has no
# prebuilt packages and compiles from source, and a /usr/local owned by
# another account blocks it entirely.
step "Host tools"
brew_install() {
  command -v brew > /dev/null || die "$1 is missing and Homebrew is not available to install it"
  brew install "$@"
}
command -v jq > /dev/null || brew_install jq
command -v pod > /dev/null || brew_install cocoapods
java_home > /dev/null || brew_install --cask "temurin@$JDK_MAJOR"
JAVA_HOME=$(java_home) || die "JDK $JDK_MAJOR not found"
export JAVA_HOME
echo "jq: $(command -v jq) · pod: $(command -v pod) · JAVA_HOME=$JAVA_HOME"

step "Layout in $CI_ROOT"
for d in bin lib hooks flutter toolcache gradle pub-cache cocoapods locks/machine tools; do
  mkdir -p "$CI_ROOT/$d"
done
install -m 0644 "$host/lib/ci-lib.sh" "$CI_ROOT/lib/ci-lib.sh"
install -m 0755 "$host/hooks/job-started.sh" "$CI_ROOT/hooks/job-started.sh"
install -m 0755 "$host/hooks/job-completed.sh" "$CI_ROOT/hooks/job-completed.sh"
install -m 0755 "$host/bin/ci-janitor" "$CI_ROOT/bin/ci-janitor"
if [ ! -f "$CI_ROOT/ci.conf" ]; then
  cat > "$CI_ROOT/ci.conf" << EOF
# Read by the runner hooks and ci-janitor. Edit freely: provision.sh
# writes this file only when it is missing.
CI_MAX_JOBS=1
CI_MIN_FREE_GB=40
CI_HARD_MIN_FREE_GB=25
CI_RUNNER_DIRS="$HOME/actions-runner*"
EOF
  echo "wrote $CI_ROOT/ci.conf"
fi

step "codemagic-cli-tools $CODEMAGIC_CLI_TOOLS_VERSION (app-store-connect, keychain, xcode-project)"
# A private venv on the system Python; the commands are linked into
# $CI_ROOT/bin, which is on every runner's PATH.
venv="$CI_ROOT/venv"
if [ ! -x "$venv/bin/python" ]; then
  /usr/bin/python3 -m venv "$venv"
  "$venv/bin/python" -m pip install --quiet --upgrade pip
fi
current=$("$venv/bin/python" -m pip show codemagic-cli-tools 2> /dev/null | awk '/^Version:/ { print $2 }' || true)
if [ "$current" != "$CODEMAGIC_CLI_TOOLS_VERSION" ]; then
  # Prebuilt `cryptography` only: building it needs Rust and OpenSSL headers.
  "$venv/bin/python" -m pip install --quiet --only-binary=cryptography \
    "codemagic-cli-tools==$CODEMAGIC_CLI_TOOLS_VERSION"
fi
# Wrappers rather than symlinks: they silence the system Python's
# end-of-life warnings, which would otherwise fill every job log.
for tool in app-store-connect keychain xcode-project; do
  rm -f "$CI_ROOT/bin/$tool"
  printf '#!/bin/sh\nPYTHONWARNINGS=ignore exec "%s" "$@"\n' "$venv/bin/$tool" > "$CI_ROOT/bin/$tool"
  chmod 0755 "$CI_ROOT/bin/$tool"
done
"$CI_ROOT/bin/app-store-connect" --version

step "Android SDK in $CI_ROOT/android-sdk (CI's own; Gradle adds what each app needs)"
sdk="$CI_ROOT/android-sdk"
sdkmanager="$sdk/cmdline-tools/latest/bin/sdkmanager"
if [ ! -x "$sdkmanager" ]; then
  zip=$(curl -fsSL https://dl.google.com/android/repository/repository2-3.xml |
    grep -oE 'commandlinetools-mac-[0-9]+_latest\.zip' | sort -t- -k3 -n | tail -1)
  [ -n "$zip" ] || die "could not find the Android command-line tools download"
  tmp=$(mktemp -d)
  curl -fsSL -o "$tmp/tools.zip" "https://dl.google.com/android/repository/$zip"
  unzip -q "$tmp/tools.zip" -d "$tmp"
  mkdir -p "$sdk/cmdline-tools"
  rm -rf "$sdk/cmdline-tools/latest"
  mv "$tmp/cmdline-tools" "$sdk/cmdline-tools/latest"
  rm -rf "$tmp"
fi
set +o pipefail
yes | "$sdkmanager" --sdk_root="$sdk" --licenses > /dev/null
set -o pipefail
"$sdkmanager" --sdk_root="$sdk" "platform-tools" > /dev/null
echo "ok"

step "Xcode"
while IFS= read -r v; do
  case $v in '' | '#'*) continue ;; esac
  app=
  for candidate in "/Applications/Xcode-$v.app" "/Applications/Xcode_$v.app"; do
    [ -d "$candidate" ] && app=$candidate && break
  done
  if [ -z "$app" ]; then
    warn "Xcode $v is not installed as /Applications/Xcode-$v.app (README, Machine setup)"
    continue
  fi
  dev="$app/Contents/Developer"
  echo "Xcode $v: $(DEVELOPER_DIR=$dev xcodebuild -version | head -1)"
  DEVELOPER_DIR=$dev xcodebuild -checkFirstLaunchStatus > /dev/null 2>&1 ||
    warn "Xcode $v needs first launch: sudo DEVELOPER_DIR=$dev xcodebuild -runFirstLaunch"
  DEVELOPER_DIR=$dev xcodebuild -license check > /dev/null 2>&1 ||
    warn "Xcode $v license not accepted: sudo DEVELOPER_DIR=$dev xcodebuild -license accept"
done < "$here/xcode-versions.txt"

step "ci-janitor LaunchAgent (03:00 nightly)"
agent="$HOME/Library/LaunchAgents/flutter-workflow.ci-janitor.plist"
mkdir -p "$(dirname "$agent")"
sed -e "s|@CI_ROOT@|$CI_ROOT|g" -e "s|@CI_PATH@|$CI_PATH|g" \
  "$here/flutter-workflow.ci-janitor.plist" > "$agent"
launchctl bootout "gui/$(id -u)" "$agent" 2> /dev/null || true
if launchctl bootstrap "gui/$(id -u)" "$agent" 2> /dev/null; then
  echo "loaded $agent (log: $CI_ROOT/janitor.log)"
else
  warn "could not load $agent: is $(whoami) logged in at the screen? Re-run after login."
fi

step "Runner environment"
configure_runners

step "Machine settings (only checked; changing them needs sudo)"
if pmset -g | awk '$1 == "disksleep" && $2 != 0 { bad = 1 } END { exit !bad }'; then
  warn "disk sleep is on: sudo pmset -a disksleep 0"
fi
if pmset -g | awk '$1 == "autorestart" && $2 != 1 { bad = 1 } END { exit !bad }'; then
  warn "restart after power failure is off: sudo pmset -a autorestart 1"
fi
if ! sysadminctl -autologin status 2>&1 | grep -q "$(whoami)"; then
  warn "automatic login is off: System Settings → Users & Groups → Automatically log in as $(whoami)"
fi
if fdesetup status 2>/dev/null | grep -q "On"; then
  warn "FileVault is on: the Mac cannot log in by itself after a reboot"
fi

printf '\nDone.\n'
if [ -n "$todo" ]; then
  printf 'Still to do by hand:%b\n' "$todo"
fi
