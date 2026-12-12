# Changelog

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
