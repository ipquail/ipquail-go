#!/usr/bin/env bash
# Offline regression tests for release archive, checksum and commit identity.
set -euo pipefail

for tool in awk grep jq mktemp sha256sum tar; do
  command -v "$tool" >/dev/null || { echo "Required tool not found: $tool" >&2; exit 1; }
done

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$here/fetch-release-binary.sh"
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
mkdir "$root/bin"
cat > "$root/bin/curl" <<'STUB'
#!/usr/bin/env bash
out=""; url=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --output) out="$2"; shift ;;
    --header) shift ;;
    -*) ;;
    *) url="$1" ;;
  esac
  shift
done
case "$url" in
  */releases/tags/*) cat "$FIX_RELEASE" ;;
  */git/refs/tags/*) cat "$FIX_TAG_REF" ;;
  */git/tags/*) cat "$FIX_TAG_OBJECT" ;;
  */checksums.txt) cp "$FIX_CHECKSUMS" "$out" ;;
  */ipquail-go_1.5.1*_linux_amd64.tar.gz) cp "$FIX_ARCHIVE" "$out" ;;
  *) echo "unexpected stub URL: $url" >&2; exit 99 ;;
esac
STUB
chmod +x "$root/bin/curl"

commit="$(printf 'a%.0s' {1..40})"
wrong_commit="$(printf 'b%.0s' {1..40})"
archive_name=""
fixture_tag=""
failures=0
n=0

prepare() {
  fixture_tag="${1:-v1.5.1-rc.3}"
  archive_name="ipquail-go_${fixture_tag#v}_linux_amd64.tar.gz"
  n=$((n + 1))
  case_dir="$root/case-$n"
  mkdir -p "$case_dir/source"
  printf 'fixture executable vcs.revision=%s\n' "$commit" > "$case_dir/source/ipquail-go"
  tar -czf "$case_dir/archive.tar.gz" -C "$case_dir/source" ipquail-go
  (cd "$case_dir" && sha256sum archive.tar.gz | sed "s/archive.tar.gz/$archive_name/" > checksums.txt)
  jq -n --arg tag "$fixture_tag" --arg commit "$commit" --arg archive "$archive_name" \
    '{draft:false,tag_name:$tag,target_commitish:$commit,assets:[{name:"checksums.txt",browser_download_url:"http://stub/checksums.txt"},{name:$archive,browser_download_url:("http://stub/"+$archive)}]}' > "$case_dir/release.json"
  jq -n --arg tag "$fixture_tag" --arg commit "$commit" \
    '{ref:("refs/tags/"+$tag),url:"http://stub/tag-ref",object:{type:"commit",sha:$commit,url:"http://stub/commit"}} | [.]' > "$case_dir/tag-ref.json"
  jq -n --arg tag "$fixture_tag" --arg commit "$commit" \
    '{tag:$tag,object:{type:"commit",sha:$commit,url:"http://stub/commit"}}' > "$case_dir/tag-object.json"
  FIX_RELEASE="$case_dir/release.json"
  FIX_TAG_REF="$case_dir/tag-ref.json"
  FIX_TAG_OBJECT="$case_dir/tag-object.json"
  FIX_CHECKSUMS="$case_dir/checksums.txt"
  FIX_ARCHIVE="$case_dir/archive.tar.gz"
}

run_case() {
  desc="$1"; want="$2"; expect_binary="$3"
  out="$case_dir/out"
  code=0
  env PATH="$root/bin:$PATH" FIX_RELEASE="$FIX_RELEASE" FIX_TAG_REF="$FIX_TAG_REF" FIX_TAG_OBJECT="$FIX_TAG_OBJECT" FIX_CHECKSUMS="$FIX_CHECKSUMS" FIX_ARCHIVE="$FIX_ARCHIVE" \
    TAG="$fixture_tag" COMMIT="$commit" GITEA_API=http://stub GITEA_REPO=ipquail-go/ipquail-go \
    "$script" "$out" >"$case_dir/stdout" 2>"$case_dir/stderr" || code=$?
  ok=1
  if [ "$want" = success ]; then [ "$code" -eq 0 ] || ok=0; else [ "$code" -ne 0 ] || ok=0; fi
  if [ "$expect_binary" = yes ]; then [ -s "$out/ipquail-go" ] || ok=0; else [ ! -e "$out/ipquail-go" ] || ok=0; fi
  printf '%s   %s (exit %s)\n' "$([ "$ok" -eq 1 ] && echo ok || echo FAIL)" "$desc" "$code"
  if [ "$ok" -ne 1 ]; then failures=$((failures + 1)); cat "$case_dir/stderr" >&2; fi
}

prepare; run_case 'valid release identity and checksum' success yes
prepare; jq --arg sha "$wrong_commit" '.[0].object={type:"tag",sha:$sha,url:"http://stub/tag-object"}' "$FIX_TAG_REF" > "$FIX_TAG_REF.tmp"; mv "$FIX_TAG_REF.tmp" "$FIX_TAG_REF"; run_case 'annotated tag resolves to expected commit' success yes
prepare; jq '.[0] as $ref | . + [$ref]' "$FIX_TAG_REF" > "$FIX_TAG_REF.tmp"; mv "$FIX_TAG_REF.tmp" "$FIX_TAG_REF"; run_case 'duplicate Gitea tag refs rejected' failure no
prepare v1.5.1
jq -n --arg stable "$commit" --arg rc "$wrong_commit" \
  '[{ref:"refs/tags/v1.5.1-rc.4",object:{type:"commit",sha:$rc}},{ref:"refs/tags/v1.5.1",object:{type:"commit",sha:$stable}}]' \
  > "$FIX_TAG_REF.tmp"
mv "$FIX_TAG_REF.tmp" "$FIX_TAG_REF"
run_case 'stable ref selected among stable and RC refs' success yes
prepare; jq --arg commit "$wrong_commit" '.target_commitish=$commit' "$FIX_RELEASE" > "$FIX_RELEASE.tmp"; mv "$FIX_RELEASE.tmp" "$FIX_RELEASE"; run_case 'Gitea release commit mismatch' failure no
prepare; : > "$FIX_CHECKSUMS"; run_case 'missing archive checksum' failure no
prepare; cp "$FIX_CHECKSUMS" "$case_dir/checksum-line"; cat "$case_dir/checksum-line" >> "$FIX_CHECKSUMS"; run_case 'duplicate archive checksums' failure no
prepare; printf '%064d  %s\n' 0 "$archive_name" > "$FIX_CHECKSUMS"; run_case 'mismatched archive checksum' failure no
prepare; jq --arg commit "$wrong_commit" '.[0].object.sha=$commit' "$FIX_TAG_REF" > "$FIX_TAG_REF.tmp"; mv "$FIX_TAG_REF.tmp" "$FIX_TAG_REF"; run_case 'Gitea tag commit mismatch' failure no
prepare
printf 'fixture executable vcs.revision=%s\n' "$wrong_commit" > "$case_dir/source/ipquail-go"
tar -czf "$FIX_ARCHIVE" -C "$case_dir/source" ipquail-go
(cd "$(dirname "$FIX_CHECKSUMS")" && sha256sum "$(basename "$FIX_ARCHIVE")" | sed "s/$(basename "$FIX_ARCHIVE")/$archive_name/" > "$FIX_CHECKSUMS")
run_case 'embedded executable commit mismatch' failure no

[ "$failures" -eq 0 ] && echo 'release binary fetching: ok'
exit "$failures"
