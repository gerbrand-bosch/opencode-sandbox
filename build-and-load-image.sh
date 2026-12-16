#!/usr/bin/env bash
# Build the pi-web sandbox image and load it into microsandbox.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE="sandbox-pi:latest"
TARBALL="$SCRIPT_DIR/sandbox-pi.tar"

for cmd in docker msb; do
  command -v "$cmd" >/dev/null 2>&1 || {
    echo "Error: $cmd not found in PATH." >&2
    exit 1
  }
done

cleanup() { rm -f "$TARBALL"; }
trap cleanup EXIT

# Pass the invoking user's ids through so the container user owns the bind
# mounts (the run script mounts with stat-virt=off, so ownership must match).
echo "=== Building image (uid=$(id -u) gid=$(id -g)) ==="
docker build \
  --build-arg UID="$(id -u)" \
  --build-arg GID="$(id -g)" \
  -t "$IMAGE" \
  "$SCRIPT_DIR"

echo ""
echo "=== Saving image to tar ==="
docker save "$IMAGE" -o "$TARBALL"

echo ""
echo "=== Loading image into microsandbox ==="
msb load -i "$TARBALL"

echo ""
echo "Image loaded into microsandbox as '$IMAGE'"
echo "Start it with ./sandbox-pi.sh from your project directory."
