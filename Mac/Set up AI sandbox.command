#!/bin/bash
# Double-click to set up (or repair) the AI sandbox. Safe to run again.
. "$(dirname "$0")/_common.sh"

echo "Setting up the AI sandbox"
echo "========================="
echo
ensure_docker
if ! ./sandbox setup; then
  echo
  echo "The setup did not finish. Checking what is wrong:"
  echo
  ./sandbox doctor
  finish 1
fi

cat <<EOT

Next steps
----------
1. Copy a project folder into SHARED_WITH_AI in your home folder
   ($SHARED).
2. In the Claude app: Code tab > environment selector > Add SSH connection,
   and enter the host name:  ${AI_SANDBOX_NAME:-ai-sandbox}
3. Open the folder /home/ai/SHARED_WITH_AI/<your project> in the app.

Before each session, check that it runs on "${AI_SANDBOX_NAME:-ai-sandbox}", not on "Local".
EOT
if [ -t 0 ]; then open "$SHARED" 2>/dev/null; fi
finish 0
