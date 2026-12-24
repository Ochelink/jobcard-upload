# QC Filler updater. Installs or updates the extension in %LOCALAPPDATA%\QC Filler\extension.
#   update.ps1 -Install   first-time setup: download, schedule automatic updates, show how to load it in Chrome
#   update.ps1 -Quiet     what the scheduled task runs: update silently if a newer version is published
# Chrome notices the new files by itself within a few minutes and reloads the extension.
param([switch]$Install, [switch]$Quiet)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Base = 'https://ochelink.github.io/jobcard-upload/qc-filler'
$Home_ = Join-Path $env:LOCALAPPDATA 'QC Filler'
$Ext = Join-Path $Home_ 'extension'
$Log = Join-Path $Home_ 'update.log'
New-Item -ItemType Directory -Force $Home_ | Out-Null
function Say($m) { Add-Content -Path $Log -Value ("{0:yyyy-MM-dd HH:mm} {1}" -f (Get-Date), $m); if (-not $Quiet) { Write-Host $m } }
function VerNum($v) { $p = ($v -split '\.') + @(0, 0, 0); return [int]$p[0] * 1000000 + [int]$p[1] * 1000 + [int]$p[2] }

$EveryMin = 5
function Register-Updater {
  $ps1 = Join-Path $Home_ 'update.ps1'
  # Run the check hidden (a VBScript launcher, so no window flashes up).
  $vbs = Join-Path $Home_ 'update-hidden.vbs'
  Set-Content -Path $vbs -Encoding ASCII -Value ('CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File ""' + $ps1 + '"" -Quiet", 0, False')
  $act = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument "`"$vbs`""
  $every = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes $EveryMin) -RepetitionDuration (New-TimeSpan -Days 3650)
  $set = New-ScheduledTaskSettingsSet -StartWhenAvailable -DontStopIfGoingOnBatteries -AllowStartIfOnBatteries
  try {
    $logon = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    Register-ScheduledTask -TaskName 'QC Filler update' -Action $act -Trigger @($every, $logon) -Settings $set -Force | Out-Null
  } catch {
    Register-ScheduledTask -TaskName 'QC Filler update' -Action $act -Trigger $every -Settings $set -Force | Out-Null
  }
}
# Older installs checked every 30 minutes: move them to the current interval.
if (-not $Install) {
  try {
    $t = Get-ScheduledTask -TaskName 'QC Filler update' -ErrorAction Stop
    $iv = ($t.Triggers | Where-Object { $_.Repetition.Interval } | Select-Object -First 1).Repetition.Interval
    if ($iv -and $iv -ne "PT$($EveryMin)M") { Register-Updater; Say "Update checks now every $EveryMin minutes." }
  } catch {}
}

try {
  $online = Invoke-RestMethod -UseBasicParsing -Uri "$Base/version.json?t=$([DateTime]::UtcNow.Ticks)"
  $local = '0.0.0'
  $mf = Join-Path $Ext 'manifest.json'
  if (Test-Path $mf) { $local = (Get-Content $mf -Raw | ConvertFrom-Json).version }
  if ((VerNum $online.version) -gt (VerNum $local)) {
    Say "Updating QC Filler $local -> $($online.version)"
    $tmp = Join-Path $env:TEMP ("qcf-" + [guid]::NewGuid())
    New-Item -ItemType Directory -Force $tmp | Out-Null
    $zip = Join-Path $tmp 'qc-filler.zip'
    Invoke-WebRequest -UseBasicParsing -Uri "$Base/qc-filler.zip?t=$([DateTime]::UtcNow.Ticks)" -OutFile $zip
    Expand-Archive -Path $zip -DestinationPath (Join-Path $tmp 'x') -Force
    $new = Join-Path $tmp 'x\extension'
    if (-not (Test-Path (Join-Path $new 'manifest.json'))) { throw 'download looks broken (no manifest.json)' }
    # Copy everything except the manifest first, then the manifest last: Chrome reloads when the
    # manifest version changes, so by then all the other files are already in place.
    robocopy $new $Ext /MIR /XF manifest.json /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "copy failed (robocopy $LASTEXITCODE)" }
    Copy-Item (Join-Path $new 'manifest.json') $mf -Force
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Say "Updated to $($online.version)."
  } elseif (-not $Quiet) { Say "QC Filler is up to date ($local)." }
  # keep this script current too
  try { Invoke-WebRequest -UseBasicParsing -Uri "$Base/update.ps1?t=$([DateTime]::UtcNow.Ticks)" -OutFile (Join-Path $Home_ 'update.ps1.new'); Move-Item (Join-Path $Home_ 'update.ps1.new') (Join-Path $Home_ 'update.ps1') -Force } catch {}
} catch {
  Say "Update failed: $($_.Exception.Message)"
  if ($Install) { Read-Host 'Press Enter to close'; exit 1 }
  exit 0
}

if ($Install) {
  Register-Updater
  # desktop shortcut that opens the panel
  $id = 'ohojglnggjbiijbjcgibelgldkkidpaa'
  $chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
  if ($chrome) {
    $sh = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'QC Filler.lnk'))
    $sh.TargetPath = $chrome; $sh.Arguments = "chrome-extension://$id/panel.html"; $sh.Save()
  }
  Set-Clipboard -Value $Ext
  Write-Host ''
  Write-Host 'QC Filler & RITA Runner is installed and will keep itself up to date.' -ForegroundColor Green
  Write-Host ''
  Write-Host 'One-time step in Chrome (the page is opening now):'
  Write-Host '  1. Turn on "Developer mode" (top right).'
  Write-Host '  2. If an older "QC Job Card Filler" or a separate "RITA Runner" is listed, press Remove on it.'
  Write-Host '  3. A folder window opens with the "extension" folder picked out. Drag that folder onto the Chrome Extensions page.'
  Write-Host '     (If dragging does nothing: press "Load unpacked", click in the folder box at the top, press Ctrl+V, Enter, then "Select Folder".)'
  Write-Host '  4. Pin the QC icon: jigsaw piece at the top right, then the pin.'
  Write-Host ''
  Write-Host 'After that, use the "QC Filler" icon on your desktop or in Chrome.'
  if ($chrome) { Start-Process $chrome 'chrome://extensions' }
  Start-Sleep -Seconds 2
  Start-Process explorer.exe "/select,`"$Ext`""
  Read-Host 'Press Enter to close'
}
