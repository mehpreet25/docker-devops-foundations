#!/usr/bin/env bash
set -Eeuo pipefail

APP_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$APP_ROOT"

. scripts/course-env.sh
. release.env

COMPOSE="$HOME/.docker/cli-plugins/docker-compose"
BASE_URL="${BASE_URL:-http://127.0.0.1:8080}"
EDGE_NETWORK="docker-delivery_edge"
DATA_NETWORK="docker-delivery_data"

pass() { echo "PASS: $*"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

echo "=== 1. Supplied smoke check ==="
BASE_URL="$BASE_URL" bash scripts/smoke.sh
pass "API smoke check"

echo "=== 2. Container health ==="
for service in postgres delivery-api delivery-proxy; do
    status="$(docker inspect --format '{{.State.Status}} {{.State.Health.Status}}' "$service")"
    [[ "$status" == "running healthy" ]] || fail "$service is not healthy: $status"
    pass "$service is running and healthy"
done

echo "=== 3. API release identity ==="
configured_image="$(docker inspect --format '{{.Config.Image}}' delivery-api)"
image_id="$(docker inspect --format '{{.Image}}' delivery-api)"
expected_id="${DELIVERY_API_IMAGE##*@}"

[[ "$configured_image" == "$DELIVERY_API_IMAGE" ]] ||
    fail "API configured image does not match release.env"

[[ "$image_id" == "$expected_id" ]] ||
    fail "API image ID does not match release digest"

pass "Exact API digest matches release.env"

echo "=== 4. TD03 persistence regression ==="
curl --fail --silent --show-error --max-time 5 \
    "$BASE_URL/api/items" |
python3 -c '
import json, sys
items = json.load(sys.stdin)["items"]
checks = {
    1: "td03-persistence-sql-20261203",
    3: "td03-persistence-api-20261203",
}
for item_id, expected_name in checks.items():
    matches = [item for item in items if item["id"] == item_id]
    if not matches or matches[0]["name"] != expected_name:
        raise SystemExit(
            f"Missing or changed persistence record: id={item_id}, "
            f"expected={expected_name!r}"
        )
print("PASS: original TD03 SQL and API persistence markers remain")
' || fail "TD03 persistence check"

echo "=== 5. Network isolation ==="
check_networks() {
    local container="$1"
    shift
    docker inspect --format '{{json .NetworkSettings.Networks}}' "$container" |
    python3 -c '
import json, sys
actual = set(json.load(sys.stdin))
expected = set(sys.argv[1:])
if actual != expected:
    raise SystemExit(f"expected networks {sorted(expected)}, got {sorted(actual)}")
' "$@" || fail "$container network membership"
    pass "$container network membership"
}

check_networks postgres "$DATA_NETWORK"
check_networks delivery-api "$EDGE_NETWORK" "$DATA_NETWORK"
check_networks delivery-proxy "$EDGE_NETWORK"

echo "=== 6. Preserved named volume mounts ==="
check_mount() {
    local container="$1" volume="$2" destination="$3"
    docker inspect --format '{{json .Mounts}}' "$container" |
    python3 -c '
import json, sys
mounts = json.load(sys.stdin)
volume, destination = sys.argv[1:]
if not any(m["Type"] == "volume" and m["Name"] == volume
           and m["Destination"] == destination for m in mounts):
    raise SystemExit(f"missing volume {volume} at {destination}")
' "$volume" "$destination" || fail "$container volume mount"
    pass "$container has $volume mounted at $destination"
}

check_mount postgres td03-postgres-data /var/lib/postgresql/data
check_mount postgres td03-secret /run/secrets
check_mount delivery-api td03-secret /run/secrets

echo "=== 7. Host port exposure ==="
proxy_port="$("$COMPOSE" -p docker-delivery port proxy 8080)"
[[ "$proxy_port" == "127.0.0.1:8080" ]] ||
    fail "proxy is not published exclusively on loopback: $proxy_port"
pass "proxy published only at $proxy_port"

for container in delivery-api postgres; do
    bindings="$(docker inspect --format '{{json .HostConfig.PortBindings}}' "$container")"
    printf '%s' "$bindings" |
    python3 -c '
import json, sys
value = json.load(sys.stdin)
if value and any(value.values()):
    raise SystemExit("unexpected host port binding")
' || fail "$container has an unexpected host port binding"
    pass "$container has no host port publication"
done

echo "PASS: all runtime, isolation, persistence and release regression checks succeeded"
