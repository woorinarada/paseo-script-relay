#requires -Version 7.0
$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot)
$tmp=Join-Path ([IO.Path]::GetTempPath()) ('relay-root-test-'+[guid]::NewGuid())
[IO.Directory]::CreateDirectory($tmp)|Out-Null
try {
  Set-Content (Join-Path $tmp 'registration.json') '[{"id":"script-relay-provider","path":"C:\\old","status":"running"}]'
  Set-Content (Join-Path $tmp 'ledger.json') '{"keep":true}'
  $mock=Join-Path $tmp 'mock.ps1'
  @'
$global:LASTEXITCODE=0
$reg=Join-Path $PSScriptRoot 'registration.json'
if($args -contains 'status') {@{localDaemon='running';connectedDaemon='reachable';listen='127.0.0.1:6767'}|ConvertTo-Json;return}
if($args -contains 'ls') {Get-Content -Raw $reg;return}
if($args -contains 'remove') {Set-Content $reg '[]';'removed';return}
throw "Unexpected mock command: $($args -join ' ')"
'@ | Set-Content $mock
  $entry=Join-Path $root 'Install-ScriptRelay.ps1'
  & (Get-Process -Id $PID).Path -NoProfile -File $entry -Action Remove -PaseoCliPath $mock -NonInteractive
  if($LASTEXITCODE -ne 0){throw 'Root remove returned failure'}
  if((Get-Content -Raw (Join-Path $tmp 'registration.json')).Trim() -ne '[]'){throw 'Registration was not removed'}
  if((Get-Content -Raw (Join-Path $tmp 'ledger.json')).Trim() -ne '{"keep":true}'){throw 'Ledger changed'}
  Write-Host "PASS: root remove registration only, retained ledger, mock CLI only. $tmp"
} finally { }
