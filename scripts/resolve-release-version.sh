#!/usr/bin/env bash
# Which Shorebird release a patch targets, as <name>+<build> exactly as
# pubspec writes it. REQUESTED_RELEASE: a version, or "pubspec"/empty for
# the version on the branch being built. Exports PATCH_RELEASE_VERSION.
set -euo pipefail
pubspec=$(awk '/^version:[[:space:]]/ { print $2; exit }' pubspec.yaml)
requested=${REQUESTED_RELEASE:-}
if [ -z "$requested" ] || [ "$requested" = pubspec ]; then
  requested=$pubspec
fi
echo "Patching release $requested (pubspec on this branch: $pubspec)"
echo "PATCH_RELEASE_VERSION=$requested" >> "$GITHUB_ENV"
