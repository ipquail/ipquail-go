# AGENTS.md

Guidance for automated agents and new contributors. See `DEVELOPING.md`,
`DOCKER.md` and `.gitea/GITEA.md` for detail.

## Rules for agents

- Do not commit, push, tag, release or deploy without explicit operator
  authorization. Leave validated working-tree changes for review.
- Keep validation proportionate to the change; reuse the existing make targets
  and scripts instead of adding frameworks or one-off tests.
- Do not change remote repository settings, credentials or other repositories.

## Project

- Go HTTP backend in `ipquail/` (package `main`); standard library only, no
  `go.sum`. Build identity is in `internal/version`.
- Static website in `ipquail/public/`; Bootstrap and jQuery are vendored into it
  by `npm run build` (`scripts/deploy-web.mjs`, versions pinned in
  `package-lock.json`). The generated assets are gitignored. The container
  holds the backend only; nginx serves the website.
- `deploy/` has sample web server and Compose configs. `scripts/container-smoke.sh`
  is the hardened-container test.

## Build and test

```sh
npm ci && npm run build   # frontend assets (Node 24.x, see .nvmrc); needed by make build and releases
make web-check verify vet race   # web-check: index.html matches installed npm deps; gofmt, go mod tidy -diff, go vet, go test -race
make govulncheck          # pinned govulncheck via go run, network needed
make docker && scripts/container-smoke.sh ipquail-go:local
make release-check snapshot   # GoReleaser config check; local build, publishes nothing
```

`make build` writes `bin/ipquail` with version ldflags; check with
`bin/ipquail --version`. The Go version is declared in `go.mod` (the Dockerfile
builder tag and digest and the docs must match it).

## Repository authority

Gitea (`gitea` remote) is authoritative for source, CI, releases and packaging.
GitHub (`github` remote) is a passive code mirror and public distribution
endpoint with no workflows. Anything on GitHub Releases or GHCR is published by
the Gitea release workflow only. Never add GitHub Actions or Dependabot.

## CI and releases

- CI: `.gitea/workflows/ci.yml` on every push and pull request.
- Release: an operator pushes a `vX.Y.Z[-pre]` tag from `main`;
  `.gitea/workflows/release.yml` publishes the Gitea release, copies it to GitHub
  (SHA-256 verified, draft then publish, tag must match the Gitea commit, safe to re-run), and pushes the image
  to the Gitea registry and `ghcr.io/ipquail/ipquail-go`. Releases never write
  to a branch and need no branch-protection bypass. Required secrets and retry
  procedures are in `.gitea/GITEA.md`.
- npm dependency update PRs must include the regenerated
  `ipquail/public/index.html` (`npm ci && npm run build`); CI enforces it.
- Actions are pinned by full commit SHA with a version comment. GoReleaser and
  govulncheck are pinned to exact versions.

## Containers and packaging

- Service images are linux/amd64 only. The release workflow enforces it with
  `--platform linux/amd64`; the Dockerfile itself is not restricted.
- Base images are pinned by digest (Dockerfile builder, Distroless runtime,
  smoke-test curl image). Keep the Distroless static runtime, UID/GID 65532,
  port 3000 and healthcheck.
- Routine container builds compile checked-out source; release images consume
  the checksum- and commit-verified AMD64 binary from the GoReleaser archive.
- Image tags: `X.Y.Z` always; `X.Y`, `X` and `latest` only when that stable
  release is the highest in its minor line, major line or overall (prereleases:
  `X.Y.Z` only). Same names on both registries. Tags are mutable; a re-run
  replaces `X.Y.Z` with an equivalent but not byte-identical rebuild.
- Standalone binary: linux/amd64 `ipquail-go_<version>_linux_amd64.tar.gz` with
  `LICENSE.md`, `README.md`, `ipquail/public/**`, plus `checksums.txt`.
- Version, commit and date come from ldflags on `ipquail/internal/version`
  (GoReleaser, Makefile, Docker build args), falling back to build info.

## Dependencies

Renovate (`renovate.json`) manages Go, Dockerfile digests, Actions, npm, `.nvmrc`
and `# renovate:`-annotated tool versions. Update the Go version in `go.mod`,
the Dockerfile and docs together.
