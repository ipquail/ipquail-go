# Deployment files

These examples run the Go backend in Docker and use a web server installed on
the host for TLS and static files. The backend is published only on loopback;
the proxy configs overwrite `X-Real-IP` before forwarding API requests.

## Start the backend

From this directory, copy `.env.example` to `.env`, set `IPQUAIL_VERSION` to a
release tag, then start the service:

```sh
cp .env.example .env
# Edit .env and set IPQUAIL_VERSION to the release you want to deploy.
docker compose up -d
```

The image's built-in health check polls `/health`. Check its status with:

```sh
docker compose ps
```

The optional ASN DNS zone settings in `.env` default to Team Cymru; see
[ASN DNS configuration](../INSTALL.md#asn-dns-configuration) for alternatives.
There is no migration step or persistent data to mount. The service runs
as UID/GID `65532:65532` with no capabilities, a read-only root filesystem,
and privilege escalation disabled. It listens on
host loopback at `127.0.0.1:3000` for the host web server.
Non-root container execution has been verified; execution with a rootless
Docker daemon has not. See [Docker details](../DOCKER.md#upgrading) for
upgrade information.

## Web server samples

The samples expect the static files at `/var/www/ipquail/public`; copy
`../ipquail/public` there or edit the document root in the config. Replace the
sample hostnames with your own.

- `nginx.conf`: HTTP server sample; add the TLS directives for your
  certificate and repeat its locations in the TLS server. The `map` directive
  at the top must be placed in nginx's `http` context; the `server` block can
  go in a file included from that context.
- `apache.conf`: HTTP virtual host sample; configure TLS separately.
- `Caddyfile`: HTTP and HTTPS site blocks; Caddy obtains certificates
  automatically when DNS and firewall settings allow it.

Port 80 intentionally remains available without an HTTPS redirect. The proxy
nginx and Apache samples expose `/metrics` to local clients only; the Caddy
sample returns 404 for both `/metrics` and `/health`. None of the samples
exposes `/health` publicly. If you change metrics access, keep it limited to a
trusted scraper.
