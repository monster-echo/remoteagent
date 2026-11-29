# RemoteAgent Connect for DeepSeek Harness — Windows helper.
$ErrorActionPreference = 'Stop'
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Src = Join-Path $Here '..\dsh-remoteagent'
$Dest = Join-Path $env:LOCALAPPDATA 'RemoteAgent\dsh-remoteagent'
New-Item -ItemType Directory -Force -Path (Split-Path $Dest) | Out-Null
if (Test-Path $Dest) { Remove-Item $Dest -Recurse -Force }
Copy-Item $Src $Dest -Recurse
Write-Host ""
Write-Host "插件文件已放到：$Dest" -ForegroundColor Green
Write-Host "接下来：DeepSeek Harness → Settings → Plugins → Add plugin → 选择上面的目录。"
Write-Host "启用后打开 http://127.0.0.1:47821/ 扫码配对。"
Start-Process "http://127.0.0.1:47821/" -ErrorAction SilentlyContinue
