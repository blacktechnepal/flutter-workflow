#!/usr/bin/env bash
# Store "What's new" text from files named <anything>_<locale>.txt, the
# Codemagic convention (release_notes_en-US.txt, release_notes_ne-NP.txt).
# NOTES_PATTERN is a glob relative to the current directory.
#
#   release-notes.sh play DIR       copy each file to DIR/whatsnew-<locale>
#                                   (upload-google-play); outputs dir=DIR
#   release-notes.sh appstore FILE  write FILE as the JSON list that
#                                   `app-store-connect publish
#                                   --app-store-version-localizations` takes
#
# No matching file is not an error: the store keeps its notes empty.
set -euo pipefail

mode=${1:?play|appstore}
dest=${2:?destination}
pattern=${NOTES_PATTERN:-release_notes_*.txt}

files=''
count=0
# shellcheck disable=SC2086 # the pattern is a glob on purpose
for f in $pattern; do
  [ -f "$f" ] || continue
  files="$files$f
"
  count=$((count + 1))
done

if [ "$count" -eq 0 ]; then
  echo "No release notes match '$pattern'; the store's \"What's new\" stays empty."
  exit 0
fi

locale_of() {
  local name
  name=$(basename "$1" .txt)
  echo "${name##*_}"
}

case $mode in
  play)
    mkdir -p "$dest"
    printf '%s' "$files" | while IFS= read -r f; do
      cp "$f" "$dest/whatsnew-$(locale_of "$f")"
      echo "Play notes: $(locale_of "$f") ← $f"
    done
    if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "dir=$dest" >> "$GITHUB_OUTPUT"; fi
    ;;
  appstore)
    printf '%s' "$files" | python3 -c '
import json, os, sys
out = []
for path in sys.stdin.read().splitlines():
    locale = os.path.splitext(os.path.basename(path))[0].rsplit("_", 1)[-1]
    with open(path, encoding="utf-8") as f:
        out.append({"locale": locale, "whats_new": f.read().strip()})
    print(f"App Store notes: {locale} <- {path}", file=sys.stderr)
with open(sys.argv[1], "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False)
' "$dest"
    ;;
  *)
    echo "unknown mode: $mode" >&2
    exit 2
    ;;
esac
