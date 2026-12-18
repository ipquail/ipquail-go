# Installation

## Requirements

The Go backend requires Go 1.27.5 or newer and has no third-party Go module
dependencies. The static website is served separately from `ipquail/public`.
To rebuild its vendored Bootstrap and jQuery assets, see [DEVELOPING.md](DEVELOPING.md).

## Build and run

From the repository root:

```sh
go build -o ipquail-go ./ipquail
./ipquail-go
```

`./ipquail-go --version` prints the version, commit, build date and Go
toolchain. Builds from `make build`, release archives and release images carry
the release or `git describe` version; a plain `go build` reports `dev` plus
the VCS revision the Go toolchain embeds.

Release archives (`ipquail-go_<version>_linux_amd64.tar.gz`, linux/amd64) are
attached to the Gitea release and mirrored to the GitHub release together with
`checksums.txt`. Verify one with `sha256sum --check --ignore-missing
checksums.txt`.

The backend listens on port 3000. It provides `/ip`, `/ptr`, `/asn`, `/api/`,
`/health`, and `/metrics`. `/health` is intended for local monitoring and
`/metrics` should be limited to trusted monitoring clients.

## ASN DNS configuration

ASN lookups use Team Cymru by default. Set either environment variable to use
another Cymru-compatible TXT service; an unset or empty value uses its default.

| Variable | Default |
| --- | --- |
| `ASN_DNS_ORIGIN_ZONE` | `origin.asn.cymru.com` |
| `ASN_DNS_ORIGIN6_ZONE` | `origin6.asn.cymru.com` |

For the Hextet service, use `origin.asn.as395089.net` and
`origin6.asn.as395089.net`, respectively. Zone names may have a trailing dot.
The settings are independent, and a failed lookup is not retried with another
provider. The Compose examples pass both variables to the container.

IPv4 lookups use the /24 network address (four reversed octets), and IPv6
lookups use the reversed nibbles of the /64 prefix. The service must support
those forms. More-specific routes can give a different ASN for a host than for
the network address; DNS providers can also have different routing data.

## Reverse proxy and static files

For production, serve `ipquail/public` from your web server and proxy `/ip`,
`/ptr`, `/asn`, and `/api/` to the backend. Keep the backend private or bound
to loopback. The proxy must overwrite `X-Real-IP` with the actual client
address: the backend accepts that header only from loopback or private-network
peers. Do not expose `/health` publicly, and restrict `/metrics` to local or
trusted monitoring clients.

The service intentionally serves the same plaintext and JSON endpoints over
HTTP and HTTPS. Port 80 is not redirected because existing clients depend on
direct HTTP responses; clients that support TLS should use HTTPS.

Ready-to-adapt web server configurations and a Docker Compose deployment are
in [`deploy/`](deploy/README.md). Copy the generated `ipquail/public` directory
to the document root, replace the example hostnames and paths, and configure
TLS for your site. For container image builds, health checks, and publishing,
see [DOCKER.md](DOCKER.md).

## DNS

The frontend expects the main hostname to support both address families, with
separate IPv4-only and IPv6-only hostnames:

```dns
$ORIGIN ipquail.com.
        A       <ipv4-address>
        AAAA    <ipv6-address>
4       A       <ipv4-address>
6       AAAA    <ipv6-address>
```

Replace the example domain and addresses with those for your deployment.
