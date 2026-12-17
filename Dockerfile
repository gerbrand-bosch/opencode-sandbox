# Dockerfile for pi-web only (no OpenCode)
FROM debian:bookworm-slim

# Install system dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl \
    ca-certificates \
    gnupg \
    bash \
    git \
    jq \
    && rm -rf /var/lib/apt/lists/*

# Install additional tools (optional, can be trimmed further)
RUN apt-get update && apt-get install -y --no-install-recommends \
    poppler-utils \
    imagemagick \
    ghostscript \
    tesseract-ocr \
    libtesseract-dev \
    ffmpeg \
    libreoffice \
    pandoc \
    python3-pip \
    fonts-liberation \
    fonts-noto \
    fonts-noto-color-emoji \
    fonts-dejavu \
    fonts-liberation2 \
    && fc-cache -fv \
    && rm -rf /var/lib/apt/lists/*

# Install Node.js 22 (required by pi-web)
RUN mkdir -p /usr/local/share/keyrings && \
    curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key | gpg --dearmor -o /usr/local/share/keyrings/nodesource.gpg && \
    echo "deb [signed-by=/usr/local/share/keyrings/nodesource.gpg] https://deb.nodesource.com/node_22.x nodistro main" > /etc/apt/sources.list.d/nodesource.list && \
    apt-get update && apt-get install -y --no-install-recommends nodejs && \
    rm -rf /var/lib/apt/lists/*

# Install Python packages for PDF processing (pdfplumber)
# Using --break-system-packages since Debian 12 enforces PEP 668
RUN pip3 install --break-system-packages --no-cache-dir pdfplumber

# Create a non-root user and the directories it needs to own.
#
# UID/GID are build args so the container user matches the host user. The
# workspace and state mounts use stat-virt=off, i.e. the container sees the
# host's real ownership, so a mismatch here means permission errors on every
# write into /workspace. build-and-load-image.sh passes the invoking user's ids.
#
# /home/node/pi-cwd is where pi-web's hardcoded default-directory logic lands
# (~/pi-cwd/<YYYYMMDD>); entrypoint.sh fills it with symlinks to /workspace.
ARG UID=1000
ARG GID=1000
RUN groupadd -g "$GID" node \
    && useradd -m -u "$UID" -g "$GID" -s /bin/bash node \
    && mkdir -p /home/node/.pi/agent/sessions /home/node/.pi/agent/skills /workspace /home/node/.npm-global /home/node/pi-cwd \
    && chown -R node:node /home/node /workspace

# Install pi CLI and pi-web globally as the node user, into a prefix node owns.
# Installing under USER node keeps the package tree writable, so pi-web can
# rotate its preview-mode secrets instead of warning that it cannot.
ENV NPM_CONFIG_PREFIX=/home/node/.npm-global \
    PATH=/home/node/.npm-global/bin:$PATH
USER node
RUN npm install -g --ignore-scripts @earendil-works/pi-coding-agent@latest @agegr/pi-web@latest

# Set environment variables for pi-web.
# Note: pi-web has no PI_WEB_PORT variable (it reads PORT, or --port); the port
# is passed on the command line below and published by sandbox-pi.sh.
ENV PI_WEB_HOSTNAME=0.0.0.0 \
    PI_WEB_NO_OPEN=1 \
    PI_CODING_AGENT_DIR=/home/node/.pi/agent \
    HOME=/home/node

# The agent directory lives in the image. Only sessions and skills are mounted
# from the host at run time, so this file remains visible in every session.
COPY --chown=node:node sandbox-APPEND_SYSTEM.md /home/node/.pi/agent/APPEND_SYSTEM.md

# Entrypoint fills in pi-web's default-directory path before starting it.
COPY --chown=node:node entrypoint.sh /usr/local/bin/sandbox-pi-entrypoint.sh
RUN chmod 0755 /usr/local/bin/sandbox-pi-entrypoint.sh

# Run as the unprivileged user and work in the mounted project
USER node
WORKDIR /workspace

ENTRYPOINT ["/usr/local/bin/sandbox-pi-entrypoint.sh"]
CMD ["pi-web", "--hostname", "0.0.0.0", "--port", "30141", "--no-open"]
