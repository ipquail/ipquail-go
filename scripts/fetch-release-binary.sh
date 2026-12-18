#!/usr/bin/env bash
# Downloads and verifies the GoReleaser AMD64 archive and its release identity,
# then stages its binary for the runtime-only release image build.
set -euo pipefail

for tool in curl grep jq sha256sum tar; do
  command -v "$tool" >/dev/null || { echo "Required tool not found: $tool" >&2; exit 1; }
done

: "${TAG:?TAG is not set}" "${COMMIT:?COMMIT is not set}" "${GITEA_API:?GITEA_API is not set}" "${GITEA_REPO:?GITEA_REPO is not set}"
[[ "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || { echo "Invalid TAG: $TAG" >&2; exit 1; }
[[ "$COMMIT" =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid COMMIT: $COMMIT" >&2; exit 1; }

version="${TAG#v}"
archive="ipquail-go_${version}_linux_amd64.tar.gz"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
auth=()
[ -z "${GITEA_TOKEN:-}" ] || auth=(--header "Authorization: token $GITEA_TOKEN")

curl --fail --silent --show-error --location "${auth[@]}" \
  "$GITEA_API/repos/$GITEA_REPO/releases/tags/$TAG" > "$work/release.json"
jq -e --arg tag "$TAG" --arg commit "$COMMIT" \
  '(.draft == false) and (.tag_name == $tag) and (.target_commitish == $commit) and (.assets | type == "array")' \
  "$work/release.json" >/dev/null || { echo "Gitea release $TAG is missing, unpublished or malformed" >&2; exit 1; }

# Check both the release metadata's target commit and the actual tag ref,
# including dereferencing annotated tag objects.
curl --fail --silent --show-error --location "${auth[@]}" \
  "$GITEA_API/repos/$GITEA_REPO/git/refs/tags/$TAG" > "$work/tag-ref.json"
jq -ce --arg ref "refs/tags/$TAG" \
  'if type == "array" then [.[] | select(.ref == $ref)] else [] end
   | if length == 1 then .[0] else error("expected exactly one matching tag ref") end' \
  "$work/tag-ref.json" > "$work/matching-tag-ref.json" \
  || { echo "Gitea tag ref $TAG is missing or duplicated" >&2; exit 1; }
jq -e \
  '(.object.type == "tag" or .object.type == "commit") and (.object.sha | type == "string")' \
  "$work/matching-tag-ref.json" >/dev/null \
  || { echo "Gitea tag ref $TAG is missing, duplicated or malformed" >&2; exit 1; }
object_type="$(jq -er '.object.type' "$work/matching-tag-ref.json")"
object_sha="$(jq -er '.object.sha' "$work/matching-tag-ref.json")"
while [ "$object_type" = tag ]; do
  curl --fail --silent --show-error --location "${auth[@]}" \
    "$GITEA_API/repos/$GITEA_REPO/git/tags/$object_sha" > "$work/tag-object.json"
  object_type="$(jq -er '.object.type' "$work/tag-object.json")"
  object_sha="$(jq -er '.object.sha' "$work/tag-object.json")"
done
[ "$object_type" = commit ] && [ "$object_sha" = "$COMMIT" ] \
  || { echo "Gitea tag $TAG does not resolve to expected commit $COMMIT" >&2; exit 1; }

asset_url() {
  jq -er --arg name "$1" '[.assets[] | select(.name == $name) | .browser_download_url] | if length == 1 then .[0] else error("expected exactly one asset named \($name)") end' \
    "$work/release.json"
}
checksums_url="$(asset_url checksums.txt)"
archive_url="$(asset_url "$archive")"
curl --fail --silent --show-error --location "${auth[@]}" --output "$work/checksums.txt" "$checksums_url"
curl --fail --silent --show-error --location "${auth[@]}" --output "$work/$archive" "$archive_url"
checksum_line="$(awk -v name="$archive" '$2 == name { print; count++ } END { if (count != 1) exit 1 }' "$work/checksums.txt")" \
  || { echo "Expected exactly one checksum for $archive" >&2; exit 1; }
printf '%s\n' "$checksum_line" | (cd "$work" && sha256sum --check)

mkdir "$work/extracted"
tar -xzf "$work/$archive" --no-same-owner -C "$work/extracted" ipquail-go
binary="$work/extracted/ipquail-go"
test -s "$binary"
grep -aFq "vcs.revision=$COMMIT" "$binary" \
  || { echo "GoReleaser binary VCS revision does not match $COMMIT" >&2; exit 1; }

out="${1:-container-binary}"
mkdir -p "$out"
mv "$binary" "$out/ipquail-go"
echo "Staged GoReleaser binary $out/ipquail-go ($archive)"
