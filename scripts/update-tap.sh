#!/bin/bash
# After a release: point the Homebrew cask in BradZhone/homebrew-tap at it. Needs `gh` logged in.
#   scripts/update-tap.sh 0.10.0
set -euo pipefail
VERSION="${1:?usage: update-tap.sh VERSION}"
REPO=BradZhone/mopsy TAP=BradZhone/homebrew-tap FILE=Casks/mopsy.rb
asset=$(gh api "repos/$REPO/releases/tags/v$VERSION" --jq '.assets[] | select(.name|endswith(".zip.sha256")) | .id')
SHA=$(gh api -H "Accept: application/octet-stream" "repos/$REPO/releases/assets/$asset" | awk '{print $1}')
[ ${#SHA} -eq 64 ] || { echo "no checksum for v$VERSION" >&2; exit 1; }
current=$(gh api "repos/$TAP/contents/$FILE")
body=$(printf '%s' "$current" | python3 -c 'import sys,json,base64; print(base64.b64decode(json.load(sys.stdin)["content"]).decode())')
new=$(printf '%s\n' "$body" | sed -E "s/^  version \".*\"/  version \"$VERSION\"/; s/^  sha256 \".*\"/  sha256 \"$SHA\"/")
gh api -X PUT "repos/$TAP/contents/$FILE" -f message="mopsy $VERSION" -f content="$(printf '%s\n' "$new" | base64)" \
  -f sha="$(printf '%s' "$current" | python3 -c 'import sys,json; print(json.load(sys.stdin)["sha"])')" --jq .commit.sha
echo "cask now at $VERSION ($SHA)"
