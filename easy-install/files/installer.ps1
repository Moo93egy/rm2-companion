# The easy installer for Windows. The .bat files one folder up start it.
# It never sees or stores your password: you type it into Windows' own SSH program.
param(
    [ValidateSet('install', 'start', 'uninstall')][string]$Action = 'install',
    [string]$Tablet = '10.11.99.1'
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Files = Split-Path -Parent $MyInvocation.MyCommand.Path
$XoviUrl = 'https://github.com/asivery/rm-xovi-extensions/releases/download/v19-23052026/xovi-arm32.tar.gz'
$XoviSha = '9aa00537ad41e9be0c3151992bfc25106465318cf5bb4c41cf59b3ddd4866377'
# The next two are replaced only by the tests
if ($env:RM2_XOVI_SHA256) { $XoviSha = $env:RM2_XOVI_SHA256 }
$Ssh = Join-Path $env:SystemRoot 'System32\OpenSSH\ssh.exe'
if (-not (Test-Path -LiteralPath $Ssh)) { $Ssh = 'ssh.exe' }
if ($env:RM2_SSH) { $Ssh = $env:RM2_SSH }
# Windows' own tar: other versions on the computer may not understand its paths
$Tar = Join-Path $env:SystemRoot 'System32\tar.exe'

function Stop-Installer($Message) {
    Write-Host ''
    Write-Host "STOPPED: $Message" -ForegroundColor Red
    exit 1
}

function Test-Checksum($Path, $Expected) {
    (Test-Path -LiteralPath $Path) -and ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -eq $Expected)
}

Write-Host ''
Write-Host "rm2-companion for the reMarkable 2: $Action"
Write-Host ''

if (-not (Get-Command $Ssh -ErrorAction SilentlyContinue)) {
    Stop-Installer "Windows' SSH program is missing. Add 'OpenSSH Client' under Settings > Apps > Optional features, then try again."
}
if (-not (Test-Path -LiteralPath $Tar)) {
    Stop-Installer 'This needs Windows 10 (version 1803 or later) or Windows 11.'
}

# Check for the files before asking anything. In the project's source folder the
# uninstaller is with the other tablet scripts, and a release is there only if one
# was built.
$Release = Join-Path $Files 'rm2-companion.tar.gz'
$Built = Join-Path $Files '..\..\release\rm2-companion.tar.gz'
if (-not (Test-Path -LiteralPath $Release) -and (Test-Path -LiteralPath $Built)) { $Release = $Built }
$Uninstaller = Join-Path $Files 'uninstall.sh'
if (-not (Test-Path -LiteralPath $Uninstaller)) { $Uninstaller = Join-Path $Files '..\..\tablet\uninstall.sh' }
if ($Action -eq 'install' -and -not ((Test-Path -LiteralPath $Release) -and (Test-Path -LiteralPath "$Release.sha256"))) {
    Stop-Installer "This folder has nothing to install. Download rm2-companion-easy.zip from the project's Releases page, unzip it, and run Install from there. Nothing was changed."
}
if ($Action -eq 'uninstall' -and -not (Test-Path -LiteralPath $Uninstaller)) {
    Stop-Installer "The uninstaller is missing. Download rm2-companion-easy.zip from the project's Releases page and unzip all of it. Nothing was changed."
}

# What an API key may contain
$KeyPattern = '^[A-Za-z0-9._-]{20,400}$'

# Ask which AI service to use, and its key. Returns $null if skipped.
function Read-AiKey {
    Write-Host ''
    Write-Host 'AI Chat needs your own key for one of these services:'
    Write-Host '  1) Google Gemini  has a free tier (in the EEA, Switzerland and the UK, Google requires a billing-enabled key)'
    Write-Host '  2) OpenAI         paid: every question is charged to your account'
    Write-Host '  3) OpenRouter     has free models, which may log and train on what you send'
    $choice = (Read-Host 'Type 1, 2 or 3, or press Enter to add a key later on the tablet').Trim()
    $service = switch ($choice) { '1' { 'google' } '2' { 'openai' } '3' { 'openrouter' } default { $null } }
    if (-not $service) { return $null }
    foreach ($try in 1..3) {
        $secure = Read-Host 'Paste the API key and press Enter (it stays hidden; Enter alone skips)' -AsSecureString
        $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
        try { $key = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer).Trim() }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
        if (-not $key) { return $null }
        $other = ($key.StartsWith('sk-or-') -and $service -ne 'openrouter') -or
                 ($key.StartsWith('sk-') -and -not $key.StartsWith('sk-or-') -and $service -ne 'openai') -or
                 ($key.StartsWith('AIza') -and $service -ne 'google')
        if ($key -notmatch $KeyPattern) { Write-Host 'That does not look like an API key. Try pasting it again.' }
        elseif ($other) { Write-Host 'That looks like a key for another of the three services. Paste the right one.' }
        else { return @($service, $key) }
    }
    Write-Host 'No key was added. You can enter it on the tablet under Settings > AI Chat.'
    return $null
}

$extra = ''
$aiKey = $null
if ($Action -eq 'install') {
    Write-Host @'
Before you continue:
  * reMarkable 2 only. Tested with software 3.30.0.109; other versions need
    your explicit agreement, at your own risk.
  * Back up your notebooks, and turn off automatic updates.
  * Connect the tablet with its USB cable, wake it, and close any open notebook.
  * Find your password on the tablet: Settings > Help > Copyright and licenses.

This is unofficial software with no warranty, tested on one reMarkable 2.
It changes how your tablet's interface runs. You use it at your own risk.

'@
    if (-not $env:RM2_YES) {
        if ((Read-Host 'Type YES to continue') -ne 'YES') { Stop-Installer 'Nothing was changed.' }
        $aiKey = Read-AiKey
    } elseif ($env:RM2_KEY) {
        $aiKey = @($env:RM2_PROVIDER, $env:RM2_KEY)
    }
} else {
    Write-Host 'Connect the tablet with its USB cable, wake it, and close any open notebook.'
    if (-not $env:RM2_YES) { [void](Read-Host 'Press Enter to continue') }
}
if ($Action -eq 'uninstall') {
    $answer = $env:RM2_PURGE
    if (-not $env:RM2_YES) {
        Write-Host ''
        Write-Host 'Your settings, API key, calendar links, to-do list and saved replies can stay on the tablet.'
        $answer = Read-Host 'Type DELETE to delete them too, or press Enter to keep them'
    }
    if ($answer -eq 'DELETE') { $extra = 'purge' }
}

$work = Join-Path ([IO.Path]::GetTempPath()) ('rm2c-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
try {
    Copy-Item -LiteralPath (Join-Path $Files 'tablet-setup.sh') -Destination (Join-Path $work 'setup.sh')
    $names = @('setup.sh')

    if ($Action -eq 'uninstall') {
        Copy-Item -LiteralPath $Uninstaller -Destination (Join-Path $work 'uninstall.sh')
        $names += 'uninstall.sh'
    }

    if ($Action -eq 'install') {
        $expected = ((Get-Content -LiteralPath "$Release.sha256" -TotalCount 1) -split ' ')[0]
        if (-not (Test-Checksum $Release $expected)) { Stop-Installer 'The download is damaged. Download and unzip it again.' }

        $xovi = Join-Path $Files 'xovi-arm32.tar.gz'
        if (-not (Test-Checksum $xovi $XoviSha)) {
            Write-Host 'Downloading XOVI (about 6 MB) from its official release on GitHub...'
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
                Invoke-WebRequest -UseBasicParsing -Uri $XoviUrl -OutFile "$xovi.part"
            } catch {
                Stop-Installer "XOVI could not be downloaded. Check your internet connection. ($($_.Exception.Message))"
            }
            if (-not (Test-Checksum "$xovi.part" $XoviSha)) {
                Remove-Item -LiteralPath "$xovi.part" -Force
                Stop-Installer 'The XOVI download is not the expected file, so it was deleted. Nothing was changed.'
            }
            Move-Item -LiteralPath "$xovi.part" -Destination $xovi -Force
        }
        Copy-Item -LiteralPath $release, $xovi -Destination $work
        $names += 'rm2-companion.tar.gz', 'xovi-arm32.tar.gz'
        if ($aiKey) {
            # The key travels inside the encrypted connection, never on a command line
            [IO.File]::WriteAllText((Join-Path $work 'ai-key'), "$($aiKey[0])`n$($aiKey[1])`n")
            $names += 'ai-key'
        }
    }

    $bundle = Join-Path $work 'bundle.tar'
    & $Tar -cf $bundle -C $work $names
    if ($LASTEXITCODE -ne 0) { Stop-Installer 'The files could not be packed.' }

    # Everything goes over one connection, so the password is asked for once
    function Invoke-Tablet($Option) {
        $remote = "rm -rf /tmp/rm2c && mkdir -p /tmp/rm2c && tar -xf - -C /tmp/rm2c && bash /tmp/rm2c/setup.sh $Action $Option"
        $arguments = @('-o', 'StrictHostKeyChecking=accept-new', '-o', 'ConnectTimeout=10', "root@$Tablet", "`"$remote`"")
        Write-Host ''
        Write-Host "Connecting to the tablet. Type its password when asked, then press Enter."
        Write-Host "Nothing appears while you type the password."
        Write-Host ''
        Start-Process -FilePath $Ssh -ArgumentList $arguments -RedirectStandardInput $bundle -NoNewWindow -Wait -PassThru
    }
    # Not named $ssh: PowerShell would take that for $Ssh, the program itself
    $run = Invoke-Tablet $extra
    if ($Action -eq 'install' -and $run.ExitCode -eq 3) {
        Write-Host ''
        Write-Host 'WARNING: this has NOT been tested on your software version.' -ForegroundColor Yellow
        Write-Host @'
The screens may be broken or blank, the tablet may restart, and in the worst case
it may need recovery. You do this entirely at your own risk, and nobody has
checked it for you. Back up your notebooks first. If something looks wrong,
restart the tablet to get the standard interface back. Automatic start will not
run on this version. The installer watches for a crash for a minute and then
removes the additions again, but it cannot see every fault.
'@
        $accept = if ($env:RM2_YES) { $env:RM2_ACCEPT } else { Read-Host 'Type I ACCEPT THE RISK to install anyway, or press Enter to stop' }
        if ("$accept".Trim() -ne 'I ACCEPT THE RISK') { Stop-Installer 'Nothing was changed.' }
        $run = Invoke-Tablet 'force'
    }
    if ($run.ExitCode -eq 255) {
        Write-Host ''
        Write-Host 'The tablet could not be reached or did not accept the password.'
        Write-Host '  * Is the USB cable connected and the tablet awake?'
        Write-Host '  * Is the password typed exactly as the tablet shows it?'
        Write-Host "  * If the message above says the host identification has CHANGED (normal after"
        Write-Host "    a software update), run this, then try again:  ssh-keygen -R $Tablet"
        Stop-Installer 'No connection.'
    }
    if ($run.ExitCode -ne 0) { Stop-Installer 'See the message above.' }
    Write-Host ''
    Write-Host 'Finished.' -ForegroundColor Green
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
