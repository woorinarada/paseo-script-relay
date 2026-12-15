#requires -Version 7.0
[CmdletBinding()]
param(
 [Parameter(Mandatory)][string]$DestinationThreadId,
 [ValidateSet('Preview','Send')][string]$Mode='Preview',
 [ValidateSet('Ask','Existing','Migrate')][string]$InstallationAction='Ask',
 # Omit to keep the existing exclusive limit (new installations default to 1500).
 [ValidateRange(1,1000000)][int]$MaxMessageCharacters,
 [string]$PaseoCliPath,
 [switch]$NonInteractive,
 [switch]$Apply,
 [switch]$Reload
)
$ErrorActionPreference='Stop'
if($Reload -and !$Apply){throw '-Reload requires -Apply'}
$parameters=@{DestinationThreadId=$DestinationThreadId;Mode=$Mode;InstallationAction=$InstallationAction;CheckOnly=(!$Apply);NonInteractive=$NonInteractive;Reload=$Reload}
foreach($name in @('MaxMessageCharacters','PaseoCliPath')){if($PSBoundParameters.ContainsKey($name)){$parameters[$name]=$PSBoundParameters[$name]}}
# The installer discovers the CLI and reloads on the same local daemon (--host) it inspected.
& (Join-Path $PSScriptRoot 'Install-ScriptRelay.ps1') @parameters
if($LASTEXITCODE -and $LASTEXITCODE -ne 0){exit $LASTEXITCODE}
