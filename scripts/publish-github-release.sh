#!/usr/bin/env bash
# Copies a published Gitea release, unchanged, to GitHub. Used by the github-release
# job in .gitea/workflows/release.yml and by an operator to finish an interrupted
# publication (see .gitea/GITEA.md).
#
# It downloads the Gitea assets and verifies them against checksums.txt, uploads
# them to a draft GitHub release, downloads what GitHub holds and compares names
# and SHA-256, and only then publishes the draft. A published release is only
# verified, never modified. Every API response is checked: a failed request or a
# malformed record stops the script before anything is uploaded or published.
#
#   TAG=vX.Y.Z COMMIT=<tagged commit sha> GITEA_API=https://host/api/v1 \
#   GITEA_REPO=owner/repo scripts/publish-github-release.sh
#
# Needs gh (authenticated: GH_TOKEN or `gh auth login`), curl, jq, sha256sum.
# GITEA_TOKEN is optional for a public Gitea repository. GITHUB_MIRROR_REPO
# defaults to ipquail/ipquail-go.
set -euo pipefail
# Make command substitutions fail like the commands inside them.
shopt -s inherit_errexit

for tool in gh curl jq sha256sum diff sort mktemp; do
  command -v "$tool" > /dev/null || { echo "Required tool not found: $tool" >&2; exit 1; }
done

: "${TAG:?TAG is not set}" "${COMMIT:?tagged commit was not resolved}"
: "${GITEA_API:?GITEA_API is not set}" "${GITEA_REPO:?GITEA_REPO is not set}"
repo="${GITHUB_MIRROR_REPO:-ipquail/ipquail-go}"
api="repos/$repo"
# The values below are interpolated into API paths and jq programs.
[[ "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || { echo "Invalid TAG: $TAG" >&2; exit 1; }
[[ "$COMMIT" =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid COMMIT: $COMMIT" >&2; exit 1; }

# gh api that fails, without using the body, on any HTTP error. gh prints the
# error body on stdout, so a caller must never parse the output of a failed call.
gh_api() {
  local out
  if ! out="$(gh api "$@")"; then
    echo "GitHub API request failed: gh api $*" >&2
    printf '%.300s\n' "$out" >&2
    return 1
  fi
  printf '%s' "$out"
}

# Prints the commit the GitHub tag points to (lightweight or annotated, however
# nested), or nothing if the tag does not exist. Never changes tags.
github_tag_commit() {
  local out type sha
  if ! out="$(gh api "$api/git/ref/tags/$TAG" --jq '.object.type + " " + .object.sha' 2>&1)"; then
    case "$out" in *"HTTP 404"*) return 0 ;; esac
    echo "$out" >&2
    return 1
  fi
  while :; do
    read -r type sha <<< "$out"
    [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || { echo "Unexpected tag record: ${out:0:100}" >&2; return 1; }
    case "$type" in
      commit) echo "$sha"; return 0 ;;
      tag) out="$(gh_api "$api/git/tags/$sha" --jq '.object.type + " " + .object.sha')" || return 1 ;;
      *) echo "Unexpected tag object type: $type" >&2; return 1 ;;
    esac
  done
}
# $1 = require: the tag must already exist on GitHub.
check_tag() {
  local got
  got="$(github_tag_commit)" || return 1
  if [ -z "$got" ]; then
    [ "${1:-}" != require ] || { echo "GitHub tag $TAG does not exist" >&2; return 1; }
  elif [ "$got" != "$COMMIT" ]; then
    echo "GitHub tag $TAG points to $got, but the Gitea release is for $COMMIT; refusing to continue" >&2
    return 1
  fi
}

# Prints "id draft" for each GitHub release (drafts included) of this tag.
find_release() {
  local out line
  out="$(gh_api --paginate "$api/releases?per_page=100" \
    --jq ".[] | select(.tag_name == \"$TAG\") | \"\(.id) \(.draft)\"")" || return 1
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    [[ "$line" =~ ^[0-9]+\ (true|false)$ ]] || { echo "Unexpected release record: ${line:0:100}" >&2; return 1; }
    echo "$line"
  done <<< "$out"
}

# Downloads every asset GitHub holds for release $1 and compares names and
# SHA-256 with the verified Gitea assets.
verify_assets() {
  local list line id name
  [[ "$1" =~ ^[0-9]+$ ]] || { echo "Invalid release id: $1" >&2; return 1; }
  list="$(gh_api "$api/releases/$1" --jq '.assets[] | "\(.id)\t\(.name)"')" || return 1
  [ -n "$list" ] || { echo "GitHub release has no assets; expected the Gitea release assets" >&2; return 1; }
  rm -rf "$work/github" && mkdir "$work/github"
  while IFS=$'\t' read -r id name; do
    [ -n "$id$name" ] || continue
    [[ "$id" =~ ^[0-9]+$ && "$name" =~ ^[0-9A-Za-z][0-9A-Za-z._-]*$ ]] \
      || { echo "Unexpected asset record: ${id:0:40} ${name:0:80}" >&2; return 1; }
    # Straight to the file: command substitution would alter binary content.
    gh api -H 'Accept: application/octet-stream' "$api/releases/assets/$id" > "$work/github/$name" \
      || { echo "GitHub asset download failed: $name ($id)" >&2; return 1; }
  done <<< "$list"
  (cd "$work/github" && sha256sum -- * | sort -k2) > "$work/github.sha256" || return 1
  diff "$work/expected.sha256" "$work/github.sha256" >&2 \
    || { echo "GitHub release assets differ from the Gitea release" >&2; return 1; }
}

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

auth=()
[ -z "${GITEA_TOKEN:-}" ] || auth=(--header "Authorization: token $GITEA_TOKEN")
curl --fail --silent --show-error --location "${auth[@]}" \
  "$GITEA_API/repos/$GITEA_REPO/releases/tags/$TAG" > "$work/release.json"
jq -e '(.assets | type == "array") and (.prerelease | type == "boolean") and (.draft == false)' \
  "$work/release.json" > /dev/null || { echo "Gitea release $TAG is missing, unpublished or malformed" >&2; exit 1; }
jq -r '.body // ""' "$work/release.json" > "$work/notes.md"
prerelease="$(jq -r '.prerelease' "$work/release.json")"

mkdir "$work/assets"
list="$(jq -r '.assets[] | [.name, .browser_download_url] | @tsv' "$work/release.json")"
while IFS=$'\t' read -r name url; do
  [ -n "$name" ] || continue
  [[ "$name" =~ ^[0-9A-Za-z][0-9A-Za-z._-]*$ && -n "$url" ]] || { echo "Unexpected Gitea asset: ${name:0:80}" >&2; exit 1; }
  curl --fail --silent --show-error --location "${auth[@]}" --output "$work/assets/$name" "$url"
done <<< "$list"
(cd "$work/assets" && test -s checksums.txt && sha256sum --check checksums.txt)
(cd "$work/assets" && sha256sum -- * | sort -k2) > "$work/expected.sha256"

check_tag
found="$(find_release)"
[ "$(printf '%s' "$found" | grep -c .)" -le 1 ] || { echo "Multiple GitHub releases exist for $TAG" >&2; exit 1; }
if [ -z "$found" ]; then
  # The id comes from the create response; the releases list can lag behind a
  # release that was just created, so it is not queried again.
  found="$(gh_api -X POST "$api/releases" -f tag_name="$TAG" -f target_commitish="$COMMIT" \
    -f name="$TAG" -F body=@"$work/notes.md" -F draft=true -F prerelease="$prerelease" \
    --jq '"\(.id) \(.draft)"')"
  [[ "$found" =~ ^[0-9]+\ true$ ]] || { echo "Unexpected create response: ${found:0:100}" >&2; exit 1; }
fi
read -r id draft <<< "$found"

if [ "$draft" = true ]; then
  gh release upload "$TAG" "$work"/assets/* --repo "$repo" --clobber
  verify_assets "$id"
  check_tag   # publishing creates the tag at $COMMIT unless it now exists
  published="$(gh_api -X PATCH "$api/releases/$id" -F draft=false --jq '.draft')"
  [ "$published" = false ] || { echo "GitHub release $TAG was not published" >&2; exit 1; }
  check_tag require
  echo "Published GitHub release $TAG at $COMMIT"
else
  check_tag require
  verify_assets "$id" || { echo "Delete the GitHub release (not the tag) and re-run this job." >&2; exit 1; }
  echo "GitHub release $TAG is already published and matches the Gitea release"
fi
