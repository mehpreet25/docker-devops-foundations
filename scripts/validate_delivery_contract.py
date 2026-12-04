#!/usr/bin/env python3
"""Validate the public Docker delivery safety contract."""
import json
import re
import sys
from pathlib import Path


def check(condition, message):
    if not condition:
        errors.append(message)


errors = []

if len(sys.argv) != 3:
    print("Usage: validate_delivery_contract.py COMPOSE_JSON DOCKERFILE")
    sys.exit(2)

compose_path, dockerfile_path = map(Path, sys.argv[1:])
try:
    model = json.loads(compose_path.read_text())
    dockerfile = dockerfile_path.read_text()
except (OSError, json.JSONDecodeError) as exc:
    print(f"ERROR: cannot read validation input: {exc}")
    sys.exit(2)

services = model.get("services", {})
api = services.get("delivery-api", {})
proxy = services.get("proxy", {})
db = services.get("postgres", {})

check(bool(api), "delivery-api service is missing")
check(bool(proxy), "proxy service is missing")
check(bool(db), "postgres service is missing")

# Dockerfile: digest-pinned multi-stage Python build and non-root runtime.
check(
    bool(re.search(
        r"ARG PYTHON_IMAGE=python:3\.12-slim@sha256:[a-f0-9]{64}",
        dockerfile
    )),
    "Python base image must be pinned by SHA-256 digest",
)
check(len(re.findall(r"^FROM\s+\$\{PYTHON_IMAGE\}", dockerfile, re.M)) >= 2,
      "expected builder and runtime stages using PYTHON_IMAGE")
check(bool(re.search(r"^USER\s+10001:10001\s*$", dockerfile, re.M)),
      "Dockerfile must run as UID:GID 10001:10001")
check("org.opencontainers.image.revision" in dockerfile,
      "OCI source revision label is missing")
check("org.opencontainers.image.source" in dockerfile,
      "OCI source URL label is missing")

# API runtime contract.
check(api.get("user") == "10001:10001", "API must run as 10001:10001")
check(api.get("read_only") is True, "API root filesystem must be read-only")
check(set(api.get("cap_drop", [])) == {"ALL"},
      "API must drop all Linux capabilities")
check("no-new-privileges:true" in api.get("security_opt", []),
      "API must enable no-new-privileges")
check(api.get("mem_limit") in ("256m", "268435456"),
      "API memory limit must be 256 MiB")
check(float(api.get("cpus", 0)) == 1.0, "API CPU limit must be 1")
check(int(api.get("pids_limit", 0)) == 128, "API PID limit must be 128")
check(not api.get("ports"), "API must not publish host ports")
check(set(api.get("networks", [])) == {"edge", "data"},
      "API must join edge and data networks")

# Proxy runtime contract.
check(proxy.get("read_only") is True,
      "proxy root filesystem must be read-only")
check(set(proxy.get("cap_drop", [])) == {"ALL"},
      "proxy must drop all Linux capabilities")
check("no-new-privileges:true" in proxy.get("security_opt", []),
      "proxy must enable no-new-privileges")
check(proxy.get("mem_limit") in ("128m", "134217728"),
      "proxy memory limit must be 128 MiB")
check(float(proxy.get("cpus", 0)) == 0.5,
      "proxy CPU limit must be 0.5")
check(int(proxy.get("pids_limit", 0)) == 64,
      "proxy PID limit must be 64")
check(set(proxy.get("networks", [])) == {"edge"},
      "proxy must join only edge network")

published = proxy.get("ports", [])
check(
    len(published) == 1
    and str(published[0].get("target")) == "8080"
    and str(published[0].get("published")) == "8080"
    and published[0].get("host_ip") == "127.0.0.1",
    "proxy must publish only 127.0.0.1:8080",
)

# Database: private, persistent, and secret read-only.
check(not db.get("ports"), "PostgreSQL must not publish host ports")
check(set(db.get("networks", [])) == {"data"},
      "PostgreSQL must join only the data network")
check(db.get("mem_limit") in ("512m", "536870912"),
      "PostgreSQL memory limit must be 512 MiB")
check(float(db.get("cpus", 0)) == 1.0,
      "PostgreSQL CPU limit must be 1")
check(int(db.get("pids_limit", 0)) == 128,
      "PostgreSQL PID limit must be 128")

def mounts(service):
    return service.get("volumes", [])

api_secret = any(
    m.get("source") == "td03-secret"
    and m.get("target") == "/run/secrets"
    and m.get("read_only") is True
    for m in mounts(api)
)
db_secret = any(
    m.get("source") == "td03-secret"
    and m.get("target") == "/run/secrets"
    and m.get("read_only") is True
    for m in mounts(db)
)
db_data = any(
    m.get("source") == "td03-postgres-data"
    and m.get("target") == "/var/lib/postgresql/data"
    for m in mounts(db)
)
check(api_secret, "API password secret must be mounted read-only")
check(db_secret, "PostgreSQL password secret must be mounted read-only")
check(db_data, "PostgreSQL persistent data volume is missing")

networks = model.get("networks", {})
check(networks.get("data", {}).get("internal") is True,
      "data network must be internal")

# Reject dangerous host access and privilege escalation in every service.
for name, service in services.items():
    check(service.get("privileged") is not True,
          f"{name} must not run privileged")
    check(not service.get("cap_add"), f"{name} must not add capabilities")
    for mount in mounts(service):
        source = str(mount.get("source", ""))
        check(source not in ("/", "/var/run/docker.sock"),
              f"{name} has a forbidden host-root or Docker socket mount")

if errors:
    for error in errors:
        print(f"FAIL: {error}")
    sys.exit(1)

print("PASS: Dockerfile and Compose delivery safety contract verified")
