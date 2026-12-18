#requires -Version 7.0
[CmdletBinding()]
param(
    [ValidateSet('Install','Repair','Remove','Cancel')][string]$Action,
    [string]$PaseoCliPath,
    [string]$DestinationThreadId,
    [ValidateSet('Preview','Send')][string]$Mode,
    [int]$MaxMessageCharacters,
    [switch]$CheckOnly,
    [switch]$NonInteractive
)
$ErrorActionPreference='Stop'
$root=(Resolve-Path -LiteralPath $PSScriptRoot).Path
$provider=Join-Path $root 'script-relay-provider\Install-ScriptRelay.ps1'
if (!(Test-Path -LiteralPath $provider -PathType Leaf)) { throw "Missing provider installer: $provider" }

function Find-Cli([string]$explicit) {
    if ($explicit) { return (Resolve-Path -LiteralPath $explicit).Path }
    foreach($base in @($env:ProgramFiles,${env:ProgramFiles(x86)},(Join-Path $env:LOCALAPPDATA 'Programs'))) {
        if($base){$candidate=Join-Path $base 'Paseo\resources\bin\paseo.cmd';if(Test-Path -LiteralPath $candidate -PathType Leaf){return (Resolve-Path -LiteralPath $candidate).Path}}
    }
    $command=Get-Command paseo.cmd,paseo.exe,paseo -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$command) { throw 'Paseo CLI not found. Use -PaseoCliPath with an absolute path.' }
    return $command.Source
}
function Invoke-Cli([string]$cli,[string[]]$cliArgs) {
    $old=[Console]::OutputEncoding
    try {
        [Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
        $out=& $cli @cliArgs
        if ($LASTEXITCODE -ne 0) { throw "Paseo command failed (exit $LASTEXITCODE): $($cliArgs -join ' ')" }
        return ($out -join "`n")
    } finally { [Console]::OutputEncoding=$old }
}
function Remove-Registration([string]$cli) {
    $status=Invoke-Cli $cli @('daemon','status','--json') | ConvertFrom-Json
    if ($status.localDaemon -ne 'running' -or $status.connectedDaemon -ne 'reachable') { throw 'Start the local Paseo Desktop daemon first.' }
    $rows=@((Invoke-Cli $cli @('--host',[string]$status.listen,'plugin','ls','--json')|ConvertFrom-Json)|Where-Object id -EQ 'script-relay-provider')
    if (!$rows.Count) { Write-Host 'No script-relay-provider registration found; settings and ledgers were not changed.'; return }
    if ($rows.Count -ne 1) { throw 'Multiple script-relay-provider registrations found; remove them manually.' }
    Invoke-Cli $cli @('--host',[string]$status.listen,'plugin','remove','script-relay-provider') | Write-Host
    Write-Host 'Registration removed. Local settings and ledgers were retained.'
}
function Invoke-Provider([string]$installAction,[switch]$reload) {
    $providerArgs=@('-NoLogo','-NoProfile','-File',$provider,'-PluginDirectory',(Join-Path $root 'script-relay-provider'),'-BundleRoot',$root,'-InstallationAction',$installAction)
    if ($reload -and !$CheckOnly) {$providerArgs+='-Reload'}
    if ($PaseoCliPath) {$providerArgs+=@('-PaseoCliPath',$PaseoCliPath)}
    if ($DestinationThreadId) {$providerArgs+=@('-DestinationThreadId',$DestinationThreadId)}
    if ($Mode) {$providerArgs+=@('-Mode',$Mode)}
    if ($MaxMessageCharacters) {$providerArgs+=@('-MaxMessageCharacters',[string]$MaxMessageCharacters)}
    if ($CheckOnly) {$providerArgs+='-CheckOnly'}
    if ($NonInteractive) {$providerArgs+='-NonInteractive'}
    & (Get-Process -Id $PID).Path @providerArgs
    if ($LASTEXITCODE -ne 0) { throw 'Provider installation failed.' }
}

try {
    if ($CheckOnly) { $Action='Install' }
    elseif (!$Action -and !$NonInteractive) {
        Write-Host 'Paseo Script Relay'
        Write-Host '1. Install/update'
        Write-Host '2. Repair (reload registered provider)'
        Write-Host '3. Remove registration only'
        Write-Host '4. Cancel'
        switch (Read-Host 'Choose 1-4') {'1'{$Action='Install'} '2'{$Action='Repair'} '3'{$Action='Remove'} default{$Action='Cancel'}}
    }
    if (!$Action) { $Action='Install' }
    switch ($Action) {
        'Cancel' { Write-Host 'Canceled. No installation or initialization was performed.'; exit 0 }
        'Remove' { $cli=Find-Cli $PaseoCliPath; if (!$CheckOnly) {Remove-Registration $cli} else {Write-Host 'CHECK ONLY: remove registration was not performed.'}; exit 0 }
        'Repair' { Invoke-Provider 'Existing' -reload; exit 0 }
        'Install' { Invoke-Provider 'Ask' -reload; exit 0 }
    }
} catch { Write-Error $_.Exception.Message; exit 1 }
