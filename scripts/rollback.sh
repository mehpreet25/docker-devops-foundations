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

[[ $# -eq 0 ]] || fail "Usage: bash scripts/rollback.sh"
[[ -x "$COMPOSE_BIN" ]] || fail "Docker Compose plugin not found"
[[ -s "$STATE_FILE" ]] || fail "No recorded release state; rollback blocked"
[[ ! -e "$PENDING_FILE" ]] || fail "Pending operation exists; manual review required"

current="$(sed -n 's/^current_image=//p' "$STATE_FILE")"
previous="$(sed -n 's/^previous_image=//p' "$STATE_FILE")"

valid_image "$current" || fail "Recorded current image is invalid"
valid_image "$previous" || fail "Recorded previous image is invalid"
[[ "$current" != "$previous" ]] || fail "No distinct previous release recorded"

api_id="$(compose ps -q delivery-api)"
[[ -n "$api_id" ]] || fail "API is not running"
running="$(docker inspect --format '{{.Config.Image}}' "$api_id")"
[[ "$running" == "$current" ]] || fail "Running image differs from recorded current release"

mkdir -p "$STATE_DIR"
tmp="$(mktemp "$STATE_DIR/pending.XXXXXX")"
{
  printf 'operation=rollback\n'
  printf 'from_image=%s\n' "$current"
  printf 'to_image=%s\n' "$previous"
  printf 'started_at_utc=%s\n' "$(date -u +%FT%TZ)"
} > "$tmp"
mv -f "$tmp" "$PENDING_FILE"

echo "Pulling previous release: $previous"
docker pull "$previous"
revision="$(image_revision "$previous")"
[[ "$revision" =~ ^[a-f0-9]{40}$ ]] || fail "Previous image OCI revision is invalid"

if activate_and_verify "$previous" "$revision"; then
  write_state "$previous" "$current"
  rm -f "$PENDING_FILE"
  echo "PASS: rollback activated and verified"
  exit 0
fi

echo "ERROR: rollback verification failed; restoring $current" >&2
docker pull "$current"
current_revision="$(image_revision "$current")"
[[ "$current_revision" =~ ^[a-f0-9]{40}$ ]] || fail "Current image OCI revision is invalid"

if activate_and_verify "$current" "$current_revision"; then
  write_state "$current" "$previous"
  rm -f "$PENDING_FILE"
  echo "PASS: original release restored; rollback not completed" >&2
  exit 1
fi

echo "CRITICAL: recovery failed; pending marker retained at $PENDING_FILE" >&2
exit 2
