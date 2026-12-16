#!/usr/bin/env bash
# Container entrypoint for the pi-web sandbox.
#
# Workaround: pi-web has no setting for its default "new session" directory. It
# computes $HOME/pi-cwd/<YYYYMMDD> and `mkdir -p`s it (see
# app/api/default-cwd/route.js in the @agegr/pi-web package). Left alone, every
# fresh session lands in a dated folder inside the bind-mounted project.
#
# We point each day's entry at /workspace instead, so the computed path resolves
# to the project root and a new session starts there:
#   mkdirSync() over an existing symlink-to-directory returns success without
#   creating anything, and the path realpaths to /workspace.
#
# Dates outside the window get a *real* directory under $HOME/pi-cwd, which lives
# in the container's writable layer and disappears with it -- so a stale date can
# never pollute the checkout. The window is rolled hourly so a long-running
# container still behaves after midnight.
#
# Delete all of this if pi-web ever grows a default-cwd setting.
set -euo pipefail

WORKSPACE="${SANDBOX_WORKSPACE:-/workspace}"
CWD_ROOT="${HOME}/pi-cwd"
WINDOW_DAYS="${SANDBOX_CWD_WINDOW_DAYS:-14}"

populate_default_cwd() {
  mkdir -p "$CWD_ROOT"
  local offset day
  for ((offset = 0; offset <= WINDOW_DAYS; offset++)); do
    day="$(date -d "+${offset} day" +%Y%m%d)"
    ln -sfn "$WORKSPACE" "$CWD_ROOT/$day"
  done
}

populate_default_cwd
( while :; do sleep 3600; populate_default_cwd; done ) &

exec "$@"
