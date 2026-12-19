#!/bin/bash
# Double-click to check the AI sandbox. If you ask someone for help, send them
# the text this shows.
. "$(dirname "$0")/_common.sh"
ensure_docker
./sandbox doctor
finish $?
