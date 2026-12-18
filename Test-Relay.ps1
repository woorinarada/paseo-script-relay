#requires -Version 7.0
$ErrorActionPreference='Stop'
$pwsh=(Get-Process -Id $PID).Path
foreach($script in @('notify-relay/scripts/Test-NotifyRelay.ps1','script-relay-provider/tests/Test-Installer.ps1','script-relay-provider/tests/Test-PathSwitch.ps1','script-relay-provider/tests/Test-Bundle.ps1','script-relay-provider/tests/Test-Root.ps1','script-relay-provider/tests/Test-Alerts.ps1')) {
    & $pwsh -NoProfile -File (Join-Path $PSScriptRoot $script)
    if($LASTEXITCODE -ne 0){throw "Test failed: $script"}
}
