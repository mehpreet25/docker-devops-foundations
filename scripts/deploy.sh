#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$ROOT"

. scripts/course-env.sh

COMPOSE_BIN="${COMPOSE_BIN:-$HOME/.docker/cli-plugins/docker-compose}"
STATE_DIR="evidence/TD06/release-state"
STATE_FILE="$STATE_DIR/state.env"
PENDING_FILE="$STATE_DIR/pending.env"

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

valid_image() {
  [[ "$1" =~ ^ghcr\.io/[A-Za-z0-9._/-]+@sha256:[a-f0-9]{64}$ ]]
}

compose() {
  set -a
  . ./release.env
  set +a
  "$COMPOSE_BIN" -p docker-delivery "$@"
}

image_revision() {
  docker image inspect --format \
    '{{ index .Config.Labels "org.opencontainers.image.revision" }}' "$1"
}

write_release() {
  local tmp
  tmp="$(mktemp "$ROOT/release.env.XXXXXX")"
  printf 'DELIVERY_API_IMAGE=%s\n' "$1" > "$tmp"
  mv -f "$tmp" "$ROOT/release.env"
}

write_state() {
  local tmp
  tmp="$(mktemp "$STATE_DIR/state.XXXXXX")"
  {
    printf 'current_image=%s\n' "$1"
    printf 'previous_image=%s\n' "$2"
    printf 'updated_at_utc=%s\n' "$(date -u +%FT%TZ)"
  } > "$tmp"
  mv -f "$tmp" "$STATE_FILE"
}

write_pending() {
  local tmp
  tmp="$(mktemp "$STATE_DIR/pending.XXXXXX")"
  {
    printf 'operation=deploy\n'
    printf 'from_image=%s\n' "$1"
    printf 'to_image=%s\n' "$2"
    printf 'started_at_utc=%s\n' "$(date -u +%FT%TZ)"
  } > "$tmp"
  mv -f "$tmp" "$PENDING_FILE"
}

wait_api() {
  local attempts=0 api_id status
  while (( attempts < 60 )); do
    api_id="$(compose ps -q delivery-api)"
    if [[ -n "$api_id" ]]; then
      status="$(docker inspect --format '{{.State.Health.Status}}' "$api_id" 2>/dev/null || true)"
      [[ "$status" == healthy ]] && return 0
    fi
    sleep 2
    attempts=$((attempts + 1))
  done
  return 1
}

activate_and_verify() {
  local image="$1"
  local revision="$2"
  local api_id actual_image

  write_release "$image"
  compose up -d --no-deps delivery-api || return 1
  wait_api || return 1

  api_id="$(compose ps -q delivery-api)"
  [[ -n "$api_id" ]] || return 1
  actual_image="$(docker inspect --format '{{.Config.Image}}' "$api_id")"
  [[ "$actual_image" == "$image" ]] || return 1

  EXPECTED_GIT_SHA="$revision" bash scripts/smoke.sh || return 1
  bash scripts/regression.sh || return 1

  api_id="$(compose ps -q delivery-api)"
  actual_image="$(docker inspect --format '{{.Config.Image}}' "$api_id")"
  [[ "$actual_image" == "$image" ]] || return 1
  EXPECTED_GIT_SHA="$revision" bash scripts/smoke.sh || return 1
}

[[ $# -eq 1 ]] || fail "Usage: scripts/deploy.sh ghcr.io/owner/image@sha256:<64 lowercase hex>"

candidate="$1"
valid_image "$candidate" || fail "Candidate must be an immutable lowercase GHCR SHA-256 digest"
[[ -x "$COMPOSE_BIN" ]] || fail "Docker Compose plugin not found: $COMPOSE_BIN"

mkdir -p "$STATE_DIR"

api_id="$(compose ps -q delivery-api)"
[[ -n "$api_id" ]] || fail "delivery-api is not running"

running_image="$(docker inspect --format '{{.Config.Image}}' "$api_id")"
valid_image "$running_image" || fail "Running image is not an immutable GHCR digest"
[[ "$candidate" != "$running_image" ]] || fail "Candidate is already running"
[[ ! -e "$PENDING_FILE" ]] || fail "Pending operation marker exists; review it before proceeding"

if [[ -f "$STATE_FILE" ]]; then
  state_current="$(sed -n 's/^current_image=//p' "$STATE_FILE")"
  previous="$(sed -n 's/^previous_image=//p' "$STATE_FILE")"
  [[ "$state_current" == "$running_image" ]] || fail "Recorded current image does not match the running API"
  valid_image "$previous" || fail "Recorded previous image is invalid"
else
  previous="$running_image"
  write_state "$running_image" "$running_image"
fi

write_pending "$running_image" "$candidate"

echo "Pulling immutable candidate: $candidate"
docker pull "$candidate"

candidate_revision="$(image_revision "$candidate")"
[[ "$candidate_revision" =~ ^[a-f0-9]{40}$ ]] || fail "Candidate has no valid full OCI Git revision"

echo "Candidate OCI revision: $candidate_revision"

if activate_and_verify "$candidate" "$candidate_revision"; then
  write_state "$candidate" "$running_image"
  rm -f "$PENDING_FILE"
  echo "PASS: candidate deployed and verified"
  exit 0
fi

echo "ERROR: candidate verification failed; recovering to $running_image" >&2

docker pull "$running_image"
running_revision="$(image_revision "$running_image")"
[[ "$running_revision" =~ ^[a-f0-9]{40}$ ]] || fail "Previous image has no valid full OCI Git revision"

if activate_and_verify "$running_image" "$running_revision"; then
  write_state "$running_image" "$previous"
  rm -f "$PENDING_FILE"
  echo "PASS: previous release restored and verified" >&2
  exit 1
fi

echo "CRITICAL: recovery failed; pending marker retained at $PENDING_FILE" >&2
exit 2
