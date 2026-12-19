# ai-sandbox for Windows: run AI agents in a container and connect to it from
# your normal desktop app over SSH. The container sees one folder: SHARED_WITH_AI.
#
#   .\sandbox.cmd setup      build the sandbox, create the key and the SSH host entry
#   .\sandbox.cmd start      start the sandbox
#   .\sandbox.cmd stop       stop the sandbox (everything is kept)
#   .\sandbox.cmd status     show whether it runs and whether SSH works
#   .\sandbox.cmd shell      open a terminal inside the sandbox
#   .\sandbox.cmd codex      install OpenAI's Codex in the sandbox and sign in (for the ChatGPT app)
#   .\sandbox.cmd doctor     check the whole setup and say what is wrong, if anything
#   .\sandbox.cmd update     rebuild the image, keep installed tools and settings
#   .\sandbox.cmd uninstall  remove the sandbox and its disk (SHARED_WITH_AI is kept)
#
# Works with Windows PowerShell 5.1 (included in Windows 10 and 11) and newer.
# Keep this file plain ASCII: Windows PowerShell 5.1 misreads other characters.

param(
    [Parameter(Position = 0)]
    [string]$Command = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function Get-Setting([string]$EnvName, [string]$Default) {
    $v = [Environment]::GetEnvironmentVariable($EnvName)
    if ([string]::IsNullOrEmpty($v)) { return $Default }
    return $v
}

$OnWindows  = ($env:OS -eq 'Windows_NT')
$UserHome   = if ($OnWindows) { $env:USERPROFILE } else { $HOME }
$ScriptDir  = Split-Path -Parent $MyInvocation.MyCommand.Path

$Name       = Get-Setting 'AI_SANDBOX_NAME'  'ai-sandbox'
$Image      = Get-Setting 'AI_SANDBOX_IMAGE' 'ai-sandbox:local'
$HomeVolume = "$Name-home"
$KeysVolume = "$Name-hostkeys"
$ConfDir    = Get-Setting 'AI_SANDBOX_CONF'       (Join-Path $UserHome '.ai-sandbox')
$SharedDir  = Get-Setting 'AI_SANDBOX_SHARED'     (Join-Path $UserHome 'SHARED_WITH_AI')
$SshConfig  = Get-Setting 'AI_SANDBOX_SSH_CONFIG' (Join-Path (Join-Path $UserHome '.ssh') 'config')
$Port       = [int](Get-Setting 'AI_SANDBOX_PORT' '2222')

$Key        = Join-Path $ConfDir 'id_ed25519'
$KnownHosts = Join-Path $ConfDir 'known_hosts'
$AuthDir    = Join-Path $ConfDir 'authorized_keys.d'
$BeginMark  = "# >>> $Name >>>"
$EndMark    = "# <<< $Name <<<"
$Me         = if ($OnWindows) { '.\sandbox.cmd' } else { './sandbox.ps1' }

function Say([string]$Text) { Write-Host $Text }
function Fail([string]$Text) { Write-Host "Error: $Text" -ForegroundColor Red; exit 1 }

# Run a program quietly. Returns its exit code and its output as text.
# (Windows PowerShell 5.1 turns anything a program prints as an error message
# into a script error when $ErrorActionPreference is 'Stop', so switch that off
# while the program runs.)
function Run([string]$Exe, [string[]]$Arguments) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lines = & $Exe @Arguments 2>&1 | ForEach-Object { "$_" }
        $code = $LASTEXITCODE
    } catch {
        $lines = @("$_")
        $code = 127
    } finally {
        $ErrorActionPreference = $old
    }
    return New-Object PSObject -Property @{ Code = $code; Out = (@($lines) -join "`n").Trim() }
}
function Works([string]$Exe, [string[]]$Arguments) { return ((Run $Exe $Arguments).Code -eq 0) }
function Has-Program([string]$Exe) { return [bool](Get-Command $Exe -ErrorAction SilentlyContinue) }

# Text files for OpenSSH: no byte-order mark, Unix line ends.
function Write-Plain([string]$Path, [string]$Text) {
    [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}
# Paths in the SSH config: forward slashes, and quotes in case of spaces.
function Ssh-Path([string]$Path) { return '"' + ($Path -replace '\\', '/') + '"' }

function Need-Docker {
    if (-not (Has-Program 'docker')) { Fail 'Docker is not installed. Install Docker Desktop first.' }
    if (-not (Works 'docker' @('info'))) { Fail 'Docker is installed but not running. Start Docker Desktop and try again.' }
    if ((Run 'docker' @('info', '-f', '{{.OSType}}')).Out -ne 'linux') {
        Fail 'Docker is set to Windows containers. Right-click the Docker icon and choose "Switch to Linux containers".'
    }
}
function Need-Ssh {
    if (-not (Has-Program 'ssh')) {
        Fail 'The OpenSSH client is missing. Add it in Settings > System > Optional features > OpenSSH Client.'
    }
}

function Container-Exists  { return (Works 'docker' @('container', 'inspect', $Name)) }
function Container-Running { return ((Run 'docker' @('container', 'inspect', '-f', '{{.State.Running}}', $Name)).Out -eq 'true') }

function Port-InUse {
    $client = New-Object System.Net.Sockets.TcpClient
    try { $client.Connect('127.0.0.1', $Port); return $true }
    catch { return $false }
    finally { $client.Close() }
}

function Build-Image([switch]$Pull) {
    Say 'Building the sandbox image (the first time takes a few minutes)...'
    $a = @('build', '--quiet', '--build-arg', 'AI_UID=1000', '-t', $Image)
    if ($Pull) { $a += '--pull' }
    $a += $ScriptDir
    $r = Run 'docker' $a
    if ($r.Code -ne 0) { Fail "Building the image failed:`n$($r.Out)" }
}

function Make-Key {
    New-Item -ItemType Directory -Force -Path $ConfDir, $AuthDir | Out-Null
    if (-not (Test-Path $Key)) {
        # A key used only for this sandbox. No passphrase, so apps can connect
        # without asking; it gives access to nothing but the local container.
        # It is created inside a throw-away container, because passing an empty
        # passphrase to ssh-keygen is unreliable across PowerShell versions.
        $r = Run 'docker' @('run', '--rm', '--entrypoint', 'sh', '-v', "${ConfDir}:/k", $Image,
            '-c', "ssh-keygen -q -t ed25519 -N '' -C ai-sandbox-client -f /k/id_ed25519")
        if ($r.Code -ne 0 -or -not (Test-Path $Key)) { Fail "Creating the login key failed:`n$($r.Out)" }
    }
    if ($OnWindows) {
        # OpenSSH refuses a private key that other users can read.
        $who = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
        Run 'icacls' @($Key, '/inheritance:r', '/grant:r', "${who}:F") | Out-Null
    }
    Copy-Item -Force "$Key.pub" (Join-Path $AuthDir 'ai')
}

function Create-Container {
    New-Item -ItemType Directory -Force -Path $SharedDir | Out-Null
    $r = Run 'docker' @('run', '-d',
        '--name', $Name,
        '--hostname', $Name,
        '--restart', 'unless-stopped',
        '--security-opt', 'no-new-privileges',
        '--cap-drop', 'ALL',
        '--cap-add', 'CHOWN', '--cap-add', 'DAC_OVERRIDE', '--cap-add', 'FOWNER',
        '--cap-add', 'SETUID', '--cap-add', 'SETGID', '--cap-add', 'SYS_CHROOT',
        '--cap-add', 'NET_BIND_SERVICE', '--cap-add', 'AUDIT_WRITE', '--cap-add', 'KILL',
        '-p', "127.0.0.1:${Port}:22",
        '-v', "${HomeVolume}:/home/ai",
        '-v', "${KeysVolume}:/etc/ssh/hostkeys",
        '-v', "${AuthDir}:/etc/ssh/authorized_keys:ro",
        '-v', "${SharedDir}:/home/ai/SHARED_WITH_AI",
        $Image)
    if ($r.Code -ne 0) { Fail "Starting the sandbox failed:`n$($r.Out)" }
}

function Wait-ForSshd {
    for ($i = 0; $i -lt 30; $i++) {
        if ((Works 'docker' @('exec', $Name, 'test', '-f', '/etc/ssh/hostkeys/ssh_host_ed25519_key.pub')) -and
            (Works 'docker' @('exec', $Name, 'pgrep', '-x', 'sshd'))) { return }
        Start-Sleep -Seconds 1
    }
    Fail "The sandbox did not start. See: docker logs $Name"
}

function Get-HostKey {
    # "ssh-ed25519 AAAA..." without the comment
    $r = Run 'docker' @('exec', $Name, 'cat', '/etc/ssh/hostkeys/ssh_host_ed25519_key.pub')
    if ($r.Code -ne 0) { return '' }
    $parts = $r.Out -split '\s+'
    if ($parts.Count -lt 2) { return '' }
    return "$($parts[0]) $($parts[1])"
}

function Write-KnownHosts {
    # Take the host key straight from the container, so the first connection
    # needs no "are you sure?" question and cannot be answered wrongly.
    Write-Plain $KnownHosts ("[127.0.0.1]:{0} {1}`n" -f $Port, (Get-HostKey))
}

function Host-Block {
    return @(
        $BeginMark,
        "Host $Name",
        '    HostName 127.0.0.1',
        "    Port $Port",
        '    User ai',
        "    IdentityFile $(Ssh-Path $Key)",
        '    IdentitiesOnly yes',
        "    UserKnownHostsFile $(Ssh-Path $KnownHosts)",
        '    StrictHostKeyChecking yes',
        '    ForwardAgent no',
        $EndMark
    )
}

# The lines of the SSH config without our block and without leading empty lines.
function Config-WithoutBlock {
    if (-not (Test-Path $SshConfig)) { return @() }
    $text = [System.IO.File]::ReadAllText($SshConfig)
    $keep = New-Object System.Collections.Generic.List[string]
    $skip = $false
    foreach ($line in ($text -split "`r?`n")) {
        if ($line -eq $BeginMark) { $skip = $true; continue }
        if ($line -eq $EndMark)   { $skip = $false; continue }
        if (-not $skip) { $keep.Add($line) }
    }
    while ($keep.Count -gt 0 -and $keep[0].Trim() -eq '') { $keep.RemoveAt(0) }
    while ($keep.Count -gt 0 -and $keep[$keep.Count - 1].Trim() -eq '') { $keep.RemoveAt($keep.Count - 1) }
    return $keep.ToArray()
}

function Write-SshConfig {
    $dir = Split-Path -Parent $SshConfig
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $backup = "$SshConfig.before-ai-sandbox"
    if ((Test-Path $SshConfig) -and -not (Test-Path $backup)) { Copy-Item $SshConfig $backup }
    # Our entry goes first, so general settings further down cannot override it.
    $rest = @(Config-WithoutBlock)
    $lines = @(Host-Block)
    if ($rest.Count -gt 0) { $lines += ''; $lines += $rest }
    Write-Plain $SshConfig (($lines -join "`n") + "`n")
}

function Remove-SshConfig {
    if (-not (Test-Path $SshConfig)) { return }
    $rest = @(Config-WithoutBlock)
    if ($rest.Count -gt 0) { Write-Plain $SshConfig (($rest -join "`n") + "`n") }
    else { Write-Plain $SshConfig '' }
}

# Run a command inside the sandbox, the way an app would.
function In-Sandbox([string]$RemoteCommand) {
    return Run 'ssh' @('-n', '-F', $SshConfig, '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=5', $Name, $RemoteCommand)
}
function Ssh-Works { return ((In-Sandbox 'true').Code -eq 0) }

function Cmd-Setup([switch]$Pull) {
    Need-Docker
    Need-Ssh
    Build-Image -Pull:$Pull
    Make-Key
    if (Container-Exists) { Run 'docker' @('rm', '-f', $Name) | Out-Null }
    if (Port-InUse) {
        Fail "Port $Port on this computer is used by another program. Pick another one: set AI_SANDBOX_PORT=2223 and run setup again."
    }
    Create-Container
    Wait-ForSshd
    Write-KnownHosts
    Write-SshConfig
    if (Ssh-Works) {
        Say ''
        Say 'The sandbox is running.'
        Say "  Shared folder on this computer:  $SharedDir"
        Say '  Same folder inside the sandbox:  /home/ai/SHARED_WITH_AI'
        Say "  SSH host name for your apps:     $Name"
        Say ''
        Say "In your AI app, add an SSH connection to the host `"$Name`" and open"
        Say 'a project folder under /home/ai/SHARED_WITH_AI.'
    } else {
        Fail "The sandbox runs, but the SSH connection failed. Run: $Me doctor"
    }
}

function Cmd-Start {
    Need-Docker
    if (-not (Container-Exists)) { Fail "The sandbox is not set up yet. Run: $Me setup" }
    Run 'docker' @('start', $Name) | Out-Null
    Wait-ForSshd
    Say 'The sandbox is running.'
}

function Cmd-Stop {
    Need-Docker
    if (-not (Container-Exists)) { Say 'The sandbox is not set up.'; return }
    Run 'docker' @('stop', $Name) | Out-Null
    Say 'The sandbox is stopped. Installed tools and settings are kept.'
}

function Cmd-Status {
    Need-Docker
    if (-not (Container-Exists)) { Say "Not set up. Run: $Me setup"; return }
    if (Container-Running) {
        if (Ssh-Works) { Say "Running, SSH connection works (host: $Name)." }
        else { Say "Running, but the SSH connection fails. Run: $Me doctor" }
    } else {
        Say "Stopped. Run: $Me start"
    }
    Say "Shared folder: $SharedDir"
}

function Cmd-Shell {
    Need-Ssh
    & ssh -F $SshConfig $Name
    exit $LASTEXITCODE
}

function Cmd-Uninstall {
    Need-Docker
    Run 'docker' @('rm', '-f', $Name) | Out-Null
    Run 'docker' @('volume', 'rm', $HomeVolume, $KeysVolume) | Out-Null
    Run 'docker' @('image', 'rm', $Image) | Out-Null
    Remove-SshConfig
    if (Test-Path $ConfDir) { Remove-Item -Recurse -Force $ConfDir }
    Say "The sandbox is removed. Your folder $SharedDir was not touched."
}

function Cmd-Codex {
    Need-Docker
    Need-Ssh
    if (-not (Container-Running)) { Fail "The sandbox is not running. Run: $Me setup" }
    if (-not (Ssh-Works)) { Fail "The SSH connection fails. Run: $Me doctor" }
    if ((In-Sandbox 'test -x /usr/local/bin/ai-sandbox-codex').Code -ne 0) {
        Fail "This sandbox was set up with an older version. Run $Me setup once, then try again."
    }
    Say "Installing Codex inside the sandbox (OpenAI's official installer, about 0.5 GB)..."
    $r = In-Sandbox 'ai-sandbox-codex install'
    if ($r.Out) { Say $r.Out }
    if ($r.Code -ne 0) { Fail 'Installing Codex failed, see the text above.' }

    if ((In-Sandbox 'ai-sandbox-codex status').Code -eq 0) {
        Say 'Codex is already signed in.'
    } else {
        Say ''
        Say 'Now sign in. A web address and a code appear below: open the address in'
        Say 'your browser, log in to ChatGPT and type in the code.'
        Say ''
        & ssh -t -F $SshConfig $Name 'ai-sandbox-codex login'
        if ($LASTEXITCODE -ne 0) {
            Say ''
            Say 'Signing in did not work. Device code login may be switched off for your'
            Say 'account: in ChatGPT, open Settings > Security and enable it, then run this again.'
            exit 1
        }
    }
    Say ''
    Say 'Codex is ready. In the ChatGPT app, open Settings > Connections, enable the'
    Say "host `"$Name`" and choose a folder under /home/ai/SHARED_WITH_AI."
}

# --- doctor -------------------------------------------------------------------

$script:Problems = 0
$script:Warnings = 0
function D-Ok([string]$Text)   { Say "  ok       $Text" }
function D-Hint([string[]]$Hints) { foreach ($h in $Hints) { if ($h) { Say "           -> $h" } } }
function D-Bad([string]$Text, [string[]]$Hints = @())  { Say "  PROBLEM  $Text"; D-Hint $Hints; $script:Problems++ }
function D-Warn([string]$Text, [string[]]$Hints = @()) { Say "  warning  $Text"; D-Hint $Hints; $script:Warnings++ }
function D-Summary {
    Say ''
    if ($script:Problems -gt 0) {
        Say "$($script:Problems) problem(s) found. Fix the first one and run $Me doctor again."
        exit 1
    } elseif ($script:Warnings -gt 0) {
        Say "The sandbox works. $($script:Warnings) warning(s), see above."
    } else {
        Say 'Everything looks fine.'
    }
    exit 0
}

function Cmd-Doctor {
    Say 'ai-sandbox doctor'
    $osText = if ($OnWindows) { "Windows $([Environment]::OSVersion.Version) $($env:PROCESSOR_ARCHITECTURE)" } else { 'not Windows' }
    Say "  system   $osText, PowerShell $($PSVersionTable.PSVersion)"
    Say ''

    # 1. Programs on this computer
    if (Has-Program 'ssh') { D-Ok 'SSH client is installed' }
    else { D-Bad 'The OpenSSH client is missing' @('Add it in Settings > System > Optional features > OpenSSH Client.') }

    if (-not (Has-Program 'docker')) {
        D-Bad 'Docker is not installed' @('Install Docker Desktop: https://www.docker.com/products/docker-desktop/')
        D-Summary
    }
    if (-not (Works 'docker' @('info'))) {
        D-Bad 'Docker is installed but not running' @('Start Docker Desktop, wait until it says it is running, then run this again.')
        D-Summary
    }
    D-Ok "Docker is running (version $((Run 'docker' @('version', '-f', '{{.Server.Version}}')).Out))"
    if ((Run 'docker' @('info', '-f', '{{.OSType}}')).Out -ne 'linux') {
        D-Bad 'Docker is set to Windows containers' @('Right-click the Docker icon and choose "Switch to Linux containers".')
        D-Summary
    }

    try {
        $drive = New-Object System.IO.DriveInfo ([System.IO.Path]::GetPathRoot($UserHome))
        $free = [int][Math]::Floor($drive.AvailableFreeSpace / 1GB)
        if ($free -lt 3) { D-Warn "Only $free GB free on this computer" @('The sandbox needs about 3 GB. Free some space.') }
        else { D-Ok "Free disk space on this computer: $free GB" }
    } catch { D-Warn 'Could not read the free disk space on this computer' }

    # 2. The sandbox itself
    if (-not (Container-Exists)) {
        if (Port-InUse) { D-Warn "Port $Port is used by another program" @('Set AI_SANDBOX_PORT=2223 before running setup.') }
        D-Bad 'The sandbox is not set up' @("Run: $Me setup")
        D-Summary
    }
    if (-not (Container-Running)) {
        D-Bad 'The sandbox is stopped' @("Run: $Me start")
        D-Summary
    }
    D-Ok 'The sandbox is running'

    $portLine = @((Run 'docker' @('port', $Name, '22/tcp')).Out -split "`n")[0].Trim()
    if ($portLine -eq "127.0.0.1:$Port") { D-Ok "Reachable only from this computer ($portLine)" }
    elseif ($portLine -like '127.0.0.1:*') { D-Warn "The sandbox listens on $portLine, but this script expects port $Port" @("Run: $Me setup") }
    else { D-Bad "The sandbox is reachable from the network ($portLine)" @("Run: $Me setup") }

    # 3. What the sandbox can see of this computer
    $extra = $false
    $mounts = (Run 'docker' @('inspect', '-f', '{{range .Mounts}}{{.Type}}|{{.Source}}|{{.Destination}}|{{.RW}};{{end}}', $Name)).Out
    foreach ($m in ($mounts -split ';')) {
        $f = $m.Trim() -split '\|'
        if ($f.Count -lt 4 -or $f[0] -ne 'bind') { continue }
        if ($f[2] -eq '/home/ai/SHARED_WITH_AI') { D-Ok "Shared folder: $SharedDir" }
        elseif ($f[2] -eq '/etc/ssh/authorized_keys') {
            if ($f[3] -ne 'false') { D-Bad 'The login key folder is writable from inside the sandbox' @("Run: $Me setup") }
        } else {
            $extra = $true
            D-Bad "The sandbox can also see: $($f[1])" @("This was not created by this script. Run: $Me setup")
        }
    }
    if (-not $extra) { D-Ok 'Nothing else from this computer is visible inside' }

    # 4. Keys and SSH settings
    if (-not (Test-Path $Key) -or -not (Test-Path "$Key.pub")) {
        D-Bad "The login key is missing ($Key)" @("Run: $Me setup")
        D-Summary
    }
    $authFile = Join-Path $AuthDir 'ai'
    if ((Test-Path $authFile) -and ((Get-Content -Raw "$Key.pub") -eq (Get-Content -Raw $authFile))) { D-Ok 'Login key is in place' }
    else { D-Bad 'The sandbox does not know the login key' @("Run: $Me setup") }

    $hasBlock = (Test-Path $SshConfig) -and (@([System.IO.File]::ReadAllText($SshConfig) -split "`r?`n") -contains $BeginMark)
    if ($hasBlock -and (Has-Program 'ssh')) {
        $g = "`n" + (Run 'ssh' @('-F', $SshConfig, '-G', $Name)).Out.ToLower() + "`n"
        $g = $g -replace "`r", ''
        if ($g.Contains("`nuser ai`n") -and $g.Contains("`nhostname 127.0.0.1`n") -and $g.Contains("`nport $Port`n")) {
            D-Ok "SSH host entry `"$Name`" is in $SshConfig"
        } else {
            D-Bad "The SSH settings in $SshConfig do not give the expected `"$Name`" entry" @("Run: $Me setup (it moves the entry to the top)", "If it stays, send the output of: ssh -G $Name")
        }
    } else {
        D-Bad "The SSH host entry `"$Name`" is missing in $SshConfig" @("Run: $Me setup")
    }

    $keyNow = Get-HostKey
    $keyKnown = ''
    if (Test-Path $KnownHosts) {
        $p = ([System.IO.File]::ReadAllText($KnownHosts)).Trim() -split '\s+'
        if ($p.Count -ge 3) { $keyKnown = "$($p[1]) $($p[2])" }
    }
    if ($keyNow -and ($keyNow -eq $keyKnown)) { D-Ok 'The identity of the sandbox is known' }
    else { D-Bad 'The identity of the sandbox changed since setup' @("Run: $Me setup") }

    # 5. The connection, as an app would use it
    $login = In-Sandbox 'true'
    if ($login.Code -ne 0) {
        $hints = @("Run: $Me setup", "If it still fails, send the output of: ssh -v $Name")
        if ($login.Out -match 'UNPROTECTED PRIVATE KEY|bad permissions') {
            $hints = @("Windows lets other users read the key file $Key.", "Run: $Me setup (it repairs the permissions)")
        } elseif ($login.Out -match 'Bad owner or permissions') {
            $hints = @("Windows reports wrong permissions on $SshConfig.", 'Open the file properties > Security and remove all users except yourself, SYSTEM and Administrators.')
        }
        D-Bad "The SSH connection fails: $(@($login.Out -split "`n")[-1])" $hints
        D-Summary
    }
    D-Ok 'SSH connection works'

    $uid = (In-Sandbox 'id -u').Out
    $nnp = (In-Sandbox 'grep -c ^NoNewPrivs:.1 /proc/self/status').Out
    if ($uid -ne '0' -and $nnp -eq '1') { D-Ok 'The agent has no administrator rights inside the sandbox' }
    else { D-Bad 'The agent could get administrator rights inside the sandbox' @("Run: $Me setup") }

    $probe = ".ai-sandbox-check-$PID"
    $probePath = Join-Path $SharedDir $probe
    if (((In-Sandbox "touch SHARED_WITH_AI/$probe").Code -eq 0) -and (Test-Path $probePath)) {
        D-Ok 'Files written in the sandbox appear in the shared folder'
    } else {
        D-Bad 'The shared folder does not work' @("In Docker Desktop, check Settings > Resources > File sharing includes $SharedDir", "Then run: $Me setup")
    }
    if (Test-Path $probePath) { Remove-Item -Force $probePath -ErrorAction SilentlyContinue }

    $df = @((In-Sandbox 'df -Pk /home/ai').Out -split "`n")[-1].Trim() -split '\s+'
    if ($df.Count -ge 4 -and $df[3] -match '^\d+$') {
        $freeIn = [int][Math]::Floor([double]$df[3] / 1MB)
        if ($freeIn -lt 2) { D-Warn "Only $freeIn GB free inside the sandbox" @('Apps need about 1 GB to install their agent. Free space in Docker Desktop.') }
        else { D-Ok "Free disk space inside the sandbox: $freeIn GB" }
    }

    if ((In-Sandbox 'curl -sS -o /dev/null -m 8 https://api.anthropic.com').Code -eq 0) {
        D-Ok 'Internet access from the sandbox works'
    } else {
        D-Warn 'No internet access from the sandbox' @('AI apps need it to reach their service. Check VPN or proxy settings.')
    }

    Say ''
    Say "  Reminder: in your AI app, check that the session runs on `"$Name`", not on `"Local`"."
    D-Summary
}

switch ($Command) {
    'setup'     { Cmd-Setup }
    'start'     { Cmd-Start }
    'stop'      { Cmd-Stop }
    'status'    { Cmd-Status }
    'shell'     { Cmd-Shell }
    'codex'     { Cmd-Codex }
    'doctor'    { Cmd-Doctor }
    'update'    { Cmd-Setup -Pull }
    'uninstall' { Cmd-Uninstall }
    default {
        Get-Content $MyInvocation.MyCommand.Path | Select-Object -Skip 3 -First 9 | ForEach-Object { $_ -replace '^# ?', '' }
        exit 1
    }
}
