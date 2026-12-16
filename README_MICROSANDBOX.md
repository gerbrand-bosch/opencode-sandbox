# pi-web Microsandbox Setup

This setup runs **pi-web** (the pi coding agent web UI) inside a microsandbox container, with the project directory mounted read-write.

## Features

- pi-web server (port 30141)
- pi CLI installed globally
- Project directory mounted at `/workspace`

## Quick Start with Microsandbox

### 1. Build and Load the Custom Image

```bash
cd /opencode/workspace/source/sandbox-pi
chmod +x build-and-load-image.sh
./build-and-load-image.sh
```

This will:
1. Build the pi-web image with Node.js 22, pi CLI, and pi-web
2. Save it as `sandbox-pi.tar`
3. Load it into microsandbox as `sandbox-pi:latest`
4. Clean up the temporary tar file

### 2. Run pi-web in Microsandbox

```bash
./sandbox-pi.sh
```

This will start pi-web on port 30141.

### 3. Access pi-web

Open your browser to:

- http://127.0.0.1:30141

## Usage Examples

### Start a new session

- Click **New Session** in pi-web.
- The agent can edit files in the mounted `/workspace` directory.

### Bind-mount a project

By default, `sandbox-pi.sh` creates a `workspace-pi-web` subdirectory in your project and mounts it to `/workspace`.

To use a different directory, edit `sandbox-pi.sh` and change:

```bash
WORKSPACE_DIR="$PROJECT_DIR/workspace-pi-web"
```

to:

```bash
WORKSPACE_DIR="/path/to/your/project"
```

## Persistent Storage

- `/home/node/.pi/agent` – Agent directory (inside container; not mounted to host by default)
- `/workspace` – Project directory (mounted read-write)

To persist the agent directory to the host, see the **Customization** section in `README.md`.

## Updating

To update to a newer version:

```bash
./build-and-load-image.sh
./sandbox-pi.sh
```

## Troubleshooting

### pi-web doesn’t start

- Check logs: `msb logs sandbox-pi`
- Ensure Node.js 22 is installed in the image.

### Port 30141 is already in use

- Change `PI_WEB_PORT` in the Dockerfile.

## License

This setup is provided as-is. pi-web follows its own licensing terms.
