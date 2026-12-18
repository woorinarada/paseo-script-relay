#requires -Version 7.0
[CmdletBinding()]
param(
    [string]$DestinationThreadId,
    [string]$PaseoCliPath,
    [string]$PluginDirectory=$PSScriptRoot,
    [string]$BundleRoot,
    [ValidateSet('Ask','Existing')][string]$InstallationAction='Ask',
    [ValidateSet('Preview','Send')][string]$Mode,
    [ValidateRange(1,1000000)][int]$MaxMessageCharacters,
    [switch]$NonInteractive,
    [switch]$CheckOnly,
    [switch]$Reload
)
$ErrorActionPreference='Stop'
if ($Reload -and $CheckOnly) { throw '-Reload cannot be combined with -CheckOnly' }

function Find-PaseoCli {
    param([string]$ExplicitPath)
    if ($ExplicitPath) {
        if (!(Test-Path -LiteralPath $ExplicitPath -PathType Leaf)) { throw 'Specified Paseo CLI does not exist.' }
        return (Resolve-Path -LiteralPath $ExplicitPath).Path
    }
    $candidates=[Collections.Generic.List[string]]::new()
    foreach ($base in @($env:ProgramFiles,${env:ProgramFiles(x86)},(Join-Path $env:LOCALAPPDATA 'Programs'))) {
        if ($base) { $candidates.Add((Join-Path $base 'Paseo\resources\bin\paseo.cmd')) }
    }
    foreach ($command in @(Get-Command paseo.cmd,paseo.exe,paseo -CommandType Application -ErrorAction SilentlyContinue)) {
        if ($command.Source) { $candidates.Add($command.Source) }
    }
    foreach ($process in @(Get-Process -Name Paseo -ErrorAction SilentlyContinue)) {
        if ($process.Path) { $candidates.Add((Join-Path (Split-Path $process.Path) 'resources\bin\paseo.cmd')) }
    }
    foreach ($registryRoot in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
        foreach ($entry in @(Get-ItemProperty "$registryRoot\*" -ErrorAction SilentlyContinue | Where-Object DisplayName -Match '^Paseo(?:\s|$)')) {
            if ($entry.InstallLocation) { $candidates.Add((Join-Path $entry.InstallLocation 'resources\bin\paseo.cmd')) }
        }
    }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return (Resolve-Path -LiteralPath $candidate).Path }
    }
    throw 'Paseo CLI not found. Run this ps1 with -PaseoCliPath <absolute paseo.cmd path>.'
}

function Invoke-Paseo {
    param([string[]]$CliArguments)
    $encoding=[Console]::OutputEncoding
    try {
        [Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
        $output = & $script:relayCli @CliArguments
    } finally { [Console]::OutputEncoding=$encoding }
    if ($LASTEXITCODE -ne 0) { throw "Paseo command failed (exit $LASTEXITCODE): $($CliArguments -join ' ')" }
    return ($output -join "`n")
}

function Assert-RegistrationPath($entry) {
    if (!$entry.path) { return }
    $registered=[IO.Path]::GetFullPath($entry.path).TrimEnd('\')
    if ($registered -ne $PluginDirectory.TrimEnd('\')) {
        throw "Registered at $registered. Remove the registration first, then install from $PluginDirectory."
    }
}
try {
    $PluginDirectory=(Resolve-Path -LiteralPath $PluginDirectory).Path
    foreach ($required in @('paseo-plugin.json','index.server.ts','config.example.json')) {
        if (!(Test-Path -LiteralPath (Join-Path $PluginDirectory $required))) { throw "Missing $required. Prepare dependencies before installation." }
    }
    $script:relayCli=Find-PaseoCli $PaseoCliPath
    Write-Host "Paseo CLI: $script:relayCli"
    $version=Invoke-Paseo @('--version')
    Write-Host "Paseo CLI version: $version"
    $status=Invoke-Paseo @('daemon','status','--json') | ConvertFrom-Json
    if ($status.localDaemon -ne 'running' -or $status.connectedDaemon -ne 'reachable') { throw 'Start the local Paseo Desktop daemon first.' }
    if (!$status.home -or !$status.listen) { throw 'Daemon did not report its local home/listen address.' }
    $daemonVersion=[version]$status.daemonVersion
    if ($daemonVersion -lt [version]'0.21.3' -or $daemonVersion -ge [version]'0.22.0') { throw 'This plugin is validated for Paseo >=0.21.3 <0.22.0.' }
    $hostAddress=[string]$status.listen
    Write-Host "Local daemon: $hostAddress / $($status.home) / $daemonVersion"
    $daemonConfig=Get-Content -Raw -LiteralPath (Join-Path $status.home 'config.json') | ConvertFrom-Json
    $enabled=$daemonConfig.pluginsEnabled -eq $true
    $manifest=Get-Content -Raw -LiteralPath (Join-Path $PluginDirectory 'paseo-plugin.json') | ConvertFrom-Json
    $pluginId=[string]$manifest.id
    if (!$pluginId) { throw 'Plugin manifest has no id.' }
    $listing=Invoke-Paseo @('--host',$hostAddress,'plugin','ls','--json')
    $plugins=@($listing | ConvertFrom-Json) | Where-Object { $null -ne $_ }
    foreach ($plugin in $plugins) {
        if (!$plugin.id) { throw 'Unrecognized plugin listing: missing id. No changes made.' }
    }
    $installed=@($plugins | Where-Object id -EQ $pluginId)
    if ($installed.Count -gt 1) { throw 'Multiple plugin registrations found. No changes made.' }
    $alreadyInstalled=$installed.Count -eq 1
    if ($alreadyInstalled) { Assert-RegistrationPath $installed[0] }
    $configPath=Join-Path $PluginDirectory 'config.local.json'
    $readConfigPath=if(Test-Path -LiteralPath $configPath){$configPath}else{Join-Path (Split-Path $configPath) 'config.example.json'}
    $config=Get-Content -Raw -LiteralPath $readConfigPath | ConvertFrom-Json
    if (!$DestinationThreadId) {
        if ($CheckOnly -or $NonInteractive) { $DestinationThreadId=[string]$config.destinationThreadId }
        else {
            Write-Host "Current destination: $($config.destinationThreadId)"
            $DestinationThreadId=Read-Host 'Destination Codex thread UUID (blank = keep current)'
            if (!$DestinationThreadId) { $DestinationThreadId=[string]$config.destinationThreadId }
        }
    }
    $parsedId=[guid]::Empty
    if (![guid]::TryParseExact($DestinationThreadId,'D',[ref]$parsedId)) { throw 'Destination must be a UUID in xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx form.' }
    $DestinationThreadId=$parsedId.ToString('D')
    $helperPath=$null; $helperConfig=$null; $locationPath=Join-Path $PluginDirectory 'server\location.local.json'
    if ($BundleRoot) {
        $BundleRoot=(Resolve-Path -LiteralPath $BundleRoot).Path
        $config.scriptPath=Join-Path $BundleRoot 'notify-relay\scripts\Invoke-NotifyRelay.ps1'
        $helperPath=Join-Path $BundleRoot 'notify-relay\relay.config.local.json'
        $config.relayConfigPath=$helperPath
        $config.powershell=(Get-Process -Id $PID).Path
        $helperReadPath=if(Test-Path -LiteralPath $helperPath){$helperPath}else{Join-Path (Split-Path $helperPath) 'relay.config.example.json'}
        $helperConfig=Get-Content -Raw -LiteralPath $helperReadPath | ConvertFrom-Json
        if (!$Mode) {
            $Mode=[string]$config.mode
            if (!$CheckOnly -and !$NonInteractive) {
                $answer=Read-Host "Mode Preview/Send (blank = $Mode)"
                if ($answer) {if ($answer -notin @('Preview','Send')) {throw 'Mode must be Preview or Send'}; $Mode=$answer}
            }
        }
        if (!$MaxMessageCharacters) {
            $MaxMessageCharacters=if ($config.maxMessageCharacters) {[int]$config.maxMessageCharacters} else {1500}
            if (!$CheckOnly -and !$NonInteractive) {
                $answer=Read-Host "Exclusive character limit (blank = $MaxMessageCharacters)"
                if ($answer) { $number=0; if (![int]::TryParse($answer,[ref]$number) -or $number -lt 1 -or $number -gt 1000000) {throw 'Invalid character limit'}; $MaxMessageCharacters=$number }
            }
        }
        if ($Mode -notin @('Preview','Send')) {throw 'Invalid mode'}
        $config.mode=if ($Mode -eq 'Send') {'Send'} else {'Preview'}; $config.allowSend=($Mode -eq 'Send'); $config.maxMessageCharacters=$MaxMessageCharacters
        $helperConfig.allowSend=$config.allowSend; $helperConfig.resume=$true
        $helperConfig | Add-Member -NotePropertyName resumeTransport -NotePropertyValue desktop_uri -Force
        if (!$helperConfig.codexHome -or !(Test-Path -LiteralPath $helperConfig.codexHome)) {
            $helperConfig.codexHome=if($env:CODEX_HOME){$env:CODEX_HOME}else{Join-Path ([Environment]::GetFolderPath('UserProfile')) '.codex'}
        }
        if (!(Test-Path -LiteralPath $helperConfig.codexHome -PathType Container)) {throw 'Codex home not found. Install/sign in to Codex Desktop first.'}
        $codexCommand=Get-Command codex.exe -CommandType Application -ErrorAction SilentlyContinue
        if (!$codexCommand) {throw 'codex.exe not found on PATH. Install the Codex CLI first.'}
        $helperConfig.codexExecutable=$codexCommand.Source
    }
    foreach ($key in @('powershell','scriptPath','relayConfigPath')) {
        $checkPath=if($key -eq 'relayConfigPath' -and $helperReadPath){$helperReadPath}else{$config.$key}
        if (![IO.Path]::IsPathRooted([string]$checkPath) -or !(Test-Path -LiteralPath $checkPath -PathType Leaf)) { throw "Configured $key does not exist as an absolute file path." }
    }
    Write-Host "Destination: $DestinationThreadId"
    Write-Host "Mode: $($config.mode); allowSend: $($config.allowSend); pluginsEnabled: $enabled"
    Write-Host "Maximum characters (exclusive): $($config.maxMessageCharacters)"
    if ($CheckOnly) { Write-Host 'CHECK ONLY: no files changed, no plugin installed or reloaded.'; return }
    if (!$enabled) {
        throw 'Plugins are disabled. Enable them in Paseo Settings > Host > Plugins, then rerun. Plugins are trusted, unsandboxed code with access to host files, processes, credentials and network. This installer will not change that security setting.'
    }
    $routing=Join-Path $PluginDirectory 'routing.local.json'
    if (!(Test-Path -LiteralPath $routing)) {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'routing.example.json') -Destination $routing -ErrorAction Stop
        Write-Host 'No routes enabled yet. Add task IDs and final ChatGPT UUIDs before sending.'
    }
    Write-Host "Live routing file: $routing"
    $config.destinationThreadId=$DestinationThreadId
    # Preserve a native-path pointer for Paseo's compiled runtime (whose bundle
    # directory need not be the source directory). No user message enters code.
    $backup="$configPath.backup-$([guid]::NewGuid().ToString('N'))"
    $temp="$configPath.tmp-$([guid]::NewGuid().ToString('N'))"
    try {
        [IO.File]::WriteAllText($temp,($config | ConvertTo-Json -Depth 20),[Text.UTF8Encoding]::new($false))
        if(Test-Path -LiteralPath $configPath){[IO.File]::Replace($temp,$configPath,$backup)}else{[IO.File]::Move($temp,$configPath)}
    } finally { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp } }
    Write-Host "Configuration saved; backup: $backup"
    if ($BundleRoot) {
        $helperBackup="$helperPath.backup-$([guid]::NewGuid().ToString('N'))"
        if(Test-Path -LiteralPath $helperPath){Copy-Item -LiteralPath $helperPath -Destination $helperBackup}
        [IO.File]::WriteAllText($helperPath,($helperConfig | ConvertTo-Json -Depth 20),[Text.UTF8Encoding]::new($false))
        Write-Host "Helper configuration saved; backup: $helperBackup"
    }
    [IO.Directory]::CreateDirectory((Split-Path $locationPath)) | Out-Null
    $pointer=Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'server\location.example.json') | ConvertFrom-Json
    $pointer.configPath=$configPath
    [IO.File]::WriteAllText($locationPath,($pointer|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
    if ($alreadyInstalled) {
        if (!$Reload) { return }
        Invoke-Paseo @('--host',$hostAddress,'plugin','reload',$pluginId) | Write-Host
    } else {
        Invoke-Paseo @('--host',$hostAddress,'plugin','install',$PluginDirectory) | Write-Host
    }
    $verified=@((Invoke-Paseo @('--host',$hostAddress,'plugin','ls','--json') | ConvertFrom-Json) | Where-Object id -EQ $pluginId)
    if ($verified.Count -ne 1 -or $verified[0].status -ne 'running') {throw 'Provider is not running.'}
    Assert-RegistrationPath $verified[0]
    Write-Host "Running: $PluginDirectory"
} catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
