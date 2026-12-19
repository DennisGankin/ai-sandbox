# AI sandbox: a small Linux machine that AI desktop apps connect to over SSH.
# The agent's commands and file access happen in here, not on your laptop.
FROM debian:trixie-slim

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      openssh-server \
      ca-certificates curl wget git \
      bash less nano procps unzip xz-utils \
      python3 python3-venv python3-pip \
      build-essential \
 && rm -rf /var/lib/apt/lists/* \
 && mkdir -p /run/sshd

# Unprivileged user the apps log in as. No password, no sudo.
ARG AI_UID=1000
RUN useradd --create-home --uid "${AI_UID}" --shell /bin/bash ai \
 && passwd -d ai >/dev/null \
 && usermod -p '*' ai

COPY sshd_config /etc/ssh/sshd_config
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY codex-helper.sh /usr/local/bin/ai-sandbox-codex
# Remove Windows line endings, in case the files were checked out on Windows.
RUN sed -i 's/\r$//' /usr/local/bin/entrypoint.sh /usr/local/bin/ai-sandbox-codex /etc/ssh/sshd_config \
    && chmod 755 /usr/local/bin/entrypoint.sh /usr/local/bin/ai-sandbox-codex

EXPOSE 22
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
