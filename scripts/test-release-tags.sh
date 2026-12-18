#!/usr/bin/env bash
# Offline test of release tag selection, using a throwaway git repository with an
# -rc.N tag and its final tag on one commit. It checks scripts/previous-stable-tag.sh
# (git only, fast, safe for routine CI). If goreleaser is installed and
# TEST_GORELEASER=1, it also checks that GORELEASER_CURRENT_TAG and
# GORELEASER_PREVIOUS_TAG select the intended tags (a local build, nothing published).
#
#   scripts/test-release-tags.sh
#   TEST_GORELEASER=1 scripts/test-release-tags.sh
#
# To reuse in another repository, copy both scripts; only the tag pattern and the
# GoReleaser flags are project-specific.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
prev="$here/previous-stable-tag.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
git init -q -b main
git config user.email test@example.invalid
git config user.name test
git config tag.gpgsign false
git config commit.gpgsign false

printf 'module x\n\ngo 1.21\n' > go.mod
mkdir cmd
printf 'package main\n\nfunc main() {}\n' > cmd/main.go
printf 'version: 2\nproject_name: x\nbuilds:\n  - main: ./cmd\n    goos: [linux]\n    goarch: [amd64]\nchangelog:\n  disable: true\n' > .goreleaser.yaml
git add -A
commit() { echo "// $1" >> cmd/main.go; git commit -qam "$1"; }
git commit -qm base
git tag -a v1.5.0 -m x
commit two; git tag -a v1.9.0 -m x
commit three; git tag -a v1.10.0-rc.1 -m x
commit four
git tag -a v1.10.0-rc.2 -m x   # rc and final tags share this commit
git tag -a v1.10.0 -m x

failures=0
expect() { # description, expected, actual
  if [ "$2" = "$3" ]; then echo "ok   $1: '$3'"; else echo "FAIL $1: want '$2', got '$3'"; failures=$((failures + 1)); fi
}

expect "stable skips its own rc, version-sorts 1.10 above 1.9" v1.9.0 "$("$prev" v1.10.0)"
expect "prerelease leaves previous to GoReleaser"              ""      "$("$prev" v1.10.0-rc.2)"
expect "first stable release has no previous"                  ""      "$("$prev" v1.5.0)"
expect "ignores later and unrelated tags"                      v1.5.0  "$("$prev" v1.9.0)"
git tag -a v1.10.1 -m x
expect "later stable tag does not become previous"             v1.9.0  "$("$prev" v1.10.0)"
git tag -d v1.10.1 >/dev/null

if [ "${TEST_GORELEASER:-}" = 1 ]; then
  command -v goreleaser >/dev/null || { echo "TEST_GORELEASER=1 but goreleaser is not installed" >&2; exit 1; }
  selected() { # current tag
    env GORELEASER_CURRENT_TAG="$1" GORELEASER_PREVIOUS_TAG="$("$prev" "$1")" \
      goreleaser release --clean --skip=publish,validate 2>&1 | sed -n 's/.*using tags *//p'
  }
  expect "goreleaser, stable tag"     "previous=v1.9.0 current=v1.10.0"        "$(selected v1.10.0)"
  expect "goreleaser, rc tag"         "previous=v1.10.0-rc.1 current=v1.10.0-rc.2" "$(selected v1.10.0-rc.2)"
  unbound="$(env -u GORELEASER_CURRENT_TAG goreleaser release --clean --skip=publish,validate 2>&1 | sed -n 's/.*using tags *//p')"
  echo "info unbound GoReleaser selected: $unbound"
fi

[ "$failures" -eq 0 ] && echo "release tag selection: ok"
exit "$failures"
