#!/usr/bin/env bash
# Offline test of scripts/publish-github-release.sh with stub gh and curl commands.
# It covers a release list that lags behind a just-created draft, resuming an
# empty draft, published releases, failed API requests, malformed responses and a
# tag mismatch, and checks that nothing is uploaded or published after a failure.
#
#   scripts/test-github-release.sh
set -uo pipefail

# Fail at once if a tool is missing: without jq or sha256sum the script under test
# fails for the wrong reason, which would make every negative case look like a pass.
for tool in jq sha256sum diff sort awk cut sed grep tr cp mktemp; do
  command -v "$tool" > /dev/null || { echo "Required tool not found: $tool" >&2; exit 1; }
done

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$here/publish-github-release.sh"
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
mkdir "$root/bin"

# Stub gh. Mutating calls are logged to $S/log; behaviour is set by STUB_* variables.
cat > "$root/bin/gh" <<'STUB'
#!/usr/bin/env bash
args="$*"
fail() { printf '{\n  "message": "Not Found",\n  "documentation_url": "https://docs.github.com/rest",\n  "status": "404"\n}'; echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
case "$args" in
  "api repos/"*"/git/ref/tags/"*)
    [ "${STUB_TAG:-ok}" = missing ] && ! grep -q PATCH "$S/log" && { echo "gh: Not Found (HTTP 404)"; exit 1; }
    [ "${STUB_TAG:-ok}" = other ] && { echo "commit $(printf 'b%.0s' {1..40})"; exit 0; }
    echo "commit $COMMIT" ;;
  "api --paginate repos/"*"/releases?per_page=100"*)
    [ "${STUB_LIST:-empty}" = fail ] && fail
    case "${STUB_LIST:-empty}" in
      empty) ;;
      draft) echo "488 true" ;;
      published) echo "488 false" ;;
      garbage) echo "<html>Bad gateway</html>" ;;
    esac ;;
  "api -X POST "*)
    echo POST >> "$S/log"
    [ "${STUB_POST:-ok}" = garbage ] && { echo "Not Found"; exit 0; }
    echo "488 true" ;;
  "api -X PATCH "*) echo PATCH >> "$S/log"; echo false ;;
  "api -H Accept: application/octet-stream "*)
    id="${args##*/}"; name="$(awk -F'\t' -v i="$id" '$1 == i { print $2 }' "$S/gh-assets")"
    [ -n "$name" ] || fail
    cat "$S/gh-files/$name" ;;
  "api repos/"*"/releases/488 "*|"api repos/"*"/releases/488")
    [ "${STUB_GET:-ok}" = fail ] && fail
    cut -f1,2 "$S/gh-assets" ;;
  "api repos/"*"/releases/ "*) fail ;;
  "release upload "*)
    echo UPLOAD >> "$S/log"
    for f in "${@:4}"; do case "$f" in --*) break ;; esac
      n="$(basename "$f")"; cp "$f" "$S/gh-files/$n"; printf '%s\t%s\n' "$RANDOM$RANDOM" "$n" >> "$S/gh-assets"; done ;;
  *) echo "stub gh: unexpected call: $args" >&2; exit 99 ;;
esac
STUB

# Stub curl: the Gitea release record and asset downloads.
cat > "$root/bin/curl" <<'STUB'
#!/usr/bin/env bash
out=""; url=""
while [ $# -gt 0 ]; do case "$1" in --output) out="$2"; shift ;; --header) shift ;; -*) ;; *) url="$1" ;; esac; shift; done
case "$url" in
  */releases/tags/*)
    printf '{"draft":false,"prerelease":false,"body":"notes","assets":[{"name":"checksums.txt","browser_download_url":"http://stub/checksums.txt"},{"name":"app.tar.gz","browser_download_url":"http://stub/app.tar.gz"}]}' ;;
  *) cp "$S/gitea/$(basename "$url")" "$out" ;;
esac
STUB
chmod +x "$root/bin/gh" "$root/bin/curl"

failures=0
n=0
run() { # description, expected exit (0|fail), STUB_* assignments...; then assertions via check_log
  desc="$1"; want="$2"; shift 2
  n=$((n + 1)); export S="$root/s$n"
  mkdir -p "$S/gitea" "$S/gh-files"; : > "$S/log"; : > "$S/gh-assets"
  printf 'archive' > "$S/gitea/app.tar.gz"
  (cd "$S/gitea" && sha256sum app.tar.gz > checksums.txt)
  if [ "${GH_PUBLISHED:-}" = same ]; then cp "$S"/gitea/* "$S/gh-files/"; printf '1\tchecksums.txt\n2\tapp.tar.gz\n' > "$S/gh-assets"; fi
  if [ "${GH_PUBLISHED:-}" = differ ]; then printf 'x' > "$S/gh-files/app.tar.gz"; cp "$S/gitea/checksums.txt" "$S/gh-files/"; printf '1\tchecksums.txt\n2\tapp.tar.gz\n' > "$S/gh-assets"; fi
  export COMMIT; COMMIT="$(printf 'a%.0s' {1..40})"
  env PATH="$root/bin:$PATH" TAG=v1.6.1 COMMIT="$COMMIT" GITEA_API=http://stub GITEA_REPO=o/r \
    GITHUB_MIRROR_REPO=o/r "$@" "$script" > "$S/out" 2> "$S/err"
  code=$?
  ok=1
  if [ "$want" = 0 ]; then [ "$code" -eq 0 ] || ok=0; else [ "$code" -ne 0 ] || ok=0; fi
  grep -q "stub gh: unexpected" "$S/err" && ok=0
  calls="$(tr '\n' ' ' < "$S/log")"
  echo "$([ $ok = 1 ] && echo ok || echo FAIL)   $desc: exit $code, mutating calls: ${calls:-none}"
  [ $ok = 1 ] || { failures=$((failures + 1)); sed 's/^/       /' "$S/err" | head -5; }
}
expect_calls() { # run number, expected call sequence
  actual="$(tr '\n' ' ' < "$root/s$1/log")"
  [ "$actual" = "$2" ] || { echo "FAIL   run $1: mutating calls '$actual', want '$2'"; failures=$((failures + 1)); }
}

run "draft created, releases list lags behind it"  0 STUB_LIST=empty
expect_calls 1 "POST UPLOAD PATCH "
run "resume existing empty draft"                  0 STUB_LIST=draft
expect_calls 2 "UPLOAD PATCH "
GH_PUBLISHED=same run "published release matches, left untouched"  0 STUB_LIST=published
expect_calls 3 ""
GH_PUBLISHED=differ run "published release differs"  fail STUB_LIST=published
expect_calls 4 ""
run "release list request fails"                   fail STUB_LIST=fail
expect_calls 5 ""
run "release list is malformed"                    fail STUB_LIST=garbage
expect_calls 6 ""
run "create response is malformed"                 fail STUB_POST=garbage
expect_calls 7 "POST "
run "release fetch fails after upload"             fail STUB_LIST=draft STUB_GET=fail
expect_calls 8 "UPLOAD "
run "GitHub tag points at another commit"          fail STUB_TAG=other
expect_calls 9 ""
run "draft with no GitHub tag yet; publishing creates it"   0 STUB_LIST=draft STUB_TAG=missing
expect_calls 10 "UPLOAD PATCH "

[ "$failures" -eq 0 ] && echo "github release publication: ok"
exit "$failures"
