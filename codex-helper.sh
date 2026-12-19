#!/bin/sh
# Runs inside the sandbox, as /usr/local/bin/ai-sandbox-codex.
# Installs OpenAI's Codex for the user "ai", so that the ChatGPT app can use
# the sandbox. Signing in happens later, from the app. Codex keeps itself up to
# date afterwards.
#
#   ai-sandbox-codex install   install Codex (or repair the installation)
set -e
export PATH="$HOME/.local/bin:$PATH"
CONFIG="$HOME/.codex/config.toml"

case "${1:-}" in
  install)
    if ! curl -fsSL https://chatgpt.com/codex/install.sh | CODEX_NON_INTERACTIVE=1 sh >/tmp/codex-install.log 2>&1; then
      cat /tmp/codex-install.log
      exit 1
    fi
    # Codex normally wraps each command in a sandbox of its own. That inner
    # sandbox cannot start inside a container without administrator rights, and
    # here the container already is the sandbox. Tell Codex not to use it.
    # A setting that is already there is left alone.
    mkdir -p "$HOME/.codex"
    if ! grep -q '^sandbox_mode' "$CONFIG" 2>/dev/null; then
      {
        echo '# Set by ai-sandbox: the container is the sandbox, see its README.'
        echo 'sandbox_mode = "danger-full-access"'
        if [ -f "$CONFIG" ]; then echo; cat "$CONFIG"; fi
      } > "$CONFIG.new"
      mv "$CONFIG.new" "$CONFIG"
    fi
    codex --version
    ;;
  *) sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
