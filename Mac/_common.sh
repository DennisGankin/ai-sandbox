# Shared by the double-click files in this folder. Not meant to be opened itself.
cd "$(dirname "$0")/.." || exit 1
export PATH="$PATH:/usr/local/bin:/opt/homebrew/bin:/Applications/Docker.app/Contents/Resources/bin"
SHARED="${AI_SANDBOX_SHARED:-$HOME/SHARED_WITH_AI}"

# Keep the window open at the end, so the result can be read.
finish() {
  echo
  if [ -t 0 ]; then read -r -p "Press Return to close this window. " _; fi
  exit "${1:-0}"
}

# Make sure Docker is installed and running; start it if needed.
ensure_docker() {
  if ! command -v docker >/dev/null 2>&1 && [ ! -d /Applications/Docker.app ]; then
    echo "Docker Desktop is not installed yet."
    echo
    echo "  1. Download it here: https://www.docker.com/products/docker-desktop/"
    echo "  2. Install it and open it once."
    echo "  3. Double-click this file again."
    finish 1
  fi
  if docker info >/dev/null 2>&1; then return 0; fi
  echo "Starting Docker Desktop, this can take a minute..."
  open -a Docker 2>/dev/null
  local i
  for i in $(seq 1 60); do
    if docker info >/dev/null 2>&1; then return 0; fi
    sleep 3
  done
  echo
  echo "Docker Desktop did not start. If it shows a window with questions,"
  echo "answer them, wait until it says it is running, and double-click this file again."
  finish 1
}
