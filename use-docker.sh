#!/bin/bash
# The repository is mounted at this same path inside the container (see
# docker-compose.yml), so Bender checkouts made on the host stay valid there.
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
export REPO_DIR

cd "$REPO_DIR/docker" && make pull

env UID=${UID} GID=${GID} docker-compose -f "$REPO_DIR/docker-compose.yml" run \
  -e PS1="\[\033[01;32m\]docker-newt-eda: \[\033[00m\]\[\033[01;34m\]\w\[\033[00m\] $" \
  -e DISPLAY=$DISPLAY \
  -v /tmp/.X11-unix:/tmp/.X11-unix \
  newt-eda
