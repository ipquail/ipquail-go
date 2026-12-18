# Docker

The repository includes a multi-stage production `Dockerfile` for the
ipquail-go API backend. The image does not contain a database, migrations,
configuration files, or persistent application data.

The website's static files are not included in the image. As in the nginx
configuration in the [README](README.md), nginx serves `ipquail/public`
directly and proxies `/ip`, `/ptr`, `/asn`, `/api/`, and `/metrics` to the Go
backend. The nginx examples restrict `/metrics` to loopback clients.

## Build the image

```sh
docker build -t ipquail-go .
```

The final image uses the digest-pinned Distroless static runtime and contains
the statically built `ipquail-go` binary and the runtime's CA trust store. It
runs as UID/GID `65532:65532`, declares container port 3000, and has no shell,
package manager, setuid program, or runtime privilege switch. The application
has no runtime filesystem writes, so no volumes or writable temporary paths
are required.

The image defaults to non-root execution. The Compose examples add
runtime controls: all capabilities dropped, privilege escalation disabled,
and a read-only root filesystem. The application needs no Linux capabilities.
The backend makes no outbound TLS connections: it uses standard DNS lookups
for ASN and reverse DNS data, and TLS terminates at the frontend proxy. The
CA bundle is included by Distroless for standard certificate verification if
outbound TLS support is added later.

## Run behind nginx

ipquail-go listens on port 3000 on the container's network interfaces. Publish
it only on the host loopback interface when nginx runs on the host:

```sh
docker run --name ipquail-go \
  -p 127.0.0.1:3000:3000 \
  --restart unless-stopped \
  -d ipquail-go
```

`-p 3000:3000` also works, but publishes the backend on every host interface by
default. Do not use that form on an Internet-facing host: the backend trusts
`X-Real-IP` from loopback and private-network peers, and Docker's forwarding
can make a direct client's peer appear to be the private bridge gateway.

The included `compose.yaml` provides the equivalent configuration and defaults
to the latest GHCR image:

```sh
docker compose pull
docker compose up -d
```

The examples preserve host port 3000 and bind it to IPv4 loopback. If you
publish another host port, keep the container side at 3000. Non-root
container execution has been verified; execution with a rootless Docker
daemon has not. IPv4 and IPv6 are supported by the application; whether both
families can be published depends on the host and Docker network's IPv6
configuration.

For manual runs, the Compose security settings can be applied as follows:

```sh
docker run --name ipquail-go \
  --user 65532:65532 \
  --cap-drop ALL \
  --security-opt no-new-privileges:true \
  --read-only \
  -p 127.0.0.1:3000:3000 \
  --restart unless-stopped \
  -d ipquail-go
```

Both Compose examples pass `ASN_DNS_ORIGIN_ZONE` and `ASN_DNS_ORIGIN6_ZONE`
to the backend. They default to Team Cymru; see
[ASN DNS configuration](INSTALL.md#asn-dns-configuration) for other services.

Pin a release in production by overriding the complete image reference:

```sh
IPQUAIL_IMAGE=ghcr.io/ipquail/ipquail-go:1.2.3 docker compose up -d
```

To exercise a locally built image with the same Compose configuration:

```sh
docker build -t ipquail-go:local .
IPQUAIL_IMAGE=ipquail-go:local docker compose up -d
```

## Health check

The image runs `ipquail-go --healthcheck` every 30 seconds. This built-in check
requests `http://127.0.0.1:3000/health` with a three-second timeout and exits
successfully only when the endpoint returns HTTP 200. The endpoint returns `ok`
when the HTTP process is responsive and does not perform DNS or other external
dependency checks. Compose inherits this image health check; inspect its current
state with:

```sh
docker compose ps
```

## Upgrading

This release keeps UID/GID `65532:65532` and container port 3000, so existing
deployments do not need ownership or port migrations. The runtime image uses
Distroless and has no shell or other command-line tools; `docker exec ... sh`
and shell-based debugging are unavailable. If a
deployment overrides `user`, ensure it can read and execute the binary and
does not rely on writing inside the image. The application requires no
writable path. The main Compose example now drops all capabilities; the
deployment example already did so.

`/health` is intended for Docker and host-local monitoring through the backend
port. The nginx examples in the README deliberately do not expose it through
the public virtual hosts.

`/metrics` exposes Prometheus-format HTTP request counts and durations. The
README nginx examples proxy it only for loopback clients; update that allowlist
if a scraper runs on a different host.

If nginx also runs in Docker, put both services on a dedicated private network,
proxy to `ipquail:3000`, and omit `ports` from the backend service. Keep
untrusted containers off that network.

The nginx proxy must continue to overwrite `X-Real-IP` with `$remote_addr`, as
shown in the README. The application is hostname-independent, so domains such
as `ipquail.com` or `ipaddr.ca` are selected through DNS, TLS, and nginx rather
than at image build time.

## Static website files

Deploy `ipquail/public` separately to the directory configured as nginx's
document root. Before deployment, generate the pinned Bootstrap and jQuery
files when needed:

```sh
npm ci
npm run build
```

The frontend currently uses the IPv4-only and IPv6-only `ipquail.com`
hostnames. If another domain should be fully independent, update those static
URLs and provide matching `4.` and `6.` DNS records; this does not require
rebuilding the Go binary.

## Publishing

Pushing a semantic-version tag runs the Gitea release workflow
(`.gitea/workflows/release.yml`). It builds one `linux/amd64` image, runs
`scripts/container-smoke.sh` against it, and pushes the same image to the Gitea
container registry (`<gitea host>/<owner>/ipquail-go`) and to
`ghcr.io/ipquail/ipquail-go`. Service images are Linux AMD64 only; there is no
ARM64 image. Build the image yourself on another architecture if you need one.

For a stable `v1.2.3` release that is the highest stable release, each registry
receives these tags:

```sh
ghcr.io/ipquail/ipquail-go:1.2.3
ghcr.io/ipquail/ipquail-go:1.2
ghcr.io/ipquail/ipquail-go:1
ghcr.io/ipquail/ipquail-go:latest
```

`1.2`, `1` and `latest` move only forward: they are applied only if `v1.2.3` is
the highest stable release in that minor line, major line, or overall, so
re-running an older release does not move them back. Prereleases receive only
their full semantic-version tag and do not update `latest`. The full version tag
and the aliases are mutable registry tags; re-running a release rebuilds and
replaces its full version tag with a functionally equivalent, not necessarily
byte-identical, image. Pin by digest for an immutable reference. Use the full version tag for reproducible production deployments.

The workflow pushes to GHCR with a personal access token stored as a Gitea
Actions secret (see [.gitea/GITEA.md](.gitea/GITEA.md)); GitHub itself runs no
workflows for this repository. A newly created GHCR package may initially be
private. After the first release, check the package settings on GitHub and
change its visibility to public if anonymous pulls are required.

`docker build` accepts `VERSION`, `REVISION` and `CREATED` build arguments that
`ipquail-go --version` reports; `make docker` supplies them.

For the release image build, binary checks, and recovery steps after an image
job failure, see [PACKAGING.md](PACKAGING.md).
