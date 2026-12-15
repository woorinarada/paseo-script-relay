#requires -Version 7.0
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ('relay-installer-test-'+[guid]::NewGuid())
$pluginDir=Join-Path $root 'plugin'
$daemonDir=Join-Path $root 'daemon'
$null=New-Item -ItemType Directory -Path $pluginDir,$daemonDir,(Join-Path $pluginDir 'node_modules\@getpaseo\plugin') -Force
$source=Split-Path $PSScriptRoot
$stub=Join-Path ([IO.Path]::GetTempPath()) ('relay-cli-stub-'+[guid]::NewGuid()); [IO.Directory]::CreateDirectory($stub)|Out-Null; [IO.File]::WriteAllBytes((Join-Path $stub 'codex.exe'),[byte[]]@()); $env:PATH=$stub+[IO.Path]::PathSeparator+$env:PATH
Copy-Item -LiteralPath (Join-Path $source 'paseo-plugin.json'),(Join-Path $source 'index.server.ts'),(Join-Path $source 'config.example.json') -Destination $pluginDir
[IO.File]::WriteAllText((Join-Path $pluginDir 'node_modules\@getpaseo\plugin\package.json'),'{}')
[IO.File]::WriteAllText((Join-Path $daemonDir 'config.json'),'{"pluginsEnabled":true}')
$initial=Get-Content -Raw -LiteralPath (Join-Path $pluginDir 'config.example.json')|ConvertFrom-Json
$initial.powershell=(Get-Process -Id $PID).Path
$initial.scriptPath=Join-Path (Split-Path $source) 'notify-relay\scripts\Invoke-NotifyRelay.ps1'
$initial.relayConfigPath=Join-Path (Split-Path $source) 'notify-relay\relay.config.example.json'
$initial|ConvertTo-Json|Set-Content (Join-Path $pluginDir 'config.local.json')
$mock=Join-Path $root 'mock-cli.ps1'
# Mock operates only in this temporary folder; no real Paseo install command is called.
$mockSource=@'
$global:LASTEXITCODE=0
$root=$PSScriptRoot
Add-Content -LiteralPath (Join-Path $root 'calls.txt') -Value ($args -join '|')
if ($args -contains '--version') { '0.21.3'; return }
if ($args -contains 'status') {
  @{localDaemon='running';connectedDaemon='reachable';home=(Join-Path $root 'daemon');listen='127.0.0.1:6767';daemonVersion='0.21.3'} | ConvertTo-Json -Compress
  return
}
if ($args -contains 'install') { [IO.File]::WriteAllText((Join-Path $root 'installed'),'yes'); 'installed (mock)'; return }
if ($args -contains 'ls') {
  if (Test-Path -LiteralPath (Join-Path $root 'installed')) { '[{"id":"script-relay-provider","status":"running"}]' } else { '[]' }
  return
}
throw 'Unexpected CLI operation'
'@
[IO.File]::WriteAllText($mock,$mockSource)
$installer=Join-Path $source 'Install-ScriptRelay.ps1'
$first='11111111-1111-1111-1111-111111111111'
$second='22222222-2222-2222-2222-222222222222'
& $installer -PluginDirectory $pluginDir -PaseoCliPath $mock -DestinationThreadId $first
& $installer -PluginDirectory $pluginDir -PaseoCliPath $mock -DestinationThreadId $second
$config=Get-Content -Raw -LiteralPath (Join-Path $pluginDir 'config.local.json') | ConvertFrom-Json
if ($config.destinationThreadId -ne $second -or $config.mode -ne 'Preview' -or $config.allowSend -ne $false) {throw 'Configuration update or preservation failed'}
$calls=Get-Content -LiteralPath (Join-Path $root 'calls.txt')
if (@($calls | Where-Object {$_ -match '\|install\|'}).Count -ne 1) {throw 'Expected one initial install and no reinstall'}
if (@($calls | Where-Object {$_ -match '\|(reload|remove|enable)\|'}).Count) {throw 'Unexpected lifecycle mutation'}
if (@(Get-ChildItem -LiteralPath $pluginDir -Filter 'config.local.json.backup-*').Count -ne 2) {throw 'Backups missing'}
Write-Host "PASS: initial install, destination-only update, preserved flags, backups; mocked CLI only. $root"
$bundle=Join-Path $root '한글 배포 bundle'
$bundlePlugin=Join-Path $bundle 'script-relay-provider'
$bundleHelper=Join-Path $bundle 'notify-relay'
$null=New-Item -ItemType Directory -Path $bundlePlugin,(Join-Path $bundleHelper 'scripts') -Force
foreach($file in @('paseo-plugin.json','index.server.ts','config.example.json')) {Copy-Item -LiteralPath (Join-Path $source $file) -Destination $bundlePlugin}
Copy-Item -LiteralPath (Join-Path $bundlePlugin 'config.example.json') -Destination (Join-Path $bundlePlugin 'config.local.json')
$helperSource=Join-Path (Split-Path $source) 'notify-relay'
Copy-Item -LiteralPath (Join-Path $helperSource 'scripts\Invoke-NotifyRelay.ps1') -Destination (Join-Path $bundleHelper 'scripts')
@{codexHome=$root;codexExecutable='codex.exe';stateDirectory='./keep-ledger';allowSend=$false;resume=$true} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $bundleHelper 'relay.config.local.json')
Copy-Item -LiteralPath (Join-Path $bundleHelper 'relay.config.local.json') -Destination (Join-Path $bundleHelper 'relay.config.example.json')
$before=[IO.File]::ReadAllText((Join-Path $bundlePlugin 'config.local.json'))
& $installer -PluginDirectory $bundlePlugin -BundleRoot $bundle -PaseoCliPath $mock -DestinationThreadId $first -Mode Send -MaxMessageCharacters 2400 -NonInteractive -CheckOnly
if ([IO.File]::ReadAllText((Join-Path $bundlePlugin 'config.local.json')) -cne $before) {throw 'CheckOnly changed provider config'}
if (Test-Path -LiteralPath (Join-Path $bundlePlugin 'server\location.local.json')) {throw 'CheckOnly created runtime pointer'}
& $installer -PluginDirectory $bundlePlugin -BundleRoot $bundle -PaseoCliPath $mock -DestinationThreadId $first -Mode Send -MaxMessageCharacters 2400 -NonInteractive
$provider=Get-Content -Raw -LiteralPath (Join-Path $bundlePlugin 'config.local.json') | ConvertFrom-Json
$helper=Get-Content -Raw -LiteralPath (Join-Path $bundleHelper 'relay.config.local.json') | ConvertFrom-Json
$pointer=Get-Content -Raw -LiteralPath (Join-Path $bundlePlugin 'server\location.local.json') | ConvertFrom-Json
if ($provider.scriptPath -ne (Join-Path $bundleHelper 'scripts\Invoke-NotifyRelay.ps1') -or $pointer.configPath -ne (Join-Path $bundlePlugin 'config.local.json')) {throw 'Relocated paths were not initialized'}
if ($provider.mode -ne 'Send' -or !$provider.allowSend -or !$helper.allowSend -or $helper.resumeTransport -ne 'desktop_uri' -or $provider.maxMessageCharacters -ne 2400 -or $helper.stateDirectory -ne './keep-ledger') {throw 'Bundle settings mismatch or ledger path changed'}
& $installer -PluginDirectory $bundlePlugin -BundleRoot $bundle -PaseoCliPath $mock -DestinationThreadId $second -Mode Preview -MaxMessageCharacters 1500 -NonInteractive
$provider=Get-Content -Raw -LiteralPath (Join-Path $bundlePlugin 'config.local.json') | ConvertFrom-Json
$helper=Get-Content -Raw -LiteralPath (Join-Path $bundleHelper 'relay.config.local.json') | ConvertFrom-Json
if ($provider.destinationThreadId -ne $second -or $provider.allowSend -or $helper.allowSend) {throw 'Preview did not disable both send gates'}
Write-Host 'PASS: relocated Korean/space bundle, no runtime SDK installation dependency, CheckOnly, both mode gates, destination, limit, runtime pointer, preserved ledger. Mock CLI only; no actual queue or wake.'
