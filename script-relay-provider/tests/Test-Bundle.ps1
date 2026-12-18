#requires -Version 7.0
param([string]$ArchivePath)
$ErrorActionPreference='Stop'
$source=Split-Path (Split-Path $PSScriptRoot)
$stub=Join-Path ([IO.Path]::GetTempPath()) ('relay-cli-stub-'+[guid]::NewGuid()); [IO.Directory]::CreateDirectory($stub)|Out-Null; [IO.File]::WriteAllBytes((Join-Path $stub 'codex.exe'),[byte[]]@()); $env:PATH=$stub+[IO.Path]::PathSeparator+$env:PATH; $env:CODEX_HOME=$stub
$root=Join-Path ([IO.Path]::GetTempPath()) ('relay-release-test-'+[guid]::NewGuid())
$null=[IO.Directory]::CreateDirectory($root)
$zip=Join-Path $root 'bundle.zip'
if($ArchivePath) {Copy-Item -LiteralPath $ArchivePath -Destination $zip}
else {& (Join-Path $source 'Build-RelayBundle.ps1') -OutputPath $zip}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive=[IO.Compression.ZipFile]::OpenRead($zip)
try {
    $names=@($archive.Entries.FullName)
    if($names | Where-Object {$_ -match '(?i)(^|[/\\])(node_modules|provider-state|relay-state)([/\\]|$)|\.backup-'}) {throw 'Runtime state leaked into bundle'}
    foreach($required in @('Install-ScriptRelay.cmd','Install-ScriptRelay.ps1','README.md','README.ko.md','LICENSE','THIRD-PARTY-NOTICES.md','PROTOCOL.md','DEVELOPMENT.md','chat-relay/SKILL.md')) {
        if($required -notin @($names.Replace('\','/'))) {throw "Missing release file: $required"}
    }
} finally {$archive.Dispose()}
$unpacked=Join-Path $root '한글 release with spaces'
Expand-Archive -LiteralPath $zip -DestinationPath $unpacked
$providerPath=Join-Path $unpacked 'script-relay-provider\config.local.json'
$helperPath=Join-Path $unpacked 'notify-relay\relay.config.example.json'
if(Get-ChildItem -LiteralPath $unpacked -Recurse -Filter '*.local.json'){throw 'Local settings leaked into ZIP'}
$provider=Get-Content -Raw -LiteralPath (Join-Path $unpacked 'script-relay-provider\config.example.json') | ConvertFrom-Json
$helper=Get-Content -Raw -LiteralPath $helperPath | ConvertFrom-Json
if($provider.destinationThreadId -or $provider.scriptPath -or $helper.codexHome -or $provider.allowSend -or $helper.allowSend) {throw 'Machine configuration leaked into release'}
$daemon=Join-Path $root 'daemon'
$null=[IO.Directory]::CreateDirectory($daemon)
Set-Content -LiteralPath (Join-Path $daemon 'config.json') -Value '{"pluginsEnabled":true}'
$mock=Join-Path $root 'mock.ps1'
@'
$global:LASTEXITCODE=0
Add-Content -LiteralPath (Join-Path $PSScriptRoot 'calls.txt') -Value ($args -join '|')
if($args -contains '--version') {'0.21.3';return}
if($args -contains 'status') {@{localDaemon='running';connectedDaemon='reachable';home=(Join-Path $PSScriptRoot 'daemon');listen='127.0.0.1:6767';daemonVersion='0.21.3'}|ConvertTo-Json;return}
if($args -contains 'ls') {if(Test-Path (Join-Path $PSScriptRoot 'registration.json')){Get-Content -Raw (Join-Path $PSScriptRoot 'registration.json')}else{'[]'};return}
if($args -contains 'install') {@(@{id='script-relay-provider';path=$args[-1];status='running'})|ConvertTo-Json -AsArray|Set-Content (Join-Path $PSScriptRoot 'registration.json');'mock installed';return}
throw 'Unexpected operation'
'@ | Set-Content -LiteralPath $mock
$entry=Join-Path $unpacked 'Install-ScriptRelay.ps1'
& $entry -Action Install -DestinationThreadId '11111111-1111-1111-1111-111111111111' -Mode Preview -MaxMessageCharacters 1800 -NonInteractive -PaseoCliPath $mock
$provider=Get-Content -Raw -LiteralPath $providerPath | ConvertFrom-Json
$pointer=Get-Content -Raw -LiteralPath (Join-Path $unpacked 'script-relay-provider\server\location.local.json') | ConvertFrom-Json
if($provider.maxMessageCharacters -ne 1800 -or $pointer.configPath -ne $providerPath -or $provider.scriptPath -ne (Join-Path $unpacked 'notify-relay\scripts\Invoke-NotifyRelay.ps1')) {throw 'Extracted root entry failed'}
if((Get-Content -LiteralPath (Join-Path $root 'calls.txt')) | Where-Object {$_ -match '\|(reload|remove|enable)\|'}) {throw 'Unexpected live lifecycle operation'}
Write-Host "PASS: sanitized ZIP, single provider entry, Korean/space extraction, no node_modules dependency, relocated configs, mock install only. $root"
