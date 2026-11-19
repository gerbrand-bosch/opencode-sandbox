#!/bin/bash
set -euo pipefail

# Setup workspace
mkdir -p /opencode/workspace
cd /opencode/workspace

# Copy OpenCode config if it exists in the mounted config directory
if [ -f /opencode/config/opencode-with-tools.json ]; then
  cp /opencode/config/opencode-with-tools.json /opencode/
fi

# Make /opencode/config/opencode.jsonc discoverable by OpenCode v2
# (it reads from /root/.config/opencode/ by default; create a symlink)
mkdir -p /root/.config/opencode
if [ -f /opencode/config/opencode.jsonc ] && [ ! -f /root/.config/opencode/opencode.jsonc ]; then
  ln -s /opencode/config/opencode.jsonc /root/.config/opencode/opencode.jsonc
fi

# Check if we should start a shell or OpenCode UI
if [ "${SHELL_MODE:-false}" = true ]; then
  # Shell mode - just start a shell
  echo 'Starting shell mode...'
  exec /bin/bash
else
  # Normal mode - start OpenCode UI
  export OPENCODE_PASSWORD='blaat'
  export OPENCODE_SERVER_PASSWORD='blaat'
  /root/.opencode/bin/opencode serve --hostname 0.0.0.0 --port ${PORT:-50001} > /tmp/opencode-serve.log 2>&1 &
  SERVER_PID=$!

  # wait until the log says it's listening (POSIX-safe)
  i=0
  until grep -q 'server listening on' /tmp/opencode-serve.log 2>/dev/null; do
    kill -0 "$SERVER_PID" 2>/dev/null || {
      echo 'serve died:' >&2; cat /tmp/opencode-serve.log >&2; exit 1
    }
    i=$((i+1))
    [ $i -gt 30 ] && { echo 'timeout waiting for serve' >&2; exit 1; }
    sleep 1
  done
  echo 'server is up'
  /root/.opencode/bin/opencode --version

  exec /root/.opencode/bin/opencode --server "http://127.0.0.1:${PORT:-50001}"
fi
