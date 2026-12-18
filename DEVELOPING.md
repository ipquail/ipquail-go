# Developing

## Requirements

- Go 1.27.5 or newer
- Node.js 24.x and npm, if rebuilding the static website assets
- `nvm` by default for the Makefile's frontend targets (`NVM_DIR` can be overridden)

## Build and run

The Makefile builds frontend dependencies/assets before compiling the backend:

```sh
make build
make run
```

To build only the Go backend, without rebuilding frontend assets:

```sh
go build -o bin/ipquail ./ipquail
go run ./ipquail
```

The frontend dependencies are pinned in `package-lock.json`. Install and build
them directly with:

```sh
npm ci
npm run build
```

## Checks

```sh
make test
make race
make fmt
make vet
make verify
make web-check
make govulncheck
```

`make verify` checks Go formatting and `go mod tidy -diff`. `make race` runs the
tests with the race detector. `make web-check` rebuilds the web assets and fails if
`ipquail/public/index.html` no longer matches the installed Bootstrap/jQuery
versions (commit the rebuilt file with any npm dependency update). `make govulncheck` runs the pinned govulncheck
(`GOVULNCHECK_VERSION` in the Makefile) with `go run`; it is not a module
dependency and needs network access. Run `make clean` to remove generated
binary and frontend dependency assets.

## Container, release and CI checks

```sh
make docker                          # linux/amd64 image ipquail-go:local
scripts/container-smoke.sh ipquail-go:local
make release-check                   # goreleaser check
make snapshot                        # local GoReleaser build into dist/; publishes nothing
make release-tags-check              # offline release tag selection test
make release-binary-check            # offline GoReleaser archive verification regression tests
make github-release-check             # offline test of the GitHub publication script
```

`scripts/container-smoke.sh` is the hardened-container test CI runs: non-root
user, dropped capabilities, read-only root filesystem, health, IPv4/IPv6
requests, Docker healthcheck and restart. The snapshot and release checks need
[GoReleaser](https://goreleaser.com/) v2 (CI pins the exact version).

## Versioning

`internal/version` holds `Version`, `Commit` and `Date`, set with `-ldflags -X`
by the Makefile, `.goreleaser.yaml` and the Dockerfile build arguments
(`VERSION`, `REVISION`, `CREATED`). Without them it falls back to
`debug.ReadBuildInfo`, then `dev`/`unknown`. Check a build with
`ipquail-go --version`.

## CI and releases

Gitea Actions is authoritative; see [.gitea/GITEA.md](.gitea/GITEA.md). CI
(`.gitea/workflows/ci.yml`) runs on every push and pull request. Pushing a
`vX.Y.Z[-prerelease]` tag from `main` runs `.gitea/workflows/release.yml`.
The workflow pins GoReleaser to the triggering tag, so a final tag may share a
commit with its `-rc.N` tag. The workflow file used is the one in the tagged
commit; fixes apply only to tags cut after them.
GitHub is a mirror and distribution endpoint only; it has no workflows.
Dependency updates come from Renovate (`renovate.json`).

## Project notes

- The HTTP backend is in `ipquail/`; static website files are in `ipquail/public/`.
- The backend uses Go's standard library and has no third-party Go dependencies.
- `deploy/` contains sample host web server configs and a production Compose setup.
- `DOCKER.md` documents the container build and release image behavior.
- `AGENTS.md` summarizes the repository conventions for automated agents.
