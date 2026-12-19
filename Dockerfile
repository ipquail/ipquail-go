# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183

# Routine CI and local builds compile the checked-out source. Release builds
# target release-image and copy in the verified executable from GoReleaser.
# renovate: datasource=docker depName=golang
FROM golang:1.27.5-alpine@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS source-binary
ARG VERSION=dev
ARG REVISION=unknown
ARG CREATED=unknown
WORKDIR /src
COPY go.mod ./
COPY internal ./internal
COPY ipquail/*.go ./ipquail/
RUN CGO_ENABLED=0 go build -trimpath \
    -ldflags="-s -w -X ipquail/internal/version.Version=${VERSION} -X ipquail/internal/version.Commit=${REVISION} -X ipquail/internal/version.Date=${CREATED}" \
    -o /out/ipquail-go ./ipquail

FROM scratch AS release-binary
COPY container-binary/ipquail-go /out/ipquail-go

# Distroless static provides a CA trust store and a nonroot account. The
# application currently makes no outbound TLS requests; this keeps the runtime
# ready for standard certificate verification without adding a shell.
# renovate: datasource=docker depName=gcr.io/distroless/static-debian13
FROM gcr.io/distroless/static-debian13:nonroot@sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5 AS runtime-base
ARG VERSION=dev
ARG REVISION=unknown
ARG CREATED=unknown
LABEL org.opencontainers.image.title="ipquail-go" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.created="${CREATED}"
USER 65532:65532
EXPOSE 3000
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD ["/usr/local/bin/ipquail-go", "--healthcheck"]
ENTRYPOINT ["/usr/local/bin/ipquail-go"]

FROM runtime-base AS release-image
COPY --from=release-binary --chown=65532:65532 /out/ipquail-go /usr/local/bin/ipquail-go

# The final default target keeps local and CI builds independent of GoReleaser.
FROM runtime-base AS source-image
COPY --from=source-binary --chown=65532:65532 /out/ipquail-go /usr/local/bin/ipquail-go
