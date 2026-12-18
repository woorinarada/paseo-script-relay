#requires -Version 7.0
$ErrorActionPreference='Stop'
$source=Split-Path $PSScriptRoot
$stub=Join-Path ([IO.Path]::GetTempPath()) ('relay-cli-stub-'+[guid]::NewGuid()); [IO.Directory]::CreateDirectory($stub)|Out-Null; [IO.File]::WriteAllBytes((Join-Path $stub 'codex.exe'),[byte[]]@()); $env:PATH=$stub+[IO.Path]::PathSeparator+$env:PATH
$installer=Join-Path $source 'Install-ScriptRelay.ps1'
$root=Join-Path ([IO.Path]::GetTempPath()) ('relay-path-test-'+[guid]::NewGuid())
$old=Join-Path $root 'old installation'
$bundle=Join-Path $root '새 배포 bundle'
$new=Join-Path $bundle 'script-relay-provider'
$oldHelper=Join-Path $root 'old helper'
$newHelper=Join-Path $bundle 'notify-relay'
foreach($dir in @($old,$new,$oldHelper,$newHelper,(Join-Path $root 'daemon'))) {[IO.Directory]::CreateDirectory($dir)|Out-Null}
foreach($dir in @($old,$new)) {foreach($file in @('paseo-plugin.json','index.server.ts','config.example.json')){Copy-Item -LiteralPath (Join-Path $source $file) -Destination $dir}}
foreach($dir in @($old,$new)){Copy-Item -LiteralPath (Join-Path $dir 'config.example.json') -Destination (Join-Path $dir 'config.local.json')}
foreach($dir in @($oldHelper,$newHelper)) {
    [IO.Directory]::CreateDirectory((Join-Path $dir 'scripts'))|Out-Null
    Copy-Item -LiteralPath (Join-Path (Split-Path $source) 'notify-relay\scripts\Invoke-NotifyRelay.ps1') -Destination (Join-Path $dir 'scripts')
    @{codexHome=$root;codexExecutable='codex.exe';stateDirectory='./relay-state';allowSend=$true;resume=$true;resumeTransport='desktop_uri'}|ConvertTo-Json|Set-Content (Join-Path $dir 'relay.config.local.json')
}
foreach($dir in @($oldHelper,$newHelper)){Copy-Item -LiteralPath (Join-Path $dir 'relay.config.local.json') -Destination (Join-Path $dir 'relay.config.example.json')}
$cfg=Get-Content -Raw (Join-Path $old 'config.local.json')|ConvertFrom-Json
$cfg.scriptPath=Join-Path $oldHelper 'scripts\Invoke-NotifyRelay.ps1'
$cfg.relayConfigPath=Join-Path $oldHelper 'relay.config.local.json'
$cfg|ConvertTo-Json|Set-Content (Join-Path $old 'config.local.json')
foreach($dir in @((Join-Path $old 'provider-state'),(Join-Path $oldHelper 'relay-state'))) {
    [IO.Directory]::CreateDirectory($dir)|Out-Null
    Set-Content -LiteralPath (Join-Path $dir 'record.json') -Value '{"existing":"never resend"}'
}
Set-Content (Join-Path $root 'daemon\config.json') '{"pluginsEnabled":true}'
Set-Content (Join-Path $root 'old-path.txt') $old
function Set-OldRegistration {@(@{id='script-relay-provider';path=$old;status='running';enabled=$true;required=$false})|ConvertTo-Json -AsArray|Set-Content (Join-Path $root 'registration.json')}
Set-OldRegistration
$mock=Join-Path $root 'mock.ps1'
@'
$global:LASTEXITCODE=0
$registration=Join-Path $PSScriptRoot 'registration.json'
Add-Content (Join-Path $PSScriptRoot 'calls.txt') ($args -join '|')
if($args -contains '--version') {'0.21.3';return}
if($args -contains 'status') {@{localDaemon='running';connectedDaemon='reachable';home=(Join-Path $PSScriptRoot 'daemon');listen='127.0.0.1:6767';daemonVersion='0.21.3'}|ConvertTo-Json;return}
if($args -contains 'ls') {Get-Content -Raw $registration;return}
if($args -contains 'remove') {Set-Content $registration '[]';return}
if($args -contains 'reload') {'mock reloaded';return}
if($args -contains 'install') {
 if((Test-Path (Join-Path $PSScriptRoot 'fail-new')) -and $args[-1] -ne (Get-Content -Raw (Join-Path $PSScriptRoot 'old-path.txt')).Trim()) {$global:LASTEXITCODE=1;return}
 @(@{id='script-relay-provider';path=$args[-1];status='running';enabled=$true;required=$false})|ConvertTo-Json -AsArray|Set-Content $registration
 'mock installed';return
}
throw 'Unexpected mock operation'
'@|Set-Content $mock
$pwsh=(Get-Process -Id $PID).Path
$cliArgs=@('-NoProfile','-File',$installer,'-PluginDirectory',$new,'-BundleRoot',$bundle,'-PaseoCliPath',$mock,'-DestinationThreadId','22222222-2222-2222-2222-222222222222','-Mode','Preview','-NonInteractive','-Reload')
$result=& $pwsh @cliArgs | Out-String
if($LASTEXITCODE -eq 0 -or $result -notmatch 'Remove the registration first'){throw "Unexpected result: $result"}
if(Get-Content (Join-Path $root 'calls.txt') | Where-Object {$_ -match '\|(install|remove|reload)\|'}){throw 'Unexpected mutation'}
Set-Content (Join-Path $root 'registration.json') '[]'
& $pwsh @cliArgs
if($LASTEXITCODE){throw 'Fresh install failed'}
& $pwsh @cliArgs
if($LASTEXITCODE){throw 'Update failed'}
$calls=Get-Content (Join-Path $root 'calls.txt')
if(@($calls | Where-Object {$_ -match '\|install\|'}).Count -ne 1 -or @($calls | Where-Object {$_ -eq '--host|127.0.0.1:6767|plugin|reload|script-relay-provider'}).Count -ne 1){throw 'Expected one install and one reload'}
Write-Host 'PASS: refuse other directory, fresh install, update with host-scoped reload.'
