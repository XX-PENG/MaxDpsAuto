#!/usr/bin/env bash
# Package the addon and publish a GitHub Release that WowUp's GitHub provider accepts.
set -euo pipefail

NAME="MaxDpsAuto"
FLAVOR="forever"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="$ROOT/dist"

VERSION="${1:-}"
NOTES="${2:-"v${VERSION}"}"

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)*$ ]]; then
  echo "usage: $0 <version> [notes]   e.g. $0 1.2.0 'fix combat-lock debounce'" >&2
  exit 2
fi

REPO="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
TOC="$ROOT/$NAME.toc"
[[ -f "$TOC" ]] || { echo "missing $TOC" >&2; exit 1; }

toc_version="$(sed -n 's/^## Version:[[:space:]]*//p' "$TOC" | head -1)"
if [[ "$toc_version" != "$VERSION" ]]; then
  echo "MaxDpsAuto.toc says '## Version: $toc_version', releasing as $VERSION." >&2
  echo "Bump the toc first so the in-game version matches the release." >&2
  exit 1
fi

if [[ "${SKIP_GIT_CHECK:-0}" != "1" ]]; then
  cd "$ROOT"
  [[ -z "$(git status --porcelain)" ]] || { echo "working tree dirty; commit first" >&2; exit 1; }
  [[ -z "$(git log "origin/main..HEAD" --oneline)" ]] || { echo "unpushed commits; push first (the tag points at origin/main)" >&2; exit 1; }
fi

# WowUp installs the release asset verbatim: the module folder must sit at the zip
# root, named after the repo, with <name>.toc inside it. A GitHub zipball wrapper
# (<repo>-<ref>/...) installs a nested folder that WoW never loads.
PKG="$OUT/pkg"
STAGE="$PKG/$NAME"
rm -rf "$OUT"
mkdir -p "$STAGE"

cd "$ROOT"
git ls-files | { grep -vE '^(\.gitignore|make-release\.sh|tests/|\.github/)' || true; } | while IFS= read -r f; do
  mkdir -p "$STAGE/$(dirname "$f")"
  cp "$f" "$STAGE/$f"
done

ASSET="${NAME}-v${VERSION}-${FLAVOR}.zip"
(
  cd "$PKG"
  find "$STAGE" -name '.DS_Store' -delete
  zip -X -q -r "$OUT/$ASSET" "$NAME"
)

echo "built $OUT/$ASSET"
unzip -l "$OUT/$ASSET"

gh release create "v${VERSION}" "$OUT/$ASSET" \
  --repo "$REPO" \
  --title "v${VERSION}" \
  --notes "$NOTES" \
  --target main

gh release view "v${VERSION}" --json tagName,assets --jq '.tagName, (.assets[].name)'
echo "In WowUp: 获取插件 → Install from URL → https://github.com/$REPO"
