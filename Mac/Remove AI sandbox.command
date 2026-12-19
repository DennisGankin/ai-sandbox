#!/bin/bash
# Double-click to remove the AI sandbox. The folder SHARED_WITH_AI is kept.
. "$(dirname "$0")/_common.sh"
echo "This removes the AI sandbox and everything installed inside it."
echo "Your folder $SHARED is kept."
echo
if [ -t 0 ]; then
  read -r -p "Type yes and press Return to remove it: " answer
  [ "$answer" = "yes" ] || { echo "Nothing was removed."; finish 0; }
fi
ensure_docker
./sandbox uninstall
finish $?
