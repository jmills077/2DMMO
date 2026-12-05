# Hosts the game from this PC so anyone can play it in a web browser.
#
#   1. Exports the browser version of the game into build\web
#   2. Starts the game server (no window, no player of its own)
#   3. Serves the web page from this PC
#   4. Opens two free Cloudflare "quick tunnels" so the page and the server get
#      public https:// addresses (no account or sign-up needed)
#   5. Prints the link to share, copies it, and opens it in your browser
#
# Run it by double-clicking play_in_browser.bat in the repository folder.
# Press Enter in this window to stop everything. The world saves every minute.
#
# Options:
#   -Godot "C:\path\to\Godot_v4.7-stable_win64.exe"   if it can't find Godot
#   -NoExport                                         reuse the last build\web
#   -Fresh                                            start the world over

param(
	[string]$Godot = $env:GODOT,
	[switch]$NoExport,
	[switch]$Fresh,
	[int]$GamePort = 24680,
	[int]$PagePort = 8060
)

$ErrorActionPreference = "Stop"
$Repo = Split-Path -Parent $PSScriptRoot
$Project = Join-Path $Repo "2dmmo"
$Build = Join-Path $Repo "build"
$Web = Join-Path $Build "web"
$Logs = Join-Path $Build "logs"
New-Item -ItemType Directory -Force -Path $Web, $Logs | Out-Null

function Say($text) { Write-Host $text -ForegroundColor Cyan }
function Fail($text) {
	Write-Host ""
	Write-Host $text -ForegroundColor Red
	Read-Host "Press Enter to close"
	exit 1
}

# --- 1. Find Godot -----------------------------------------------------------

function Find-Godot {
	if ($Godot -and (Test-Path $Godot)) { return (Resolve-Path $Godot).Path }
	$onPath = Get-Command godot -ErrorAction SilentlyContinue
	if ($onPath) { return $onPath.Source }
	$places = @(
		"$env:USERPROFILE\Desktop", "$env:USERPROFILE\Downloads", "$env:USERPROFILE\Documents",
		"$env:USERPROFILE\Dropbox", "$env:LOCALAPPDATA", "$env:ProgramFiles", "${env:ProgramFiles(x86)}",
		"$env:USERPROFILE\scoop\apps", "C:\Godot", "C:\Tools"
	) | Where-Object { $_ -and (Test-Path $_) }
	foreach ($place in $places) {
		$found = Get-ChildItem -Path $place -Filter "Godot_v4.7*win64*.exe" -Recurse -Depth 4 -ErrorAction SilentlyContinue |
			Sort-Object { $_.Name -like "*console*" } -Descending | Select-Object -First 1
		if ($found) { return $found.FullName }
	}
	return $null
}

$Godot = Find-Godot
if (-not $Godot) {
	Fail "Couldn't find Godot 4.7. Run this again with its path, for example:`n  play_in_browser.bat -Godot `"C:\Godot\Godot_v4.7-stable_win64.exe`""
}
Say "Using Godot: $Godot"

# --- 2. Export the browser version -------------------------------------------

if (-not $NoExport) {
	Say "Exporting the browser version (about a minute)..."
	$exportLog = Join-Path $Logs "export.log"
	Remove-Item (Join-Path $Web "index.wasm") -ErrorAction SilentlyContinue
	& $Godot --headless --path $Project --import *> (Join-Path $Logs "import.log")
	& $Godot --headless --path $Project --export-release Web (Join-Path $Web "index.html") *> $exportLog
	if (-not (Test-Path (Join-Path $Web "index.wasm"))) {
		Get-Content $exportLog -Tail 15
		Fail ("The export didn't work. If the log above mentions export templates: open Godot, " +
			"go to Editor > Manage Export Templates, click Download and Install, then run this again.")
	}
}

# --- 3. Get cloudflared (free tunnel tool, one file, no account) --------------

$Cloudflared = Join-Path $Build "cloudflared.exe"
if (-not (Test-Path $Cloudflared)) {
	Say "Downloading cloudflared (one-time, about 60 MB)..."
	$ProgressPreference = "SilentlyContinue"
	Invoke-WebRequest -UseBasicParsing -OutFile $Cloudflared `
		-Uri "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-windows-amd64.exe"
}

# --- 4. Start everything -----------------------------------------------------

$started = @()

Say "Starting the game server on port $GamePort..."
$serverArgs = @("--headless", "--path", "`"$Project`"", "--", "--server", "--port=$GamePort")
if ($Fresh) { $serverArgs += "--fresh" }
$started += Start-Process -FilePath $Godot -ArgumentList $serverArgs -PassThru -WindowStyle Hidden `
	-RedirectStandardOutput (Join-Path $Logs "server.log") -RedirectStandardError (Join-Path $Logs "server_errors.log")

Say "Serving the web page on port $PagePort..."
$pageServer = Start-Process -FilePath "powershell" -PassThru -WindowStyle Hidden -ArgumentList @(
	"-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSScriptRoot\page_server.ps1`"",
	"-Root", "`"$Web`"", "-Port", $PagePort)
$started += $pageServer

function Start-Tunnel($port, $name) {
	$log = Join-Path $Logs "tunnel_$name.log"
	Remove-Item $log -ErrorAction SilentlyContinue
	# The page server only answers to "localhost", so the tunnel says that's who it's asking for.
	$process = Start-Process -FilePath $Cloudflared -PassThru -WindowStyle Hidden `
		-ArgumentList @("tunnel", "--no-autoupdate", "--url", "http://127.0.0.1:$port",
			"--http-host-header", "localhost", "--logfile", "`"$log`"")
	return @{ Process = $process; Log = $log }
}

function Wait-TunnelUrl($tunnel) {
	for ($i = 0; $i -lt 60; $i++) {
		Start-Sleep -Seconds 1
		if (Test-Path $tunnel.Log) {
			$match = Select-String -Path $tunnel.Log -Pattern "https://[a-z0-9-]+\.trycloudflare\.com" | Select-Object -First 1
			if ($match) { return $match.Matches[0].Value }
		}
	}
	return $null
}

Say "Opening the free Cloudflare tunnels (up to a minute)..."
$gameTunnel = Start-Tunnel $GamePort "server"
$pageTunnel = Start-Tunnel $PagePort "page"
$started += $gameTunnel.Process, $pageTunnel.Process

function Stop-All {
	foreach ($p in $started) { if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } }
}

$gameUrl = Wait-TunnelUrl $gameTunnel
$pageUrl = Wait-TunnelUrl $pageTunnel
if (-not $gameUrl -or -not $pageUrl) {
	Stop-All
	Fail "A tunnel didn't start. Check your internet connection, and see the logs in $Logs"
}

$serverAddress = $gameUrl -replace "^https://", "wss://"
$link = "$pageUrl/?server=$serverAddress"

Write-Host ""
Write-Host "  The game is live. Share this link (it's copied already):" -ForegroundColor Green
Write-Host ""
Write-Host "    $link" -ForegroundColor Yellow
Write-Host ""
Write-Host "  Players can add &name=TheirName to the end to pick a name."
Write-Host "  The desktop game can join too: type $serverAddress as the server address."
Write-Host "  The link changes each time you run this. Keep this window open while people play."
Write-Host ""
Set-Clipboard -Value $link -ErrorAction SilentlyContinue
Start-Process $link

Read-Host "Press Enter to stop the server and close the link"
Stop-All
Say "Stopped."
