#!/usr/bin/env bash
# Prints the highest stable vX.Y.Z tag that sorts below the given release tag,
# or nothing. Prints nothing for a prerelease tag (GoReleaser's default applies).
# Used as GORELEASER_PREVIOUS_TAG so a stable release's changelog starts at the
# previous stable release, not at a prerelease of the same version.
#
#   scripts/previous-stable-tag.sh vX.Y.Z
set -euo pipefail

tag="${1:?usage: previous-stable-tag.sh <tag>}"
[[ "$tag" != *-* ]] || exit 0

git tag --list 'v*' \
  | grep -E '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' \
  | { grep -vxF "$tag" || true; } \
  | { printf '%s\n' "$tag"; cat; } | sort -V \
  | awk -v t="$tag" '$0 == t { print prev; exit } { prev = $0 }'
