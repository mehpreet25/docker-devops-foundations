#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.docker/bin:/usr/local/bin:/opt/homebrew/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/course-env.sh"

docker rm -f td01-web >/dev/null 2>&1 || true

docker run \
  --detach \
  --name td01-web \
  --label course.lab=TD01 \
  --label course.environment=course-lab \
  --restart no \
  --publish 127.0.0.1:8080:8080 \
  "$NGINX_IMAGE"
