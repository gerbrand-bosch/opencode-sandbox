# pi-web Sandbox

This directory contains a **pi-web-only** microsandbox image that runs the **pi-web** web UI and the **pi CLI** inside a microsandbox container.

## What’s inside

- pi-web server (port 30141)
- pi CLI (`@earendil-works/pi-coding-agent`)
- Project directory mounted at `/workspace` (read-write)

## How to use (on a system with msb/Podman/Docker)

### 1. Build the image

```bash
cd /opencode/workspace/source/sandbox-pi
chmod +x build-and-load-image.sh
./build-and-load-image.sh
```

This will:
- Build a custom image named `sandbox-pi:latest`
- Load it into microsandbox as `sandbox-pi:latest`

### 2. Start the container

```bash
./sandbox-pi.sh
```

This will start pi-web on port 30141 inside the container.

### 3. Access the web UI

Open your browser to:

- http://127.0.0.1:30141

### 4. Configure a model

Add your model API keys to the host-side config file (`~/.local/share/sandbox-pi/config.env`):

```bash
MISTRAL_API_KEY=your-key-here
```

`sandbox-pi.sh` sources that file and forwards any recognised key variables into the
container. pi resolves a provider's credentials from its environment variable
(`MISTRAL_API_KEY` for Mistral, `OPENROUTER_API_KEY` for OpenRouter, and so on), so
the key appears in pi-web without being baked into the image or committed.
Recognised variables: `MISTRAL_API_KEY`, `OPENROUTER_API_KEY`, `ANTHROPIC_API_KEY`,
`OPENAI_API_KEY`, `GEMINI_API_KEY`, `GROQ_API_KEY`, `XAI_API_KEY`, `DEEPSEEK_API_KEY`.

- `PI_WEB_PASSWORD` must also be set in that file; the script refuses to start without it.
- The agent directory is created inside the container at `/home/node/.pi/agent`; it is **not** mounted to the host by default.

### 5. Start a new session in pi-web

- In pi-web, click **New Session** and start chatting with the agent.
- The agent can edit files in the mounted `/workspace` directory.

## Customization

### Bind-mount a specific project

By default, the project directory is mounted at `/workspace` inside the container.

To bind-mount a specific project, edit `sandbox-pi.sh` and change:

```bash
WORKSPACE_DIR="$PROJECT_DIR/workspace-pi-web"
```

to:

```bash
WORKSPACE_DIR="/path/to/your/project"
```

### Use a named volume for persistence (optional)

Currently, the agent directory is created inside the container and is **not** persisted to the host.

To persist it, edit `sandbox-pi.sh` and add:

```bash
MOUNT_ARGS+=(--mount-dir "$HOME/.local/share/pi-web/agent:/home/node/.pi/agent:rw")
```

Or use a named volume:

```bash
MOUNT_ARGS+=(--mount-volume pi-agent-data:/home/node/.pi/agent:rw)
```

## Troubleshooting

### pi-web doesn’t start

- Check the container logs:
  ```bash
  msb logs sandbox-pi
  ```
- Ensure Node.js 22 is installed in the image (see Dockerfile).

### Port 30141 is already in use

- Change `PI_WEB_PORT` in the Dockerfile or override it at runtime.

## Files

- `Dockerfile`: Installs Node.js 22, pi CLI, and pi-web.
- `sandbox-pi.sh`: Starts the container and mounts `/workspace`.
- `build-and-load-image.sh`: Builds and loads the image into microsandbox.
