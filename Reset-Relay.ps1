#requires -Version 7.0
[CmdletBinding()]
param(
 [Parameter(Mandatory)][string]$DestinationThreadId,
 [ValidateSet('Preview','Send')][string]$Mode='Preview',
 [ValidateSet('Ask','Existing','Migrate')][string]$InstallationAction='Ask',
 [string]$PaseoCliPath,
 [switch]$Apply,
 [switch]$Reload
)
$ErrorActionPreference='Stop'
if($Reload -and !$Apply){throw '-Reload requires -Apply'}
$parameters=@{DestinationThreadId=$DestinationThreadId;Mode=$Mode;MaxMessageCharacters=1500;InstallationAction=$InstallationAction;CheckOnly=(!$Apply)}
if($PaseoCliPath){$parameters.PaseoCliPath=$PaseoCliPath}
& (Join-Path $PSScriptRoot 'Install-ScriptRelay.ps1') @parameters
if($Reload){
 $cli=if($PaseoCliPath){$PaseoCliPath}elseif(Get-Command paseo.cmd -ErrorAction SilentlyContinue){(Get-Command paseo.cmd).Source}else{Join-Path $env:ProgramFiles 'Paseo\resources\bin\paseo.cmd'}
 & $cli plugin reload script-relay-provider
 if($LASTEXITCODE -ne 0){throw 'Provider reload failed'}
}
