# sandbox-pi

sandbox-pi runs one pi coding agent in one sandbox for each project directory.
The sandbox contains the pi-web user interface and the pi command-line tool.
The host computer keeps the session data after the container stops.

Start `./sandbox-pi.sh` from a project directory. The script mounts `pwd -P` at
`/workspace`, and `/workspace` is the working directory of the agent.

The host computer keeps the sessions at this path:

```
~/.local/share/sandbox-pi/agent/<basename>-<hash>/sessions
```

Only the sessions persist. Settings, saved provider keys, and the pi-web project
list live in the container and reset when the sandbox restarts. Put provider keys
in the config file so they are available again.

If you start the script again from the same directory, it mounts the same
sessions. Then pi-web shows the earlier sessions of that directory, and you can
continue them.

Two project directories are independent. Each directory has its own container,
its own host port, and its own session history. All projects use the same skills
from `~/ai/skills`.

## Quick start

You need these items:
- `docker`, to build the image
- `msb` (microsandbox), to run the sandbox
- a user account with the same user ID (uid) and group ID (gid) as the image
- a skills directory at `~/ai/skills` (or pass `--skills-dir DIR`)

### 1. Build and load the image

Build the image one time. Build it again after a change to `Dockerfile`,
`entrypoint.sh`, or `sandbox-APPEND_SYSTEM.md`.

```bash
./build-and-load-image.sh
```

### 2. Make the config file

The config file contains the password of pi-web and the provider keys.

```bash
mkdir -p ~/.local/share/sandbox-pi
umask 077 && printf 'PI_WEB_PASSWORD=%s\n' "$(openssl rand -hex 16)" \
  > ~/.local/share/sandbox-pi/config.env
```

### 3. Add a provider key

Add one provider key to the config file. Refer to "Configure a model".

### 4. Start the sandbox

```bash
/path/to/sandbox-pi/sandbox-pi.sh
```

The script shows the sandbox name, the sessions path, the skills path, and the
URL. Open the URL in a browser. Click **New Session**.

## Contents of the sandbox

| Container path | Contents |
|---|---|
| `/workspace` | the project directory, read and write, working directory of the agent |
| `/home/node/.pi/agent` | the agent directory from the image, including instructions and defaults |
| `/home/node/.pi/agent/sessions` | the project sessions, mounted from the host |
| `/home/node/.pi/agent/skills` | the host skills, mounted read-only |

- pi-web listens on port 30141 in the container. The script publishes the port on
  the host.
- The host port is 30000 plus the hash of the project path, modulo 1000.
- The option `-p PORT` sets the host port.
- The container also has the pi command-line tool. It uses the same agent
  directory and the same sessions.

## Default agent instructions

The image contains one instruction file in the agent directory:

- `<agent-dir>/APPEND_SYSTEM.md`

It adds the sandbox reminder to the system prompt. A project
`.pi/APPEND_SYSTEM.md` replaces the agent-directory `APPEND_SYSTEM.md`; they are
not combined.

A project `AGENTS.md` in `/workspace` is loaded as usual and is more specific
than the sandbox reminder.

The source is `sandbox-APPEND_SYSTEM.md` in this repository. Because the agent
directory is part of the image, edits to this file inside the container do not
survive a restart. Change the repository file and rebuild the image instead.

## Configure a model

The script parses the config file. The script does not source the config file.
Use only lines of the form `KEY=VALUE`. Do not use `export`, quotes, or shell
syntax.

The script does these steps:
1. It exports each key in its own environment.
2. It sends each recognized key to the container with `-e NAME`.
3. The command line does not contain a key value.

```bash
PI_WEB_PASSWORD=...            # must be present
MISTRAL_API_KEY=...            # any *_API_KEY, *_TOKEN, *_API_BASE, *_BASE_URL
SANDBOX_PASSTHROUGH="FOO BAR"  # send other names to the container
```

The script always sends names with these endings to the container:
- `_API_KEY`
- `_TOKEN`
- `_API_BASE`
- `_BASE_URL`

The script also sends names that start with `PI_WEB_`.
The script controls `PI_WEB_PASSWORD`, `PI_WEB_HOSTNAME`, and `PI_WEB_NO_OPEN`.

## Session storage

The host keeps the sessions with this layout:

```
~/.local/share/sandbox-pi/agent/<basename>-<hash>/
    sessions/--workspace--/<timestamp>_<session-id>.jsonl
```

`<basename>` is the name of the project directory. `<hash>` is the first eight
characters of the SHA-1 hash of the absolute project path.
The key gives different session directories to `~/work/api` and `~/oss/api`.

The key also sets the container name and the host port. The container name is
`sandbox-pi-<basename>-<hash>`.

pi groups the sessions by working directory. `/workspace` is the same path in
each container. Therefore the session folder is always `--workspace--`.
The mount of the sessions directory separates the projects. The working directory
does not separate them.

These options change the storage:
- `--state-dir DIR` sets a different parent directory. Sessions are stored in
  `DIR/sessions`.
- `--skills-dir DIR` uses a different skills directory instead of `~/ai/skills`.
- `--ephemeral` does not mount sessions. All session data stops with the
  container.
- A different project path gives a different key. If you move or rename a
  project, the key changes. Copy the old sessions directory to the new path to
  keep the history.

Only sessions persist. `settings.json`, `auth.json`, and the pi-web project list
are container-local. Re-enter saved provider keys after a restart, or put them in
the config file so the script forwards them to the container.

### Why sessions are not in the project

This behavior is intentional. The sessions can contain credentials and provider
responses. The agent writes to `/workspace` during its work, and commands such as
`git clean -xdf`, `git checkout`, and build cleanups also operate there.

If the sessions are in the project tree, two problems occur:
- A `git add -A` command can add session data to the repository.
- A cleanup command can delete live session data.

## Run more than one project

Each project directory has its own container name, session directory, and host port.
Therefore you can start more than one sandbox at the same time.
Note these points:

- Two projects have the same host port with a probability of about 1 in 1000.
  Use the option `-p PORT` if the port is not available.
- A second start of the same project does not make a second sandbox.
  The option `--replace` stops the first sandbox. Data of complete turns is
  already on the host. The current turn stops.

## Options and environment variables

| Option | Effect |
|---|---|
| `-p, --port PORT` | sets the host port. Default: from the project path |
| `--bind ADDR` | sets the publish address. Default: `127.0.0.1` |
| `--lan` | same as `--bind 0.0.0.0`. Exposes the sandbox to the network |
| `-n, --no-mount` | does not mount the project at `/workspace` |
| `--state-dir DIR` | sets the sessions parent directory; sessions are in `DIR/sessions` |
| `--skills-dir DIR` | sets the host skills directory. Default: `~/ai/skills` |
| `--ephemeral` | does not persist sessions; they stop with the container |

| Variable | Effect |
|---|---|
| `SANDBOX_IMAGE` | sets the image. Default: `sandbox-pi:latest` |
| `SANDBOX_MEMORY` | sets the memory limit of the container. Default: `2G` |
| `SANDBOX_PUBLISH_SPEC` | replaces the publish specification. Example: `30141:30141`. Use it if your msb version does not accept `[ip:]host:guest` |
| `SANDBOX_SKILLS_DIR` | sets the host skills directory. Default: `~/ai/skills` |

The option `--lan` shows a warning. pi-web has no TLS. The authentication is one
shared password, and the network sends this password as clear text.
The agent can read and write the project files.

## Troubleshooting

### pi-web does not start

1. Read the log of the container. The script shows the exact name.

```bash
msb logs sandbox-pi-<basename>-<hash>
```

2. Make sure that you built the image with your uid and gid.

### The host port is not available

Use the option `-p PORT` with a free port. The variable `PI_WEB_PORT` does not
exist. The port in the container is always 30141.

### Writes to /workspace fail

The user in the container must have your uid and gid. Build the image again.
The script `./build-and-load-image.sh` sends your uid and gid to the build.
The mounts use `stat-virt=off`. Therefore the container sees the real owner of a
file.

On macOS the script does not use `stat-virt=off`. Docker Desktop reaches the host
directory through a VM filesystem, which maps ownership itself and has no
`stat-virt` option. The mounts then use `rw` only. If writes still fail on
macOS, compare the ids shown in the container with your own:

```bash
msb exec <container> id                 # uid/gid inside
ls -ln     # uid/gid on the host
```

### The skills directory is missing

The script stops before starting the container if the skills directory does not
exist. Create `~/ai/skills`, or pass `--skills-dir DIR`, or set
`SANDBOX_SKILLS_DIR`.

### The sandbox uses the wrong directory

The script uses `pwd -P`. Change to the project root before you start the script.

## Files in this repository

| File | Function |
|---|---|
| `sandbox-pi.sh` | starts the sandbox. It makes the key, the port, and the mounts |
| `Dockerfile` | makes the image. It contains Debian bookworm, Node.js 22, pi, pi-web, and the sandbox instructions |
| `sandbox-APPEND_SYSTEM.md` | sandbox reminder appended to the system prompt |
| `entrypoint.sh` | changes the default session directory of pi-web |
| `build-and-load-image.sh` | builds the image, saves it, and loads it into msb |
