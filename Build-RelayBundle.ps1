#requires -Version 7.0
[CmdletBinding()]
param([string]$OutputPath=(Join-Path $PSScriptRoot 'script-relay-bundle.zip'))
$ErrorActionPreference='Stop'
$stage=Join-Path ([IO.Path]::GetTempPath()) ('script-relay-bundle-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($stage) | Out-Null
function Copy-SourceTree([string]$Source,[string]$Destination) {
    [IO.Directory]::CreateDirectory($Destination) | Out-Null
    foreach($entry in Get-ChildItem -LiteralPath $Source -Force) {
        if($entry.Name -in @('node_modules','relay-state','provider-state','.git','config.local.json','relay.config.example.json','location.json')) {continue}
        if($entry.Name -match '\.backup-|\.registration-backup-|\.tmp-|\.zip$|^\.lock$') {continue}
        if($entry.PSIsContainer) {
            if($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {continue}
            Copy-SourceTree $entry.FullName (Join-Path $Destination $entry.Name)
        } else {Copy-Item -LiteralPath $entry.FullName -Destination (Join-Path $Destination $entry.Name)}
    }
}
foreach($name in @('notify-relay','script-relay-provider','chat-relay')) {Copy-SourceTree (Join-Path $PSScriptRoot $name) (Join-Path $stage $name)}
foreach($name in @('Install-ScriptRelay.cmd','Install-ScriptRelay.ps1','Build-RelayBundle.ps1','README-RELAY.md','CHAT-RELAY-SETUP.md','README.md','README.ko.md','LICENSE','THIRD-PARTY-NOTICES.md','VALIDATION.md','Test-Relay.ps1')) {Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $stage}
$provider=[ordered]@{powershell='';scriptPath='';relayConfigPath='';destinationThreadId='';mode='Preview';allowSend=$false;timeoutMs=75000;maxMessageCharacters=1500}
$helper=[ordered]@{codexHome='';codexExecutable='codex.exe';stateDirectory='./relay-state';allowSend=$false;resume=$true;resumeTransport='desktop_uri'}
$utf8=[Text.UTF8Encoding]::new($false)
[IO.File]::WriteAllText((Join-Path $stage 'script-relay-provider\config.local.json'),($provider|ConvertTo-Json),$utf8)
[IO.File]::WriteAllText((Join-Path $stage 'notify-relay\relay.config.example.json'),($helper|ConvertTo-Json),$utf8)
[IO.File]::WriteAllText((Join-Path $stage 'script-relay-provider\server\location.example.json'),'{"configPath":""}',$utf8)
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $OutputPath -Force
Write-Host "Bundle: $OutputPath"
Write-Host "Staging: $stage"
