#!/bin/bash
# Double-click to install OpenAI's Codex inside the AI sandbox and sign in, so
# that the ChatGPT app can use the sandbox. Only needed for ChatGPT / Codex.
. "$(dirname "$0")/_common.sh"
ensure_docker
./sandbox codex
finish $?
