#!/bin/bash
# Runs as root when the sandbox starts: prepares the disks, then starts sshd.
set -euo pipefail

HOME_DIR=/home/ai
KEY_DIR=/etc/ssh/hostkeys

# The home directory is a Docker volume. Make sure it belongs to the user.
chown ai:ai "${HOME_DIR}"

# Create the host key once and keep it on its own volume, so the laptop
# recognises the sandbox again after the image is rebuilt.
mkdir -p "${KEY_DIR}"
if [ ! -f "${KEY_DIR}/ssh_host_ed25519_key" ]; then
  ssh-keygen -q -t ed25519 -N "" -C "ai-sandbox" -f "${KEY_DIR}/ssh_host_ed25519_key"
fi
chown -R root:root "${KEY_DIR}"
chmod 700 "${KEY_DIR}"
chmod 600 "${KEY_DIR}/ssh_host_ed25519_key"

# First start: give the user a normal shell setup.
for f in .bashrc .profile .bash_logout; do
  if [ ! -e "${HOME_DIR}/${f}" ] && [ -e "/etc/skel/${f}" ]; then
    cp "/etc/skel/${f}" "${HOME_DIR}/${f}"
    chown ai:ai "${HOME_DIR}/${f}"
  fi
done
# Tools installed by the user or an agent go to ~/.local/bin; make sure it
# exists so that login shells put it on the PATH.
mkdir -p "${HOME_DIR}/.local/bin"
chown ai:ai "${HOME_DIR}/.local" "${HOME_DIR}/.local/bin"

exec /usr/sbin/sshd -D -e
