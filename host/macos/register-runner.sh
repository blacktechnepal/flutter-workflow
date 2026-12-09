#!/usr/bin/env bash
# Registers one GitHub Actions runner on this Mac and starts it as a
# LaunchAgent of the current user (needs that user logged in at the
# screen: code signing uses its session).
#
#   host/macos/register-runner.sh --url https://github.com/<org> --token <token>
#       [--labels ios,android] [--name <host>-<org>] [--dir ~/actions-runner-<org>]
#
# The token comes from an org admin: org Settings → Actions → Runners →
# New runner, or `gh api -X POST orgs/<org>/actions/runners/registration-token`.
# It expires after an hour. One registration per org.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
url='' token='' labels=ios,android name='' dir='' version=''

while [ $# -gt 0 ]; do
  case $1 in
    --url) url=$2; shift 2 ;;
    --token) token=$2; shift 2 ;;
    --labels) labels=$2; shift 2 ;;
    --name) name=$2; shift 2 ;;
    --dir) dir=$2; shift 2 ;;
    --version) version=$2; shift 2 ;;
    *)
      echo "unknown argument: $1" >&2
      exit 2
      ;;
  esac
done
if [ -z "$url" ] || [ -z "$token" ]; then
  echo "usage: register-runner.sh --url https://github.com/<org> --token <token> [--labels ...] [--name ...] [--dir ...]" >&2
  exit 2
fi
[ "$(id -u)" -ne 0 ] || { echo "run as the runner user, not root" >&2; exit 1; }

org=$(basename "$url")
name=${name:-$(scutil --get LocalHostName 2>/dev/null || hostname -s)-$org}
dir=${dir:-$HOME/actions-runner-$org}

case $(uname -m) in
  x86_64) arch=osx-x64 ;;
  arm64) arch=osx-arm64 ;;
  *) echo "unsupported CPU: $(uname -m)" >&2; exit 1 ;;
esac

if [ ! -x "$dir/config.sh" ]; then
  if [ -z "$version" ]; then
    # The release page redirect, not the API: the API allows 60 anonymous
    # calls an hour per IP, which a shared office connection runs out of.
    version=$(curl -fsSI https://github.com/actions/runner/releases/latest |
      awk -F/ 'tolower($1) ~ /^location:/ { print $NF }' | tr -d '\r')
    [ -n "$version" ] || { echo "could not find the latest runner version; pass --version <x.y.z>" >&2; exit 1; }
  fi
  version=${version#v}
  echo "Downloading runner $version ($arch) into $dir"
  mkdir -p "$dir"
  curl -fsSL "https://github.com/actions/runner/releases/download/v$version/actions-runner-$arch-$version.tar.gz" |
    tar -xz -C "$dir"
fi

cd "$dir"
if [ -f .runner ]; then
  echo "$dir is already registered; remove it first with ./config.sh remove --token <token>" >&2
  exit 1
fi
# The runner saves PATH into .path at configure time; provision rewrites it.
./config.sh --unattended --replace \
  --url "$url" --token "$token" \
  --name "$name" --labels "$labels" --work _work

"$here/provision.sh" --runners-only
./svc.sh install
./svc.sh start
echo
echo "Runner '$name' is registered with labels self-hosted,macOS,X64,$labels and running."
echo "Check it under $url → Settings → Actions → Runners."
