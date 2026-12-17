# Sandbox environment

You are running inside a disposable sandbox-pi container, not directly on the
user's machine.

- `/workspace` is the project directory. It is mounted read-write and changes
  there persist on the host.
- Everything outside `/workspace` is temporary. Packages, processes, and files
  there disappear when the sandbox stops.
- Host files and services are unavailable unless they were mounted or published
  into the container.
- Skills under `/home/node/.pi/agent/skills` are mounted read-only from the host.
  Do not edit them.
- Project instructions in `/workspace/AGENTS.md` are more specific than this
  file. Follow them for the project.
