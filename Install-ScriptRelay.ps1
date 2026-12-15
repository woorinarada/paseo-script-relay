#requires -Version 7.0
[CmdletBinding()]
param(
    [string]$DestinationThreadId,
    [ValidateSet('Preview','Send')][string]$Mode,
    [ValidateRange(1,1000000)][int]$MaxMessageCharacters,
    [string]$PaseoCliPath,
    [ValidateSet('Ask','Existing','Migrate')][string]$InstallationAction='Ask',
    [switch]$CheckOnly,
    [switch]$NonInteractive,
    [switch]$Reload
)
$ErrorActionPreference='Stop'
$arguments=@{PluginDirectory=(Join-Path $PSScriptRoot 'script-relay-provider');BundleRoot=$PSScriptRoot;CheckOnly=$CheckOnly;NonInteractive=$NonInteractive;InstallationAction=$InstallationAction;Reload=$Reload}
foreach($name in @('DestinationThreadId','Mode','MaxMessageCharacters','PaseoCliPath')) {
    if($PSBoundParameters.ContainsKey($name)){$arguments[$name]=$PSBoundParameters[$name]}
}
& (Join-Path $PSScriptRoot 'script-relay-provider\Install-ScriptRelay.ps1') @arguments
