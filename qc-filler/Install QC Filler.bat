@echo off
rem Installs QC Filler for this Windows user and keeps it up to date automatically.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol='Tls12'; $d=Join-Path $env:LOCALAPPDATA 'QC Filler'; New-Item -ItemType Directory -Force $d | Out-Null; Invoke-WebRequest -UseBasicParsing 'https://ochelink.github.io/jobcard-upload/qc-filler/update.ps1' -OutFile (Join-Path $d 'update.ps1'); & (Join-Path $d 'update.ps1') -Install"
