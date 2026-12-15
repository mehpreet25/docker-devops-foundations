#!/usr/bin/env bash
set -Eeuo pipefail

fail() { echo "FAIL: $1" >&2; exit 1; }
pass() { echo "PASS: $1"; }

inspect() {
  docker inspect --format "$2" "$1"
}

check_eq() {
  actual="$(inspect "$1" "$2")"
  test "$actual" = "$3" || fail "$4 (actual: $actual)"
  pass "$4"
}

check_network() {
  networks="$(inspect "$1" '{{range $name, $value := .NetworkSettings.Networks}}{{$name}}{{"\n"}}{{end}}')"
  printf '%s\n' "$networks" | grep -Fxq "$2" || fail "$3"
  pass "$3"
}

check_mount() {
  result="$(inspect "$1" '{{range .Mounts}}{{if eq .Destination "'"$2"'"}}{{.Type}}|{{.Name}}|{{.RW}}{{end}}{{end}}')"
  test "$result" = "$3|$4|$5" || fail "$6 (actual: $result)"
  pass "$6"
}

check_hardened() {
  container="$1"
  name="$2"

  check_eq "$container" '{{.HostConfig.ReadonlyRootfs}}' true "$name root filesystem is read-only"

  caps="$(inspect "$container" '{{json .HostConfig.CapDrop}}')"
  printf '%s' "$caps" | grep -q 'ALL' || fail "$name does not drop all capabilities"
  pass "$name drops all capabilities"

  security="$(inspect "$container" '{{json .HostConfig.SecurityOpt}}')"
  printf '%s' "$security" | grep -q 'no-new-privileges:true' || fail "$name lacks no-new-privileges"
  pass "$name enables no-new-privileges"
}

api=delivery-api
proxy=delivery-proxy
db=postgres

for container in "$api" "$proxy" "$db"; do
  docker inspect "$container" >/dev/null 2>&1 || fail "$container container not found"
done

echo "=== API runtime ==="
check_eq "$api" '{{.Config.User}}' '10001:10001' "API runs as UID/GID 10001"
check_hardened "$api" API
check_eq "$api" '{{.HostConfig.Memory}}' 268435456 "API memory limit is 256 MiB"
check_eq "$api" '{{.HostConfig.NanoCpus}}' 1000000000 "API CPU limit is 1 CPU"
check_eq "$api" '{{.HostConfig.PidsLimit}}' 128 "API PID limit is 128"
check_mount "$api" /run/secrets volume td03-secret false "API secret volume is read-only"
api_ports="$(inspect "$api" '{{json .HostConfig.PortBindings}}')"
case "$api_ports" in null|'{}') pass "API has no host-published ports" ;; *) fail "API has host-published ports: $api_ports" ;; esac
check_network "$api" docker-delivery_edge "API is on edge network"
check_network "$api" docker-delivery_data "API is on data network"

echo "=== Proxy runtime ==="
check_hardened "$proxy" proxy
check_eq "$proxy" '{{.HostConfig.Memory}}' 134217728 "Proxy memory limit is 128 MiB"
check_eq "$proxy" '{{.HostConfig.NanoCpus}}' 500000000 "Proxy CPU limit is 0.5 CPU"
check_eq "$proxy" '{{.HostConfig.PidsLimit}}' 64 "Proxy PID limit is 64"
proxy_port="$(inspect "$proxy" '{{with index .HostConfig.PortBindings "8080/tcp"}}{{(index . 0).HostIp}}:{{(index . 0).HostPort}}{{end}}')"
test "$proxy_port" = '127.0.0.1:8080' || fail "Proxy host binding is not loopback-only: $proxy_port"
pass "Proxy is published only on 127.0.0.1:8080"
check_mount "$proxy" /etc/nginx/nginx.conf bind '' false "Nginx configuration is read-only"
check_network "$proxy" docker-delivery_edge "Proxy is on edge network"

echo "=== PostgreSQL runtime ==="
check_eq "$db" '{{.HostConfig.Memory}}' 536870912 "PostgreSQL memory limit is 512 MiB"
check_eq "$db" '{{.HostConfig.NanoCpus}}' 1000000000 "PostgreSQL CPU limit is 1 CPU"
check_eq "$db" '{{.HostConfig.PidsLimit}}' 128 "PostgreSQL PID limit is 128"
check_mount "$db" /var/lib/postgresql/data volume td03-postgres-data true "PostgreSQL persistent data volume is writable"
check_mount "$db" /run/secrets volume td03-secret false "PostgreSQL secret volume is read-only"
db_ports="$(inspect "$db" '{{json .HostConfig.PortBindings}}')"
case "$db_ports" in null|'{}') pass "PostgreSQL has no host-published ports" ;; *) fail "PostgreSQL has host-published ports: $db_ports" ;; esac
check_network "$db" docker-delivery_data "PostgreSQL is on data network"

echo "PASS: runtime contract verified"
