# Stops only what start.ps1 started. Chats, documents and accounts are kept.
$root = Split-Path $PSScriptRoot
$run = Join-Path $root '.run'

function Stop-Ours($name) {
    $file = Join-Path $run "$name.pid"
    if (-not (Test-Path $file)) { return }
    $id = [int](Get-Content $file)
    # The number could belong to another program by now, so check that it is our command window.
    $p = Get-CimInstance Win32_Process -Filter "ProcessId = $id"
    if ($p -and $p.Name -eq 'cmd.exe' -and $p.CommandLine -like "*$run*") {
        cmd /c "taskkill /T /F /PID $id >nul 2>&1"
        Write-Host "  $name stopped"
    }
    Remove-Item $file
}

Stop-Ours 'server'
$firebaseRuns = [bool](Get-NetTCPConnection -State Listen -LocalPort 8080 -ErrorAction SilentlyContinue)
# After a crash or a restart of the computer there is nothing left to save.
if ($firebaseRuns -and (Test-Path (Join-Path $run 'firebase.pid'))) {
    Push-Location $root
    cmd /c "firebase emulators:export `"$root\.firebase-data`" --force --project demo-aia >`"$run\firebase-export.log`" 2>&1"
    if ($LASTEXITCODE) {
        Pop-Location
        throw "The chats could not be saved, so Firebase keeps running. See $run\firebase-export.log"
    }
    Pop-Location
    Write-Host '  chats and accounts saved'
}
Stop-Ours 'firebase'
$model = Join-Path $run 'lms.model'
if (Test-Path $model) {
    cmd /c "lms unload $(Get-Content $model) >nul 2>&1"
    Remove-Item $model
    Write-Host '  local AI unloaded'
}
cmd /c "docker compose -f `"$root\docker-compose.yml`" stop >nul 2>&1"
Write-Host 'Stopped.'
