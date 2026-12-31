# Starts everything on this computer: database, Firebase emulators, local AI and server.
# Run it again at any time: what already runs is left alone.
# -Live uses the real Firebase project instead of the emulators. It needs a key file, see README.md.
param([switch]$Live)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$run = Join-Path $root '.run'
$python = Join-Path $root 'backend\.venv\Scripts\python.exe'
New-Item -ItemType Directory -Force $run | Out-Null

$mode = if ($Live) { 'live' } else { 'test' }
$modeFile = Join-Path $run 'server.mode'
if ($Live) {
    $key = Join-Path $root 'backend\firebase-service-account.json'
    $google = Join-Path $root 'android\app\google-services.json'
    foreach ($file in $key, $google) { if (-not (Test-Path $file)) { throw "Live mode needs the file $file" } }
    # Only the server started below sees these. The key file itself is read by the Google library.
    $env:FIREBASE_EMULATOR = 'false'
    $env:FIREBASE_PROJECT = (Get-Content $google -Raw | ConvertFrom-Json).project_info.project_id
    $env:GOOGLE_APPLICATION_CREDENTIALS = $key
}

function Test-Port($port) {
    $client = New-Object Net.Sockets.TcpClient
    try { $client.Connect('127.0.0.1', $port); $true } catch { $false } finally { $client.Dispose() }
}
function Wait-Until($name, $seconds, [scriptblock]$check) {
    $end = (Get-Date).AddSeconds($seconds)
    while (-not (& $check)) {
        if ((Get-Date) -gt $end) { throw "$name did not start in $seconds seconds. See the logs in $run" }
        Start-Sleep -Milliseconds 500
    }
    Write-Host "  $name is ready"
}
function Test-Docker { cmd /c 'docker info >nul 2>&1'; $LASTEXITCODE -eq 0 }
# Starts a program without a window and remembers its process ID, so stop.ps1 stops only our own programs.
function Start-Hidden($name, $command, $folder) {
    $log = Join-Path $run "$name.log"
    $p = Start-Process cmd -ArgumentList "/s /c `"$command > `"$log`" 2>&1`"" -WorkingDirectory $folder -WindowStyle Hidden -PassThru
    Set-Content (Join-Path $run "$name.pid") $p.Id
}

$running = if (Test-Path $modeFile) { Get-Content $modeFile } else { 'test' }
if ((Test-Port 8010) -and $running -ne $mode) {
    throw "The server already runs in $running mode. Run scripts\stop.ps1 first."
}

Write-Host 'Database'
if (-not (Test-Docker)) {
    Start-Process 'C:\Program Files\Docker\Docker\Docker Desktop.exe'
    Wait-Until 'Docker' 180 { Test-Docker }
}
cmd /c "docker compose -f `"$root\docker-compose.yml`" up -d --wait >`"$run\docker.log`" 2>&1"
if ($LASTEXITCODE) { throw "The database did not start. See $run\docker.log" }

if (-not $Live) {
    Write-Host 'Firebase emulators'
    if (-not (Test-Port 8080)) {
        # Chats and accounts are saved by stop.ps1 and loaded again here.
        $data = Join-Path $root '.firebase-data'
        $import = ''
        if (Test-Path (Join-Path $data 'firebase-export-metadata.json')) { $import = "--import `"$data`"" }
        Start-Hidden 'firebase' "firebase emulators:start --project demo-aia $import" $root
    }
    Wait-Until 'Firebase' 90 { (Test-Port 8080) -and (Test-Port 9099) }
}

Write-Host 'Python'
if (-not (Test-Path (Join-Path $root 'backend\.env'))) { Copy-Item (Join-Path $root 'backend\.env.example') (Join-Path $root 'backend\.env') }
Push-Location (Join-Path $root 'backend')
try {
    cmd /c "uv sync --group local -q >`"$run\uv.log`" 2>&1"
    if ($LASTEXITCODE) { throw "Installing the packages failed. See $run\uv.log" }
    & $python -m app.db
    if ($LASTEXITCODE) { throw 'The database update failed.' }
    $llm, $model = (& $python -c 'from app.config import settings as s; print(s.free_llm, s.local_llm_model)') -split ' '
} finally { Pop-Location }

if ($llm -eq 'local') {
    Write-Host 'Local AI (the free model)'
    cmd /c "lms server start >`"$run\lms.log`" 2>&1"
    cmd /c "lms ps 2>nul | findstr /c:`"$model`" >nul"
    if ($LASTEXITCODE) {
        cmd /c "lms load $model --context-length 8192 --gpu max -y >>`"$run\lms.log`" 2>&1"
        if ($LASTEXITCODE) { throw "The local model did not load. See $run\lms.log" }
        Set-Content (Join-Path $run 'lms.model') $model
    }
    Write-Host "  $model is ready"
}

Write-Host 'Server'
if (-not (Test-Port 8010)) {
    Set-Content $modeFile $mode
    Start-Hidden 'server' "`"$python`" -m uvicorn app.main:app --host 127.0.0.1 --port 8010" (Join-Path $root 'backend')
}
Wait-Until 'Server' 180 {
    try { (Invoke-RestMethod 'http://127.0.0.1:8010/health' -TimeoutSec 5).status -eq 'ok' } catch { $false }
}
Write-Host "Everything is running in $mode mode. Stop it with scripts\stop.ps1"
