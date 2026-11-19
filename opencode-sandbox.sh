#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(pwd)"
SANDBOX="opencode-$(basename "$PROJECT_DIR")"
#IMAGE="ghcr.io/anomalyco/opencode:2.0.23"
IMAGE="opencode-tools:latest"
ENVFILE="$HOME/.local/share/opencode-sandbox/config.env"
AGENTS="$HOME/.config/opencode/agents"
SANDBOX_CONFIG="$HOME/.config/opencode-sandbox"
SANDBOX_AGENTS="$HOME/.config/opencode-sandbox/agents"
PORT=50001
NO_MOUNT=false
SHELL_MODE=false
CUSTOM_PORT=false
OPENCODE="/root/.opencode/bin/opencode"

# Network policy: by default msb allows public internet egress only and BLOCKS
# the host group (host.microsandbox.internal). We need "host" so the sandbox can
# reach the host-side read-only GitHub MCP server at host.microsandbox.internal:8082
# (see GITHUB-MCP-SETUP.md). Stricter alternative — deny everything except public
# internet, DNS, and host TCP 8082:
#   NET_ARGS=(--net-default-egress deny --net-rule "allow@public,allow@host:tcp:8082,allow@dns")
NET_ARGS=(--net "${MSB_NET:-public,host}")

# Parse arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
  --no-mount | -n)
    NO_MOUNT=true
    shift
    ;;
  --shell | -s)
    SHELL_MODE=true
    shift
    ;;
  --port | -p)
    if [[ -n "${2:-}" && "$2" != -* ]]; then
      PORT="$2"
      CUSTOM_PORT=true
      shift 2
    else
      echo "Error: --port requires a port number"
      exit 1
    fi
    ;;
  *)
    echo "Unknown argument: $1"
    exit 1
    ;;
  esac
done

# If custom port is specified, validate it's a number between 1024 and 65535
if [ "$CUSTOM_PORT" = true ]; then
  if ! [[ "$PORT" =~ ^[0-9]+$ ]] || [ "$PORT" -lt 1024 ] || [ "$PORT" -gt 65535 ]; then
    echo "Error: Port must be a number between 1024 and 65535"
    exit 1
  fi
fi

[ -f "$ENVFILE" ] || {
  echo "Create $ENVFILE with MISTRAL_API_KEY first"
  exit 1
}
set -a
. "$ENVFILE"
set +a

# Create sandbox agents directory and merge with main agents and project agents
mkdir -p "$SANDBOX_AGENTS"

# Copy agents from main directory to sandbox directory
if [ -d "$AGENTS" ]; then
  cp -r "$AGENTS"/* "$SANDBOX_AGENTS"/ 2>/dev/null || true
fi

# Copy agents from current working directory (./agents) if it exists
if [ -d "$PROJECT_DIR/agents" ]; then
  cp -r "$PROJECT_DIR/agents"/* "$SANDBOX_AGENTS"/ 2>/dev/null || true
fi

# Build the mount arguments
MOUNT_ARGS=()
if [ "$NO_MOUNT" = false ]; then
  MOUNT_ARGS+=(--mount-dir "$PROJECT_DIR":/opencode/workspace)
fi
MOUNT_ARGS+=(--mount-dir "$SANDBOX_AGENTS":/root/.config/opencode/agents:ro)
MOUNT_ARGS+=(--mount-dir "$SANDBOX_CONFIG":/opencode/config:ro)

# Mount OpenCode v2 session directory for session persistence
# Use full path (converted to underscores) to prevent concurrent access issues
# This ensures uniqueness even for projects with similar names in different directories
FULL_PATH=$(echo "$PROJECT_DIR" | sed 's|/|_|g' | sed 's|^_||')
SESSION_DIR="$HOME/.local/share/opencode-sandbox/sessions/$FULL_PATH"
mkdir -p "$SESSION_DIR"
MOUNT_ARGS+=(--mount-dir "$SESSION_DIR":/root/.local/share/opencode)

# Build environment variables
ENV_VARS=(-e MISTRAL_API_KEY -e SHELL_MODE="$SHELL_MODE" -e PORT="$PORT")

exec msb run "$IMAGE" --name "$SANDBOX" --replace \
  "${MOUNT_ARGS[@]}" \
  "${ENV_VARS[@]}" \
  "${NET_ARGS[@]}" \
  -e OPENCODE_CONFIG_CONTENT="{"model":"mistral/mistral-small-latest"}" \
  -m 2G \
  -p "$PORT:$PORT"
