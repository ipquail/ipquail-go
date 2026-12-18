# syntax=docker/dockerfile:1

FROM golang:1.27.5-alpine@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS build
WORKDIR /src

# ipquail-go currently has no third-party Go dependencies and no go.sum.
COPY go.mod ./
COPY ipquail/*.go ./ipquail/
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/ipquail-go ./ipquail

FROM scratch
COPY --from=build /out/ipquail-go /usr/local/bin/ipquail-go

USER 65532:65532

# The process listens on port 3000 on the container's network interfaces.
EXPOSE 3000
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD ["/usr/local/bin/ipquail-go", "--healthcheck"]
ENTRYPOINT ["/usr/local/bin/ipquail-go"]
