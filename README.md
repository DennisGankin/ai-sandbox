# ai-sandbox

A small, locked-down Linux container for AI coding agents, used from the
desktop app you already have.

AI agents such as Claude Code or Codex run commands and edit files on your
computer. Normally they can reach everything you can: all your files, your
keys, your logins. With ai-sandbox the agent works inside a container instead,
and the only part of your computer it can see is one folder, `SHARED_WITH_AI`.

You keep using the normal app. It connects to the container over SSH, a
standard way to work on another machine, which these apps support out of the
box.

```
 Your computer                               Container "ai-sandbox"
┌────────────────────────────┐              ┌─────────────────────────────┐
│ Claude / ChatGPT / VS Code │ ──── SSH ──► │ the agent runs here:        │
│ (the normal app, your      │              │ commands, file edits,       │
│  normal login)             │              │ installed tools             │
│                            │              │                             │
│ ~/SHARED_WITH_AI  ◄────────┼── shared ───►│ /home/ai/SHARED_WITH_AI     │
│                            │              │                             │
│ everything else            │   invisible  │                             │
└────────────────────────────┘              └─────────────────────────────┘
```

It was made for a workshop for biologists, so it assumes no command-line
experience.

## Status

This is a prototype. Read this table before relying on it.

| | Tested |
| --- | --- |
| macOS, Apple silicon, Docker Desktop | Yes: the full test script, and sessions from the Claude desktop app |
| Windows 10 / 11 | **No.** The Windows scripts were written without a Windows machine |
| Linux, Intel Macs | No |
| ChatGPT / Codex app | Partly, on the same Mac: the app connects and signs in. A full working session has not been checked |
| Google Antigravity | Yes, on the same Mac: the app connects over SSH and works in the sandbox |
| VS Code | No. It documents SSH connections, but nobody has tried it with this |

## What you need

- **Docker.** On macOS and Windows:
  [Docker Desktop](https://www.docker.com/products/docker-desktop/). No Docker
  account is needed; you can skip the sign-in. Check whether its licence terms
  cover your use.
- **An AI app that can connect over SSH**, for example the Claude desktop app.
- About 4 GB of free disk space.

## Set up

1. **Install Docker Desktop** and open it once.
2. **Download this repository** (green *Code* button > *Download ZIP*) and
   unpack it somewhere you will find it again, for example your Documents
   folder.
3. **Open the folder `Mac` or `Windows` and double-click *Set up AI sandbox*.**
   The first run takes a few minutes. At the end it shows the next steps and
   opens the shared folder.

   The first time, your system may refuse to open a downloaded file. On a Mac,
   right-click the file and choose *Open*, or allow it under System Settings >
   Privacy & Security. On Windows, choose *More info* > *Run anyway* if asked.
4. **Add the connection in your app.** The host name is `ai-sandbox`:
   - **Claude desktop:** Code tab > environment selector > *Add SSH
     connection* > `ai-sandbox`. Claude Code is installed in the sandbox
     automatically on first connect.
   - **Google Antigravity:** connect over SSH to the host `ai-sandbox`. The app
     installs what it needs in the sandbox by itself.
   - **VS Code:** with the *Remote - SSH* extension, connect to the host
     `ai-sandbox`.
   - **ChatGPT / Codex app:** Settings > Connections > enable the SSH host
     `ai-sandbox`, then sign in when the app asks. The app does not install its
     agent (Codex) on the other side by itself, so the sandbox comes with it.

On Linux, or if you prefer a terminal, step 3 is `./sandbox setup`.

To check the setup at any time, double-click *Check AI sandbox*. It tests every
part, from Docker to the connection an app would make, and says what to do
about anything that is wrong. If you ask someone for help, send them the text
it shows.

## Daily use

1. Make sure Docker is running. The sandbox starts together with it.
2. Put a **copy** of your project into `SHARED_WITH_AI` in your home folder,
   for example `SHARED_WITH_AI/my-analysis`.
3. In the app, start a session on `ai-sandbox` and open the folder
   `/home/ai/SHARED_WITH_AI/my-analysis`.
4. **Check that the session runs on `ai-sandbox`, not on "Local".** A local
   session runs on your computer without any of this protection, and nothing
   stops you from starting one by mistake.
5. Results appear in the same folder on your computer.

## What the sandbox does and does not protect

| | |
| --- | --- |
| Files on your computer | The agent sees only `SHARED_WITH_AI`, with full read and write access. Everything else is invisible to it. |
| Your keys and logins | None are shared with the sandbox. |
| Administrator rights | None. The agent has no `sudo` and cannot install system packages. |
| Installing software | Works inside its own home folder: Python packages, conda, pixi, uv and similar. |
| Reaching the sandbox | Only from your own computer, and only with a key created for this purpose. |
| Internet | **Open.** The agent needs it to reach the AI service, and it can also send data anywhere else. |

What this means in practice:

- Anything you put into `SHARED_WITH_AI` can be read by the agent, sent to the
  AI provider, changed or deleted. **Copy data in, never move your only copy,**
  and use git inside your projects.
- **Do not put secrets, personal data or anything you are not allowed to share
  into the folder.** The sandbox protects the rest of your computer; it does
  not protect what you hand to the agent.
- The app itself still runs on your computer. Connectors and similar features
  that you switch on in the app are not limited by the sandbox.
- Codex normally adds a sandbox of its own around each command, which also
  blocks the internet. That inner sandbox cannot start inside the container,
  so the setup switches it off (`sandbox_mode = "danger-full-access"` in
  Codex's settings inside the sandbox). Codex then has the same limits as any
  other agent here: the container, with open internet.
- On macOS and Windows, Docker runs containers inside a virtual machine. On
  Linux a container shares the system kernel with your computer, which is a
  weaker barrier.

No guarantees; use at your own risk.

## How it works

*Set up AI sandbox* does four things:

1. Builds a small Linux image (Debian with git, Python and an SSH server) and
   starts it as a container named `ai-sandbox`, with no administrator rights
   inside and reachable only from your own computer (`127.0.0.1`, port 2222).
2. Creates an SSH key that is used only for this sandbox, in `~/.ai-sandbox`.
3. Shares the folder `SHARED_WITH_AI` from your home folder with the container.
4. Adds a host named `ai-sandbox` to your SSH configuration (`~/.ssh/config`),
   so that apps can find it. A copy of the previous file is kept as
   `config.before-ai-sandbox`, and the rest of the file is left as it was.

Tools the agent installs, and the agent itself, live on a separate disk inside
Docker and survive restarts and updates.

## Remove it

Double-click *Remove AI sandbox*, or run `./sandbox uninstall`. This removes
the container, its disk, the key and the entry in your SSH configuration. Your
folder `SHARED_WITH_AI` is kept.

## Commands

Everything the double-click files do, and a bit more, is available in a
terminal. On Windows, type `.\sandbox.cmd` instead of `./sandbox`.

```
./sandbox setup      set up or repair the sandbox
./sandbox codex      install Codex in the sandbox again (setup already does it)
./sandbox doctor     check everything and say what is wrong, if anything
./sandbox status     one line: running or not
./sandbox start      start the sandbox
./sandbox stop       stop it; installed tools and settings are kept
./sandbox shell      open a terminal inside the sandbox
./sandbox update     rebuild with the newest base system; the home folder is kept
./sandbox uninstall  remove everything except SHARED_WITH_AI
```

System packages cannot be installed from inside. To add one, add it to the
`Dockerfile` and run `./sandbox update`.

## Settings

Environment variables, set before running setup:

| Variable | Default | Meaning |
| --- | --- | --- |
| `AI_SANDBOX_SHARED` | `~/SHARED_WITH_AI` | The folder shared with the sandbox |
| `AI_SANDBOX_PORT` | `2222` | Local port of the sandbox's SSH server |
| `AI_SANDBOX_CONF` | `~/.ai-sandbox` | Where the sandbox key is kept |
| `AI_SANDBOX_SSH_CONFIG` | `~/.ssh/config` | SSH configuration file to add the host to |
| `AI_SANDBOX_CODEX` | `yes` | Set to `no` to leave out Codex (saves about 0.5 GB; the ChatGPT app then cannot use the sandbox) |
| `AI_SANDBOX_NAME` | `ai-sandbox` | Name of the container and of the SSH host; change it to run a second sandbox |

## Tests

```
tests/smoke.sh
```

Runs on macOS and Linux. It sets up a separate test sandbox in a temporary
folder (own name, port, key and SSH configuration), checks about 50 things
(connection, file sharing, isolation, refused logins, stop and start,
uninstall) and removes it again. A sandbox you already use is not touched.

There is no test script for Windows yet. There, *Check AI sandbox* is the
check.

## Files

| | |
| --- | --- |
| `Mac/`, `Windows/` | The files to double-click |
| `sandbox` | The script behind them, for macOS and Linux |
| `sandbox.ps1`, `sandbox.cmd` | The same for Windows |
| `Dockerfile`, `sshd_config`, `entrypoint.sh`, `codex-helper.sh` | What the container consists of |
| `tests/smoke.sh` | The test script |

## Licence

MIT, see [LICENSE](LICENSE).
