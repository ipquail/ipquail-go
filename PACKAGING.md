# Release image packaging

The release workflow builds the standalone Go binaries once with GoReleaser.
Its image job downloads the AMD64 archive from Gitea, checks the release
metadata and exact tag target, verifies the archive SHA-256 and embedded VCS
revision, and stages `ipquail-go` in `container-binary/`. The Dockerfile's
`release-image` target copies that executable into the Distroless runtime.
Before pushing, the workflow compares the executable in the image byte for
byte with the staged archive binary and runs the hardened container smoke test.

Routine CI and local `docker build` use the default `source-image` target,
which compiles the checked-out source. The release target skips that compiler
stage. Both targets retain the same runtime: UID/GID `65532:65532`, port 3000,
the built-in health check, and the Distroless static base pinned by digest.

## Recovering a failed image publication

Use this when GoReleaser has published the Gitea release but the image job did
not finish. The commands rebuild and test an image from the published archive;
they do not rebuild or change the standalone release. Run them from a checkout
with the Gitea release tag and `gitea` remote configured:

```sh
TAG=v1.2.3
git fetch --tags gitea
git fetch gitea main
COMMIT="$(git rev-parse "refs/tags/$TAG^{commit}")"
test -n "$COMMIT"

GITEA_API=https://gitea.example/api/v1 \
GITEA_REPO=owner/ipquail-go \
TAG="$TAG" COMMIT="$COMMIT" \
  scripts/fetch-release-binary.sh

DOCKER_BUILDKIT=1 docker buildx build --load --platform linux/amd64 \
  --target release-image \
  --build-arg "VERSION=$TAG" \
  --build-arg "REVISION=$COMMIT" \
  --build-arg "CREATED=$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --tag ipquail-go:release .

scripts/verify-container-binary.sh ipquail-go:release container-binary/ipquail-go
scripts/container-smoke.sh ipquail-go:release
```

Set `GITEA_TOKEN` in the environment when the Gitea release is private. The
fetch script verifies the named tag through the Gitea API, including annotated
tag dereferencing, and requires the resolved commit to match `COMMIT`. It also
checks the exact GoReleaser archive name, its single matching checksum, and the
binary's embedded VCS revision before staging the executable.

After local verification, push the full version tag to both registries using
the credentials and image names from `.gitea/workflows/release.yml`. Apply
`X.Y`, `X`, and `latest` only when the release is the highest stable version
in the corresponding minor, major, and overall lines. Prereleases receive only
their full version tag. See [DOCKER.md](DOCKER.md#publishing) for the complete
tag and registry rules. `make release-binary-check` exercises the archive,
checksum, and commit checks offline without publishing anything.
