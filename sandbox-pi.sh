#!/usr/bin/env bash
# Start the pi-web sandbox container for the project in the current directory.
#
# Run this from the project you want the agent to work on: that directory is
# bind-mounted at /workspace and is the agent's default working directory.
set -euo pipefail

IMAGE="${SANDBOX_IMAGE:-sandbox-pi:latest}"
GUEST_PORT=30141
PORT="" # derived from the project path below unless -p/--port is given
# Loopback by default: the web UI is authenticated by a single shared password
# over plain HTTP, and the agent inside has read-write access to your project.
# Use --lan (or --bind ADDR) for deliberate network exposure.
BIND="127.0.0.1"
MEMORY="${SANDBOX_MEMORY:-2G}"
NO_MOUNT=false
PERSIST=true

CONFIG_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/sandbox-pi"
ENVFILE="$CONFIG_DIR/config.env"
STATE_DIR=""
SKILLS_DIR=""

usage() {
  cat <<'EOF'
Usage: ./sandbox-pi.sh [options]

Starts the pi-web container, mounting the current directory at /workspace.

Options:
  -p, --port PORT     Host port to publish
                      (default: 30000 + hash(project path) % 1000)
      --bind ADDR     Host address to publish on (default: 127.0.0.1)
      --lan           Shorthand for --bind 0.0.0.0 (deliberate LAN exposure)
  -n, --no-mount      Do not mount the current directory at /workspace
      --state-dir DIR Persist sessions to DIR/sessions
                      (default: ~/.local/share/sandbox-pi/agent/<basename>-<hash>,
                      keyed on the absolute project path)
      --skills-dir DIR  Skills directory to mount read-only
                      (default: ~/ai/skills)
      --ephemeral     Do not persist sessions; data dies with the container
  -h, --help          Show this help

Environment:
  SANDBOX_IMAGE          Image to run (default: sandbox-pi:latest)
  SANDBOX_MEMORY         Container memory limit (default: 2G)
  SANDBOX_PUBLISH_SPEC   Override the publish spec entirely, e.g. "30141:30141"
                         for msb builds that do not accept [ip:]host:guest
  SANDBOX_SKILLS_DIR     Host skills directory (default: ~/ai/skills)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
  -p | --port)
    if [[ -n "${2:-}" && "$2" != -* ]]; then
      PORT="$2"
      shift 2
    else
      echo "Error: --port requires a port number" >&2
      exit 1
    fi
    ;;
  --bind)
    if [[ -n "${2:-}" && "$2" != -* ]]; then
      BIND="$2"
      shift 2
    else
      echo "Error: --bind requires an address" >&2
      exit 1
    fi
    ;;
  --lan)
    BIND="0.0.0.0"
    shift
    ;;
  -n | --no-mount)
    NO_MOUNT=true
    shift
    ;;
  --state-dir)
    if [[ -n "${2:-}" && "$2" != -* ]]; then
      STATE_DIR="$2"
      shift 2
    else
      echo "Error: --state-dir requires a directory" >&2
      exit 1
    fi
    ;;
  --skills-dir)
    if [[ -n "${2:-}" && "$2" != -* ]]; then
      SKILLS_DIR="$2"
      shift 2
    else
      echo "Error: --skills-dir requires a directory" >&2
      exit 1
    fi
    ;;
  --ephemeral)
    PERSIST=false
    shift
    ;;
  -h | --help)
    usage
    exit 0
    ;;
  *)
    echo "Unknown argument: $1 (try --help)" >&2
    exit 1
    ;;
  esac
done

for _cmd in msb; do
  command -v "$_cmd" >/dev/null 2>&1 || {
    echo "Error: $_cmd not found in PATH." >&2
    exit 1
  }
done

PROJECT_DIR="$(pwd -P)"
PROJECT_NAME="$(basename "$PROJECT_DIR" | tr -c 'a-zA-Z0-9_.-' '-' | sed 's/-\+$//')"

# Key on the absolute path, not just the basename: ~/work/api and ~/oss/api
# would otherwise share one agent dir, so their sessions would land in the same
# --workspace-- folder and silently mix. The key is stable across runs, so
# calling the script again from the same directory remounts its own sessions
# and pi-web can resume them.
if command -v sha1sum >/dev/null 2>&1; then
  _sha1=(sha1sum)
else
  _sha1=(shasum -a 1)
fi
PROJECT_KEY="$(printf '%s' "$PROJECT_DIR" | "${_sha1[@]}" | cut -c1-8)"
STATE_NAME="${PROJECT_NAME:-project}-$PROJECT_KEY"
SANDBOX="sandbox-pi-$STATE_NAME"

# Host port derived from the project key so sandboxes started from different
# projects do not collide, while staying reproducible per project. 30000-30999
# sits below Linux's 32768+ ephemeral range, so it cannot clash with client
# ports. The container keeps listening on GUEST_PORT either way.
[ -n "$PORT" ] || PORT=$((30000 + 16#$PROJECT_KEY % 1000))

if ! [[ "$PORT" =~ ^[0-9]+$ ]] || [ "$PORT" -lt 1024 ] || [ "$PORT" -gt 65535 ]; then
  echo "Error: Port must be a number between 1024 and 65535" >&2
  exit 1
fi

# --- config file -----------------------------------------------------------
# Parsed, not sourced: this file holds credentials and is easy to leave
# world-readable, so we never execute shell from it.
[ -f "$ENVFILE" ] || {
  echo "Create $ENVFILE with PI_WEB_PASSWORD (and optional model keys) first:" >&2
  echo "  mkdir -p \"$CONFIG_DIR\"" >&2
  echo "  umask 077 && printf 'PI_WEB_PASSWORD=%s\\n' \"\$(openssl rand -hex 16)\" > \"$ENVFILE\"" >&2
  exit 1
}

_perms="$(stat -c '%a' "$ENVFILE" 2>/dev/null || echo '')"
if [ -n "$_perms" ] && [ $((8#$_perms & 8#077)) -ne 0 ]; then
  echo "Warning: $ENVFILE is accessible to other users (mode $_perms)." >&2
  echo "         Run: chmod 600 \"$ENVFILE\"" >&2
fi

CONFIG_KEYS=()
_lineno=0
while IFS= read -r _line || [ -n "$_line" ]; do
  _lineno=$((_lineno + 1))
  _line="${_line#"${_line%%[![:space:]]*}"}" # trim leading whitespace
  _line="${_line%"${_line##*[![:space:]]}"}" # trim trailing whitespace
  case "$_line" in
  '' | '#'*) continue ;;
  esac
  _line="${_line#export }"
  _key="${_line%%=*}"
  _val="${_line#*=}"
  if [ "$_key" = "$_line" ] || ! [[ "$_key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
    echo "Error: $ENVFILE:$_lineno is not KEY=VALUE; refusing to continue." >&2
    echo "       (This file is parsed, not sourced, so shell syntax is not allowed.)" >&2
    exit 1
  fi
  case "$_val" in
  \"*\") _val="${_val%\"}"; _val="${_val#\"}" ;;
  \'*\') _val="${_val%\'}"; _val="${_val#\'}" ;;
  *) _val="${_val%%[[:space:]]#*}" ;;
  esac
  export "$_key=$_val"
  CONFIG_KEYS+=("$_key")
done <"$ENVFILE"

: "${PI_WEB_PASSWORD:?PI_WEB_PASSWORD must be set in $ENVFILE}"

# --- skills ---------------------------------------------------------------
# Skills are host-managed, so validate the source before handing it to msb. A
# missing bind source can otherwise become an empty root-owned directory.
[ -n "$SKILLS_DIR" ] || SKILLS_DIR="${SANDBOX_SKILLS_DIR:-$HOME/ai/skills}"
case "$SKILLS_DIR" in
"~") SKILLS_DIR="$HOME" ;;
"~/"*) SKILLS_DIR="$HOME/${SKILLS_DIR#\~/}" ;;
esac
if [ ! -d "$SKILLS_DIR" ]; then
  echo "Error: skills directory not found: $SKILLS_DIR" >&2
  echo "       Create it, or set SANDBOX_SKILLS_DIR or --skills-dir." >&2
  exit 1
fi
SKILLS_DIR="$(cd "$SKILLS_DIR" && pwd -P)"

# --- mounts ---------------------------------------------------------------
# stat-virt=off makes the container see the host's real uid/gid/mode instead of
# a virtual 1000:1000 owned tree, so the image user (built with the host ids)
# owns what it writes. Note it is mutually exclusive with the uid=/gid= mount
# options, so those must not be combined with it.
#
# Docker Desktop for macOS has no native bind mounts: the host directory is
# reached through a VM filesystem that maps ownership itself. stat-virt is not
# a supported option there (the flag is either rejected or silently meaning
# something else), so it is dropped on Darwin and the VM's mapping is used.
MOUNT_OPTS="rw"
RO_MOUNT_OPTS="ro"
if [ "$(uname -s)" != "Darwin" ]; then
  MOUNT_OPTS="rw,stat-virt=off"
  RO_MOUNT_OPTS="ro,stat-virt=off"
fi

MOUNT_ARGS=()
if [ "$NO_MOUNT" = false ]; then
  MOUNT_ARGS+=(--mount-dir "$PROJECT_DIR:/workspace:$MOUNT_OPTS")
fi

# Only sessions survive the container. The rest of the agent directory is part
# of the image (including APPEND_SYSTEM.md) and is reset on start.
SESSION_DIR=""
if [ "$PERSIST" = true ]; then
  [ -n "$STATE_DIR" ] || STATE_DIR="$CONFIG_DIR/agent/$STATE_NAME"
  mkdir -p "$STATE_DIR/sessions"
  STATE_DIR="$(cd "$STATE_DIR" && pwd -P)"
  SESSION_DIR="$STATE_DIR/sessions"
  chmod 700 "$STATE_DIR" "$SESSION_DIR"
  MOUNT_ARGS+=(--mount-dir "$SESSION_DIR:/home/node/.pi/agent/sessions:$MOUNT_OPTS")
fi

# Skills are managed on the host and mounted read-only for every sandbox.
MOUNT_ARGS+=(--mount-dir "$SKILLS_DIR:/home/node/.pi/agent/skills:$RO_MOUNT_OPTS")

# The host user should match the image user, or writes into /workspace fail.
if [ "$(id -u)" != "1000" ]; then
  echo "Warning: your uid is $(id -u) but images built without an explicit" >&2
  echo "         --build-arg UID default to 1000. Rebuild with" >&2
  echo "         ./build-and-load-image.sh to pass your ids through." >&2
fi

# --- credentials ----------------------------------------------------------
# `-e NAME` (no value) copies the variable from this shell's environment, so key
# values never appear on the container's command line. Forward every model key
# found in the config file plus anything named in SANDBOX_PASSTHROUGH.
ENV_VARS=(
  -e PI_WEB_HOSTNAME="0.0.0.0"
  -e PI_WEB_NO_OPEN="1"
  -e PI_WEB_PASSWORD
)
_forwarded=0
for _k in "${CONFIG_KEYS[@]}"; do
  case "$_k" in
  PI_WEB_PASSWORD | SANDBOX_PASSTHROUGH | PI_WEB_HOSTNAME | PI_WEB_NO_OPEN) continue ;;
  *_API_KEY | *_TOKEN | *_API_BASE | *_BASE_URL) ;;
  # pi-web's own tunables (allowed hosts, frame ancestors, idle timeout, ...)
  # are forwarded when set in the config file; the three the script controls
  # below are already excluded.
  PI_WEB_*) ;;
  *)
    # shellcheck disable=SC2086
    case " ${SANDBOX_PASSTHROUGH:-} " in
    *" $_k "*) ;;
    *) continue ;;
    esac
    ;;
  esac
  ENV_VARS+=(-e "$_k")
  _forwarded=$((_forwarded + 1))
done
if [ "$_forwarded" -eq 0 ]; then
  echo "Note: no model credentials found in $ENVFILE (e.g. MISTRAL_API_KEY);" >&2
  echo "      pi-web will start but have no usable model until one is set." >&2
fi

# --- network exposure -----------------------------------------------------
if [ "$BIND" != "127.0.0.1" ] && [ "$BIND" != "::1" ] && [ "$BIND" != "localhost" ]; then
  cat >&2 <<EOF

==============================================================================
 LAN exposure requested: publishing on $BIND:$PORT
==============================================================================
 pi-web has no TLS. Authentication is the single PI_WEB_PASSWORD shared
 secret, sent in the clear over HTTP on every request. Anyone who can reach
 this port can drive an agent that has read-write access to:

     $PROJECT_DIR

 Only do this on a network you trust. Prefer a tunnel instead:

     ssh -L $PORT:127.0.0.1:$PORT <host>

 Reaching the UI by hostname rather than IP also requires that name in
 PI_WEB_ALLOWED_HOSTS (comma-separated), or requests are refused as
 untrusted:
     PI_WEB_ALLOWED_HOSTS=pi.lan
==============================================================================
EOF
fi

PUBLISH_SPEC="${SANDBOX_PUBLISH_SPEC:-$BIND:$PORT:$GUEST_PORT}"

echo "Sandbox:  $SANDBOX"
echo "Project:  ${PROJECT_DIR} -> /workspace"
if [ "$PERSIST" = true ]; then
  echo "Sessions: ${SESSION_DIR} -> /home/node/.pi/agent/sessions"
else
  echo "Sessions: ephemeral (container only)"
fi
echo "Skills:   ${SKILLS_DIR} -> /home/node/.pi/agent/skills (read-only)"
echo "UI:       http://127.0.0.1:${PORT} (published on ${BIND})"
echo

exec msb run "$IMAGE" --name "$SANDBOX" --replace \
  ${MOUNT_ARGS[@]+"${MOUNT_ARGS[@]}"} \
  "${ENV_VARS[@]}" \
  -m "$MEMORY" \
  -p "$PUBLISH_SPEC"
