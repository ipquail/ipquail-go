#!/usr/bin/env bash
# Runs an ipquail-go image with hardened settings and checks its behaviour:
# non-root user, dropped capabilities, read-only root, health endpoint, IPv4
# and IPv6 client address handling, the Docker healthcheck, and a restart.
#
#   scripts/container-smoke.sh <image>
set -euo pipefail

image="${1:?usage: container-smoke.sh <image>}"
# renovate: datasource=docker depName=curlimages/curl
CURL_IMAGE="curlimages/curl:8.24.0@sha256:7e4453d5b75226300a567e6b7b865d8c0da503d1550bbf5cd57849d69c8d9d4c"

app=ipquail-go-smoke
probe_name=ipquail-go-smoke-probe
trap 'docker rm --force "$probe_name" "$app" >/dev/null 2>&1 || true' EXIT

start_probe() {
  docker run --detach --name "$probe_name" --network "container:$app" \
    --entrypoint /bin/sh "$CURL_IMAGE" -c 'while :; do sleep 3600; done' >/dev/null
}
probe() { docker exec "$probe_name" curl --silent --show-error --fail "$@"; }
wait_ready() {
  for _ in $(seq 1 30); do
    if body="$(probe --ipv4 http://127.0.0.1:3000/health 2>/dev/null)" && [ "$body" = ok ]; then
      return 0
    fi
    sleep 1
  done
  echo "ipquail-go did not become ready" >&2
  return 1
}

docker run --detach --name "$app" \
  --network bridge \
  --cap-drop ALL \
  --security-opt no-new-privileges:true \
  --read-only \
  "$image" >/dev/null
start_probe

test "$(docker inspect --format '{{.Config.User}}' "$app")" = "65532:65532"
test "$(docker inspect --format '{{.HostConfig.CapDrop}} {{.HostConfig.SecurityOpt}} {{.HostConfig.ReadonlyRootfs}}' "$app")" = "[ALL] [no-new-privileges:true] true"
docker top "$app" -eo pid,uid,args | awk 'NR > 1 && $2 == 65532 && $0 ~ /ipquail-go/ { found=1 } END { exit !found }'

wait_ready
test "$(probe --ipv4 -H 'X-Real-IP: 192.0.2.4' http://127.0.0.1:3000/ip)" = 192.0.2.4
test "$(probe --ipv6 -H 'X-Real-IP: 2001:db8::4' 'http://[::1]:3000/ip')" = 2001:db8::4

for _ in $(seq 1 40); do
  [ "$(docker inspect --format '{{.State.Health.Status}}' "$app")" = healthy ] && break
  sleep 1
done
test "$(docker inspect --format '{{.State.Health.Status}}' "$app")" = healthy

docker stop --time 5 "$app" >/dev/null
test "$(docker inspect --format '{{.State.Status}}' "$app")" = exited
docker start "$app" >/dev/null
docker rm --force "$probe_name" >/dev/null
start_probe
wait_ready

echo "container smoke test passed: $image"
