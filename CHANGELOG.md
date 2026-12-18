# Changelog

## [Unreleased]

### Changed

- Gitea Actions is now the only CI and release system. GitHub workflows and
  Dependabot are removed; the GitHub release and GHCR image are published from
  the Gitea release workflow. Renovate configuration replaces Dependabot.
- Service images are published for Linux AMD64 only (no ARM64 image). Image
  names and tag formats are unchanged; `X.Y`, `X` and `latest` now only move forward.
- Require Go 1.27.5.
- The release workflow binds GoReleaser to the triggering tag
  (`GORELEASER_CURRENT_TAG`) and, for stable releases, to the previous stable
  tag (`GORELEASER_PREVIOUS_TAG`). A final tag on the same commit as its
  `-rc.N` tag no longer resolves to the release candidate.
- The GitHub release step is now `scripts/publish-github-release.sh`. It checks
  every GitHub API response (a failed request or malformed record stops it before
  anything is uploaded or published) and no longer depends on the releases list
  to find a draft it has just created.
- The release no longer commits web dependency reference updates to the default
  branch; CI now fails when `ipquail/public/index.html` is stale instead.

### Added

- `ipquail-go --version` reports version, commit, build date and Go toolchain.
  Release, container and Makefile builds now stamp this information.
- CI runs govulncheck (pinned) and the container smoke test is now
  `scripts/container-smoke.sh`.
- Release archives continue to ship with SHA-256 `checksums.txt`.

## [1.6.0] - 2026-12-12

### Security

- Build the production image on `scratch` with only the application binary,
  defaulting to UID/GID `65532:65532`. The application uses DNS for outbound
  lookups and makes no TLS connections, so the runtime image needs no CA bundle.
- Remove the shell and other command-line tools from the runtime image; shell
  access through `docker exec` is no longer available.
- Harden the main Compose example with a read-only root filesystem, all Linux
  capabilities dropped, and privilege escalation disabled.
- Add CI runtime coverage for non-root startup, health, HTTP requests, and
  IPv4/IPv6 listening with the hardened container settings.
- Validate HTTP response content and the running process UID in container CI.

### Compatibility

- Keep container port 3000, published image naming, and the existing
  multi-architecture release workflow unchanged.
- Document the runtime image change and loss of shell access in the upgrade
  notes; no data, port, or UID migration is required.
