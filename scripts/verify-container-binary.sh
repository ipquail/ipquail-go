#!/usr/bin/env bash
# Confirms the container carries exactly the executable staged from GoReleaser.
set -euo pipefail

image="${1:?usage: verify-container-binary.sh IMAGE RELEASE_BINARY}"
release_binary="${2:?usage: verify-container-binary.sh IMAGE RELEASE_BINARY}"
command -v docker >/dev/null || { echo "Required tool not found: docker" >&2; exit 1; }
command -v sha256sum >/dev/null || { echo "Required tool not found: sha256sum" >&2; exit 1; }
test -s "$release_binary" || { echo "Release binary not found: $release_binary" >&2; exit 1; }

work="$(mktemp -d)"
container=""
cleanup() {
  [ -z "$container" ] || docker rm -f "$container" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

container="$(docker create "$image")"
docker cp "$container:/usr/local/bin/ipquail-go" "$work/ipquail-go"
docker rm "$container" >/dev/null
container=""

release_sha="$(sha256sum "$release_binary" | cut -d ' ' -f1)"
image_sha="$(sha256sum "$work/ipquail-go" | cut -d ' ' -f1)"
printf 'GoReleaser archive binary: %s\nContainer executable:        %s\n' "$release_sha" "$image_sha"
[ "$release_sha" = "$image_sha" ] || { echo "Container executable differs from GoReleaser binary" >&2; exit 1; }
echo "Executable SHA256 matches"
