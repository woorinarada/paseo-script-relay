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
$common=@{PluginDirectory=$new;BundleRoot=$bundle;PaseoCliPath=$mock;DestinationThreadId='22222222-2222-2222-2222-222222222222';Mode='Preview';MaxMessageCharacters=1700;NonInteractive=$true}
$before=[IO.File]::ReadAllText((Join-Path $new 'config.local.json'))
& $installer @common -InstallationAction Existing
if([IO.File]::ReadAllText((Join-Path $new 'config.local.json')) -cne $before){throw 'Existing updated wrong configuration'}
$updated=Get-Content -Raw (Join-Path $old 'config.local.json')|ConvertFrom-Json
if($updated.destinationThreadId -ne $common.DestinationThreadId -or $updated.maxMessageCharacters -ne 1700){throw 'Existing settings not updated'}
if(Get-Content (Join-Path $root 'calls.txt')|Where-Object {$_ -match '\|(install|remove|reload)\|'}) {throw 'Existing unexpectedly changed lifecycle'}
# Existing must not silently keep different (e.g. pre-v1) code loaded at the registered path.
Add-Content -LiteralPath (Join-Path $old 'index.server.ts') -Value '// older provider build'
$pwsh=(Get-Process -Id $PID).Path
$beforeOld=[IO.File]::ReadAllText((Join-Path $old 'config.local.json'))
$checkOutput=& $pwsh -NoProfile -File $installer -PluginDirectory $new -BundleRoot $bundle -PaseoCliPath $mock -DestinationThreadId '33333333-3333-3333-3333-333333333333' -Mode Preview -NonInteractive -InstallationAction Existing -CheckOnly *>&1 | Out-String
if($LASTEXITCODE -ne 0 -or $checkOutput -notmatch 'DIFFERENT' -or $checkOutput -notmatch 'WARNING: The registered installation runs different code'){throw "CheckOnly did not report stale registered code: $checkOutput"}
$applyOutput=& $pwsh -NoProfile -File $installer -PluginDirectory $new -BundleRoot $bundle -PaseoCliPath $mock -DestinationThreadId '33333333-3333-3333-3333-333333333333' -Mode Preview -NonInteractive -InstallationAction Existing *>&1 | Out-String
if($LASTEXITCODE -ne 1 -or $applyOutput -notmatch 'No changes made'){throw "Existing with different code was not refused: $applyOutput"}
if([IO.File]::ReadAllText((Join-Path $old 'config.local.json')) -cne $beforeOld){throw 'Refused Existing changed settings'}
& $installer @common -InstallationAction Migrate -CheckOnly
if(Get-Content (Join-Path $root 'calls.txt')|Where-Object {$_ -match '\|(install|remove|reload)\|'}) {throw 'CheckOnly changed lifecycle'}
& $installer @common -InstallationAction Migrate
$registered=Get-Content -Raw (Join-Path $root 'registration.json')|ConvertFrom-Json
if($registered[0].path -ne $new){throw 'Registration not migrated'}
foreach($pair in @(@((Join-Path $old 'provider-state\record.json'),(Join-Path $new 'provider-state\record.json')),@((Join-Path $oldHelper 'relay-state\record.json'),(Join-Path $newHelper 'relay-state\record.json')))) {
 if((Get-FileHash -LiteralPath $pair[0]).Hash -ne (Get-FileHash -LiteralPath $pair[1]).Hash){throw 'Migration changed or lost state'}
}
# Reset from the registered bundle: keeps the existing limit and reloads on the inspected daemon.
Copy-Item -LiteralPath (Join-Path (Split-Path $source) 'Reset-Relay.ps1'),(Join-Path (Split-Path $source) 'Install-ScriptRelay.ps1') -Destination $bundle
Copy-Item -LiteralPath $installer -Destination $new
[IO.Directory]::CreateDirectory((Join-Path $new 'server'))|Out-Null
Copy-Item -LiteralPath (Join-Path $source 'server\location.example.json') -Destination (Join-Path $new 'server')
$callsBefore=@(Get-Content (Join-Path $root 'calls.txt')).Count
& $pwsh -NoProfile -File (Join-Path $bundle 'Reset-Relay.ps1') -DestinationThreadId '44444444-4444-4444-4444-444444444444' -PaseoCliPath $mock -NonInteractive -Apply -Reload
if($LASTEXITCODE -ne 0){throw 'Reset-Relay failed'}
$reset=Get-Content -Raw (Join-Path $new 'config.local.json')|ConvertFrom-Json
if($reset.destinationThreadId -ne '44444444-4444-4444-4444-444444444444' -or $reset.maxMessageCharacters -ne 1700 -or $reset.mode -ne 'Preview'){throw 'Reset changed the existing message limit or missed settings'}
$resetCalls=@(Get-Content (Join-Path $root 'calls.txt'))[$callsBefore..999]
if(@($resetCalls|Where-Object {$_ -eq '--host|127.0.0.1:6767|plugin|reload|script-relay-provider'}).Count -ne 1 -or @($resetCalls|Where-Object {$_ -match '\|(install|remove)\|'}).Count){throw "Reset reload was not a single host-scoped reload: $($resetCalls -join '; ')"}
Set-OldRegistration
Set-Content (Join-Path $root 'fail-new') 'yes'
& $pwsh -NoProfile -File $installer -PluginDirectory $new -BundleRoot $bundle -PaseoCliPath $mock -DestinationThreadId $common.DestinationThreadId -Mode Preview -NonInteractive -InstallationAction Migrate
if($LASTEXITCODE -ne 1){throw 'Expected migration failure'}
$registered=Get-Content -Raw (Join-Path $root 'registration.json')|ConvertFrom-Json
if($registered[0].path -ne $old){throw 'Failed migration did not restore old registration'}
Write-Host "PASS: different-path Existing, stale-code Existing refused, Reset keeps limit and reloads with --host, CheckOnly, Migrate, byte-identical provider/helper states, original files retained, failed install rollback. Mock CLI only. $root"
