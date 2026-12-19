#!/usr/bin/env bash
# Smoke test for ai-sandbox on macOS and Linux.
#
# Builds a separate test sandbox (own name, port, key, SSH config and shared
# folder, all in a temporary directory), checks that it works and that it is
# isolated, and removes it again. A sandbox you already use is not touched.
#
#   tests/smoke.sh            run all tests
#   KEEP=1 tests/smoke.sh     keep the test sandbox afterwards, for debugging
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/ai-sandbox-test.XXXXXX")"
WORK="$(cd "$WORK" && pwd -P)"

export AI_SANDBOX_NAME="ai-sandbox-test"
export AI_SANDBOX_IMAGE="ai-sandbox:test"
export AI_SANDBOX_PORT="${AI_SANDBOX_TEST_PORT:-2299}"
export AI_SANDBOX_CONF="$WORK/conf"
export AI_SANDBOX_SHARED="$WORK/shared"
export AI_SANDBOX_SSH_CONFIG="$WORK/ssh_config"
# Codex is a 0.5 GB download; test it only when asked: CODEX=1 tests/smoke.sh
if [ "${CODEX:-0}" = "1" ]; then export AI_SANDBOX_CODEX=yes; else export AI_SANDBOX_CODEX=no; fi

NAME="$AI_SANDBOX_NAME"
PORT="$AI_SANDBOX_PORT"
CFG="$AI_SANDBOX_SSH_CONFIG"
SHARED="$AI_SANDBOX_SHARED"
LOG="$WORK/last.log"
SANDBOX="$ROOT/sandbox"

PASSED=0
FAILED=0

cleanup() {
  if [ "${KEEP:-0}" = "1" ]; then
    echo "Kept the test sandbox. Files: $WORK"
    return
  fi
  "$SANDBOX" uninstall >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

# t "description" command...   passes when the command succeeds
t() {
  local desc="$1"; shift
  if "$@" >"$LOG" 2>&1; then
    PASSED=$((PASSED + 1)); echo "ok      $desc"
  else
    FAILED=$((FAILED + 1)); echo "FAILED  $desc"; sed 's/^/        | /' "$LOG" | tail -n 15
  fi
}
# Run a command inside the sandbox, the way an app would.
S() { ssh -n -F "$CFG" -o BatchMode=yes -o ConnectTimeout=10 "$NAME" "$@"; }
# Succeeds when the command fails.
not() { ! "$@"; }
# A direct connection that ignores the SSH config, to try logins that must be refused.
raw_ssh() {
  ssh -n -F /dev/null -p "$PORT" -o BatchMode=yes -o ConnectTimeout=10 \
    -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes \
    -o UserKnownHostsFile="$AI_SANDBOX_CONF/known_hosts" "$@"
}
refused() { local out; out="$("$@" 2>&1)" && return 1; echo "$out"; echo "$out" | grep -q "Permission denied"; }

echo "ai-sandbox smoke test ($(uname -s) $(uname -m)), files in $WORK"
echo

# An SSH config that already has content: setup must keep it.
cat > "$CFG" <<'EOC'
Host existing-server
    HostName example.org
    User someone

Host *
    ServerAliveInterval 60
    User wrong-user
    Port 22
EOC
cp "$CFG" "$WORK/ssh_config.orig"

# --- scripts ---
t "sandbox script has no syntax errors"        bash -n "$SANDBOX"
t "entrypoint has no syntax errors"            bash -n "$ROOT/entrypoint.sh"
doctor_before() { "$SANDBOX" doctor; [ $? -eq 1 ]; }
t "doctor reports a problem before setup"      doctor_before

# --- setup ---
t "setup succeeds"                             "$SANDBOX" setup
t "doctor finds no problems"                   "$SANDBOX" doctor
t "status reports a working connection"        sh -c "'$SANDBOX' status | grep -q 'SSH connection works'"

# --- connection ---
t "login as user ai"                           sh -c "[ \"\$(ssh -n -F '$CFG' -o BatchMode=yes $NAME whoami)\" = ai ]"
host_is() { [ "$(S hostname)" = "$NAME" ]; }
t "host name inside is $NAME"                  host_is
sftp_roundtrip() {
  echo "sftp test" > "$WORK/up.txt"
  printf 'put %s /home/ai/up.txt\nget /home/ai/up.txt %s\nrm /home/ai/up.txt\n' "$WORK/up.txt" "$WORK/down.txt" \
    | sftp -q -b - -F "$CFG" "$NAME" && cmp "$WORK/up.txt" "$WORK/down.txt"
}
t "file transfer (SFTP) works"                 sftp_roundtrip
home_exec() { S 'printf "#!/bin/sh\necho ran\n" > ~/x.sh && chmod +x ~/x.sh && ~/x.sh && rm ~/x.sh' | grep -q ran; }
t "programs in the home folder can run"        home_exec
home_space() { [ "$(S 'df -Pk /home/ai | tail -n 1' | awk '{print int($4/1024)}')" -ge 1024 ]; }
t "at least 1 GB free in the home folder"      home_space
t "git and python are installed"               S 'git --version && python3 --version'
t "~/.local/bin is on the PATH of a login shell" S 'bash -lc "echo \$PATH" | grep -q /home/ai/.local/bin'

if [ "${CODEX:-0}" = "1" ]; then
  t "Codex is installed and on the PATH of a login shell" S 'bash -lc "codex --version"'
  t "Codex is told not to use its inner sandbox"  S 'grep -q "^sandbox_mode = \"danger-full-access\"" ~/.codex/config.toml'
fi

# --- shared folder ---
in_to_out() { S 'echo from-inside > SHARED_WITH_AI/a.txt' && [ "$(cat "$SHARED/a.txt")" = "from-inside" ]; }
t "file written inside appears outside"        in_to_out
out_to_in() { echo from-outside > "$SHARED/b.txt" && [ "$(S cat SHARED_WITH_AI/b.txt)" = "from-outside" ]; }
t "file written outside appears inside"        out_to_in
edit_inside() { S 'echo more >> SHARED_WITH_AI/b.txt && rm SHARED_WITH_AI/a.txt' && [ ! -e "$SHARED/a.txt" ] && grep -q more "$SHARED/b.txt"; }
t "files from outside can be changed and deleted inside" edit_inside
edit_outside() { echo x >> "$SHARED/b.txt" && rm "$SHARED/b.txt"; }
t "files from inside can be changed and deleted outside" edit_outside

# --- isolation ---
only_expected_mounts() {
  local m
  m="$(docker inspect -f '{{range .Mounts}}{{if eq .Type "bind"}}{{.Destination}}:{{.RW}} {{end}}{{end}}' "$NAME" | tr ' ' '\n' | sort | tr '\n' ' ')"
  echo "bind mounts: $m"
  [ "$m" = " /etc/ssh/authorized_keys:false /home/ai/SHARED_WITH_AI:true " ] || [ "$m" = "/etc/ssh/authorized_keys:false /home/ai/SHARED_WITH_AI:true " ]
}
t "only the shared folder and the login key come from this computer" only_expected_mounts
t "home folders of this computer are not visible" S 'test ! -e /Users && test ! -e /host_mnt && test ! -e /mnt/c && test ! -e /run/host-services'
t "Docker itself is not reachable from inside"  S 'test ! -e /var/run/docker.sock'
t "login key cannot be changed from inside"     not S 'echo x >> /etc/ssh/authorized_keys/ai'
t "identity key of the sandbox cannot be read"  not S 'cat /etc/ssh/hostkeys/ssh_host_ed25519_key'
t "user is not root"                            S 'test "$(id -u)" != 0'
t "no sudo"                                     not S 'command -v sudo'
t "no capabilities"                             S 'grep -q "^CapEff:.0000000000000000" /proc/self/status'
t "cannot gain privileges (no-new-privileges)"  S 'grep -q "^NoNewPrivs:.1" /proc/self/status'
t "cannot install system packages"              not S 'apt-get install -y cowsay'
t "cannot write outside home"                   not S 'touch /usr/local/bin/x || touch /etc/x'
port_local() { [ "$(docker port "$NAME" 22/tcp)" = "127.0.0.1:$PORT" ]; }
t "reachable only from this computer"           port_local

# --- logins that must be refused ---
ssh-keygen -q -t ed25519 -N "" -f "$WORK/wrong_key" >/dev/null 2>&1
t "password login is refused"                   refused raw_ssh -o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive ai@127.0.0.1 true
t "login with another key is refused"           refused raw_ssh -i "$WORK/wrong_key" ai@127.0.0.1 true
t "login as root is refused"                    refused raw_ssh -i "$AI_SANDBOX_CONF/id_ed25519" root@127.0.0.1 true
t "the right key still works (control)"         raw_ssh -i "$AI_SANDBOX_CONF/id_ed25519" ai@127.0.0.1 true

# --- lifecycle ---
S 'echo keep-me > ~/keep.txt' >/dev/null 2>&1
t "stop"                                        "$SANDBOX" stop
t "connection fails while stopped"              not S true
t "start"                                       "$SANDBOX" start
kept() { [ "$(S cat keep.txt)" = "keep-me" ]; }
t "home folder survives stop and start"         kept
t "setup can run a second time"                 "$SANDBOX" setup
t "home folder survives a second setup"         kept
t "doctor still finds no problems"              "$SANDBOX" doctor
one_block() { [ "$(grep -c '^Host ai-sandbox-test$' "$CFG")" = "1" ]; }
t "SSH config has the entry exactly once"       one_block
rest_kept() { sed -n '/^# <<< /,$p' "$CFG" | sed '1d' | sed -e '/./,$!d' | cmp - "$WORK/ssh_config.orig"; }
t "the rest of the SSH config is unchanged"     rest_kept
t "a backup of the SSH config exists"           cmp "$CFG.before-ai-sandbox" "$WORK/ssh_config.orig"
port_taken() { local out; out="$(AI_SANDBOX_NAME=ai-sandbox-test2 "$SANDBOX" doctor 2>&1)"; echo "$out"; echo "$out" | grep -q "Port $PORT is used"; }
t "doctor notices a port that is already taken" port_taken

# --- uninstall ---
if [ "${KEEP:-0}" != "1" ]; then
  echo data > "$SHARED/my-data.txt"
  t "uninstall"                                 "$SANDBOX" uninstall
  t "container is gone"                         not docker container inspect "$NAME"
  t "sandbox disks are gone"                    not docker volume inspect "$NAME-home" "$NAME-hostkeys"
  t "SSH config is back to the original"        cmp "$CFG" "$WORK/ssh_config.orig"
  t "key folder is gone"                        test ! -e "$AI_SANDBOX_CONF"
  t "shared folder and its files are kept"      test -f "$SHARED/my-data.txt"
fi

echo
echo "$PASSED passed, $FAILED failed"
[ "$FAILED" -eq 0 ]
