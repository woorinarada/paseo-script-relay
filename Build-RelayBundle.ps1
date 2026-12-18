#requires -Version 7.0
[CmdletBinding()]
param([string]$OutputPath=(Join-Path $PSScriptRoot 'script-relay-bundle.zip'))
$ErrorActionPreference='Stop'
$stage=Join-Path ([IO.Path]::GetTempPath()) ('script-relay-bundle-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($stage) | Out-Null
function Copy-SourceTree([string]$Source,[string]$Destination) {
    [IO.Directory]::CreateDirectory($Destination) | Out-Null
    foreach($entry in Get-ChildItem -LiteralPath $Source -Force) {
        if($entry.Name -in @('node_modules','relay-state','provider-state','.git','config.local.json','location.json')) {continue}
        if($entry.Name -match '\.local\.json$|\.backup-|\.registration-backup-|\.tmp-|\.zip$|^\.lock$') {continue}
        if($entry.Name -match '^\.env(?:\.|$)|\.(?:log|tmp|pem|key|pfx|p12)$|^id_(?:rsa|ecdsa|ed25519|dsa)$') {continue}
        if($entry.Attributes -band [IO.FileAttributes]::ReparsePoint -and $entry.LinkType) {continue}
        if($entry.PSIsContainer) {
            if($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {continue}
            Copy-SourceTree $entry.FullName (Join-Path $Destination $entry.Name)
        } else {Copy-Item -LiteralPath $entry.FullName -Destination (Join-Path $Destination $entry.Name)}
    }
}
foreach($name in @('notify-relay','script-relay-provider','chat-relay')) {Copy-SourceTree (Join-Path $PSScriptRoot $name) (Join-Path $stage $name)}
foreach($name in @('Install-ScriptRelay.cmd','Install-ScriptRelay.ps1','README.md','README.ko.md','LICENSE','THIRD-PARTY-NOTICES.md','PROTOCOL.md','DEVELOPMENT.md','.gitignore','Test-Relay.ps1','Build-RelayBundle.ps1')) {Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $stage}
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $OutputPath -Force
Write-Host "Bundle: $OutputPath"
Write-Host "Staging: $stage"
