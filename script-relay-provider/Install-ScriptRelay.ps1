#requires -Version 7.0
[CmdletBinding()]
param(
    [string]$DestinationThreadId,
    [string]$PaseoCliPath,
    [string]$PluginDirectory=$PSScriptRoot,
    [string]$BundleRoot,
    [ValidateSet('Ask','Existing','Migrate')][string]$InstallationAction='Ask',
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
    $output = & $script:relayCli @CliArguments
    if ($LASTEXITCODE -ne 0) { throw "Paseo command failed (exit $LASTEXITCODE): $($CliArguments -join ' ')" }
    return ($output -join "`n")
}

# Fingerprint of the runtime code Paseo loads (provider) and the helper scripts it
# runs. Settings-only updates leave the registered code in place; a mismatch means
# the old protocol would keep running after reload.
function Get-CodeFingerprint([string]$PluginDir,[string]$HelperScriptsDir) {
    $entries=[Collections.Generic.List[string]]::new()
    $providerFiles=@('paseo-plugin.json','index.server.ts')
    $serverDir=Join-Path $PluginDir 'server'
    if (Test-Path -LiteralPath $serverDir) { $providerFiles+=@(Get-ChildItem -LiteralPath $serverDir -Filter '*.ts' -File | Sort-Object Name | ForEach-Object {"server/$($_.Name)"}) }
    foreach($name in $providerFiles) {
        $path=Join-Path $PluginDir $name
        $entries.Add("provider/${name}:"+$(if(Test-Path -LiteralPath $path -PathType Leaf){(Get-FileHash -LiteralPath $path).Hash}else{'missing'}))
    }
    if ($HelperScriptsDir) {
        foreach($name in @('Invoke-NotifyRelay.ps1','Read-RelayNotification.ps1','Invoke-CodexDesktopWake.ps1')) {
            $path=Join-Path $HelperScriptsDir $name
            $entries.Add("helper/${name}:"+$(if(Test-Path -LiteralPath $path -PathType Leaf){(Get-FileHash -LiteralPath $path).Hash}else{'missing'}))
        }
    }
    $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes(($entries -join "`n"))))
    return $hash.Substring(0,16).ToLowerInvariant()
}

function Get-StateFiles([string]$Source,[string]$Destination) {
    if (!(Test-Path -LiteralPath $Source)) {return}
    if ([string]::Equals([IO.Path]::GetFullPath($Source).TrimEnd('\'),[IO.Path]::GetFullPath($Destination).TrimEnd('\'),[StringComparison]::OrdinalIgnoreCase)) {return}
    foreach($file in Get-ChildItem -LiteralPath $Source -Recurse -File -Force) {
        if ($file.Name -eq '.lock') {continue}
        $target=Join-Path $Destination ([IO.Path]::GetRelativePath($Source,$file.FullName))
        if ((Test-Path -LiteralPath $target) -and (Get-FileHash -LiteralPath $target).Hash -ne (Get-FileHash -LiteralPath $file.FullName).Hash) {throw "State conflict: $target. Existing records were not overwritten."}
        [pscustomobject]@{Source=$file.FullName;Destination=$target}
    }
}

$migrationRemoved=$false; $migrationSource=$null; $usingExisting=$false
$helperBackup=$null; $backup=$null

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
    if ($alreadyInstalled -and $installed[0].path -and ![string]::Equals([IO.Path]::GetFullPath($installed[0].path).TrimEnd('\'),$PluginDirectory.TrimEnd('\'),[StringComparison]::OrdinalIgnoreCase)) {
        Write-Host "Existing installation: $($installed[0].path)"
        Write-Host "This bundle: $PluginDirectory"
        $registeredConfigPath=Join-Path $installed[0].path 'config.local.json'
        $registeredScripts=if(Test-Path -LiteralPath $registeredConfigPath){$registeredScript=[string](Get-Content -Raw -LiteralPath $registeredConfigPath | ConvertFrom-Json).scriptPath; if($registeredScript){Split-Path $registeredScript}}
        $bundleScripts=if($BundleRoot){Join-Path $BundleRoot 'notify-relay\scripts'}
        if (!$bundleScripts -or !$registeredScripts) {$bundleScripts=$null; $registeredScripts=$null}
        $bundleCode=Get-CodeFingerprint $PluginDirectory $bundleScripts
        $registeredCode=Get-CodeFingerprint $installed[0].path $registeredScripts
        $codeDiffers=$bundleCode -ne $registeredCode
        Write-Host "Code fingerprint: this bundle $bundleCode / registered installation $registeredCode$(if($codeDiffers){' (DIFFERENT)'}else{' (identical)'})"
        $staleCodeMessage='The registered installation runs different code from this bundle. Existing updates settings only; Paseo would keep loading the old Provider/helper (for example an old header format) even after reload. Choose Migrate, or replace the code at the registered installation and run its own installer.'
        if ($InstallationAction -eq 'Ask') {
            if ($CheckOnly) {$InstallationAction='Existing'}
            elseif ($NonInteractive) {throw 'Choose -InstallationAction Existing or Migrate for a different registered directory.'}
            else {
                if ($codeDiffers) {Write-Host "WARNING: $staleCodeMessage" -ForegroundColor Yellow}
                Write-Host '1: Update settings at existing installation (default; reload manually).'
                Write-Host '2: Migrate registration to this bundle, preserving records (brief provider interruption).'
                Write-Host '3: Cancel.'
                $choice=Read-Host 'Choose 1/2/3'
                switch ($choice) {'2' {$InstallationAction='Migrate'} '3' {return} '' {$InstallationAction='Existing'} '1' {$InstallationAction='Existing'} default {throw 'Invalid installation choice'}}
            }
        }
        if ($InstallationAction -eq 'Existing') {
            if ($codeDiffers) {
                if ($CheckOnly) {Write-Host "WARNING: $staleCodeMessage" -ForegroundColor Yellow}
                else {throw "$staleCodeMessage No changes made."}
            }
            $PluginDirectory=(Resolve-Path -LiteralPath $installed[0].path).Path
            $BundleRoot=$null; $usingExisting=$true
        } else {
            if (!$BundleRoot) {throw 'Migration requires the bundle root installer.'}
            $migrationSource=(Resolve-Path -LiteralPath $installed[0].path).Path
        }
    }
    $action=if ($migrationSource) {'Migrate registration to this bundle (remove old registration, retain records, install new path)'} elseif ($alreadyInstalled) {if($Reload){'Update configuration and reload the registered plugin'}else{'Update configuration (no install/reload)'}} else {'Save configuration and install plugin'}
    Write-Host "Action: $action"
    Write-Host "Provider code to be loaded: $PluginDirectory (fingerprint $(Get-CodeFingerprint $PluginDirectory $null))"
    $configPath=Join-Path $PluginDirectory 'config.local.json'
    $sourceConfigPath=if ($migrationSource) {Join-Path $migrationSource 'config.local.json'} else {$configPath}
    $readConfigPath=if(Test-Path -LiteralPath $sourceConfigPath){$sourceConfigPath}else{Join-Path (Split-Path $sourceConfigPath) 'config.example.json'}
    $config=Get-Content -Raw -LiteralPath $readConfigPath | ConvertFrom-Json
    $sourceHelperPath=[string]$config.relayConfigPath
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
    if ($BundleRoot -or $usingExisting) {
        if ($BundleRoot) {
            $BundleRoot=(Resolve-Path -LiteralPath $BundleRoot).Path
            $config.scriptPath=Join-Path $BundleRoot 'notify-relay\scripts\Invoke-NotifyRelay.ps1'
            $helperPath=Join-Path $BundleRoot 'notify-relay\relay.config.local.json'
            $config.relayConfigPath=$helperPath
        } else {$helperPath=Join-Path (Split-Path $sourceHelperPath) 'relay.config.local.json'}
        $config.relayConfigPath=$helperPath
        $config.powershell=(Get-Process -Id $PID).Path
        $helperReadPath=if($migrationSource){$sourceHelperPath}elseif(Test-Path -LiteralPath $helperPath){$helperPath}elseif($usingExisting -and (Test-Path -LiteralPath $sourceHelperPath)){$sourceHelperPath}else{Join-Path (Split-Path $helperPath) 'relay.config.example.json'}
        $helperConfig=Get-Content -Raw -LiteralPath $helperReadPath | ConvertFrom-Json
        if ($migrationSource) {
            $oldState=[string]$helperConfig.stateDirectory
            if (![IO.Path]::IsPathRooted($oldState)) {$oldState=Join-Path (Split-Path $sourceHelperPath) $oldState}
            $newState=Join-Path (Split-Path $helperPath) 'relay-state'
            $helperConfig.stateDirectory='./relay-state'
            $stateCopies=@(Get-StateFiles (Join-Path $migrationSource 'provider-state') (Join-Path $PluginDirectory 'provider-state'))
            $stateCopies+=@(Get-StateFiles $oldState $newState)
            Write-Host "Migration state files: $($stateCopies.Count); original files will be retained."
        }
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
        $config.mode=$Mode; $config.allowSend=($Mode -eq 'Send'); $config.maxMessageCharacters=$MaxMessageCharacters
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
    if (!$enabled -and (!$alreadyInstalled -or $migrationSource)) {
        throw 'Plugins are disabled. Enable them in Paseo Settings > Host > Plugins, then rerun. Plugins are trusted, unsandboxed code with access to host files, processes, credentials and network. This installer will not change that security setting.'
    }
    if ($migrationSource) {
        $registrationBackup="$configPath.registration-backup-$([guid]::NewGuid().ToString('N')).json"
        $installed[0] | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $registrationBackup
        # Remove stops the old provider before the final state snapshot/copy.
        Invoke-Paseo @('--host',$hostAddress,'plugin','remove',$pluginId) | Write-Host
        $migrationRemoved=$true
        $stateCopies=@(Get-StateFiles (Join-Path $migrationSource 'provider-state') (Join-Path $PluginDirectory 'provider-state'))
        $stateCopies+=@(Get-StateFiles $oldState $newState)
        foreach($copy in $stateCopies) {
            [IO.Directory]::CreateDirectory((Split-Path $copy.Destination)) | Out-Null
            Copy-Item -LiteralPath $copy.Source -Destination $copy.Destination
        }
        Write-Host "Original registration saved: $registrationBackup"
    }
    # Legacy use preserves mode; bundle use explicitly synchronizes both gates.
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
    if ($BundleRoot -or $usingExisting) {
        $helperBackup="$helperPath.backup-$([guid]::NewGuid().ToString('N'))"
        if(Test-Path -LiteralPath $helperPath){Copy-Item -LiteralPath $helperPath -Destination $helperBackup}
        [IO.File]::WriteAllText($helperPath,($helperConfig | ConvertTo-Json -Depth 20),[Text.UTF8Encoding]::new($false))
        Write-Host "Helper configuration saved; backup: $helperBackup"
    }
    [IO.Directory]::CreateDirectory((Split-Path $locationPath)) | Out-Null
    $pointer=Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'server\location.example.json') | ConvertFrom-Json
    $pointer.configPath=$configPath
    [IO.File]::WriteAllText($locationPath,($pointer|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
    if ($alreadyInstalled -and !$migrationSource) {
        if (!$enabled) { Write-Host 'Plugins are currently disabled; configuration is saved but the provider will not run until enabled. Not reloaded.'; return }
        if ($Reload) {
            # Same daemon (--host) the installer inspected; reload recompiles the registered code.
            Invoke-Paseo @('--host',$hostAddress,'plugin','reload',$pluginId) | Write-Host
            $reloaded=@((Invoke-Paseo @('--host',$hostAddress,'plugin','ls','--json') | ConvertFrom-Json) | Where-Object id -EQ $pluginId)
            if ($reloaded.Count -ne 1 -or $reloaded[0].status -notin @('running','disabled')) {throw "Plugin did not reload: $(if($reloaded.Count){$reloaded[0].status}else{'missing'})"}
            Write-Host "Configuration updated and $pluginId reloaded on $hostAddress (status: $($reloaded[0].status))."
            return
        }
        Write-Host 'Configuration updated. Plugin was not installed, removed, enabled, or reloaded.'
        Write-Host 'Paseo keeps running the previously loaded Provider code and settings until reload. Updated code files are NOT loaded until then either:'
        Write-Host "  & '$script:relayCli' --host $hostAddress plugin reload $pluginId"
        return
    }
    Write-Host 'Installing trusted local plugin on the local daemon...'
    $install=Invoke-Paseo @('--host',$hostAddress,'plugin','install',$PluginDirectory)
    Write-Host $install
    if ($migrationSource) {
        if ($installed[0].enabled -eq $false) {Invoke-Paseo @('--host',$hostAddress,'plugin','disable',$pluginId) | Write-Host}
        if ($installed[0].required -eq $true) {Invoke-Paseo @('--host',$hostAddress,'plugin','require',$pluginId) | Write-Host}
    }
    $listing=Invoke-Paseo @('--host',$hostAddress,'plugin','ls','--json')
    Write-Host $listing
    $verified=@(($listing|ConvertFrom-Json) | Where-Object id -EQ $pluginId)
    if ($verified.Count -ne 1 -or ($verified[0].path -and ![string]::Equals([IO.Path]::GetFullPath($verified[0].path),$PluginDirectory,[StringComparison]::OrdinalIgnoreCase))) {throw 'Installed registration could not be verified.'}
    if ($verified[0].status -notin @('running','disabled')) {throw "Plugin did not load: $($verified[0].status)"}
    $migrationRemoved=$false
    if ($Reload) {Write-Host 'Freshly installed from the path above; a separate reload was not needed.'}
    Write-Host 'Install command succeeded. Verify script-relay-provider is running in the listing above.'
    Write-Host 'No agent was created and no relay message was sent. Inspect the mode shown above before use.'
} catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    if ($migrationRemoved) {
        try {
            if ($helperBackup -and (Test-Path -LiteralPath $helperBackup)) {Copy-Item -LiteralPath $helperBackup -Destination $helperPath -Force}
            if ($backup -and (Test-Path -LiteralPath $backup)) {Copy-Item -LiteralPath $backup -Destination $configPath -Force}
            $current=@((Invoke-Paseo @('--host',$hostAddress,'plugin','ls','--json') | ConvertFrom-Json) | Where-Object id -EQ $pluginId)
            if ($current.Count) {Invoke-Paseo @('--host',$hostAddress,'plugin','remove',$pluginId) | Write-Host}
            Invoke-Paseo @('--host',$hostAddress,'plugin','install',$migrationSource) | Write-Host
            if ($installed[0].enabled -eq $false) {Invoke-Paseo @('--host',$hostAddress,'plugin','disable',$pluginId) | Write-Host}
            if ($installed[0].required -eq $true) {Invoke-Paseo @('--host',$hostAddress,'plugin','require',$pluginId) | Write-Host}
            Write-Host "Rolled back registration to $migrationSource. Original state files were retained."
        } catch {Write-Host "ROLLBACK FAILED: $($_.Exception.Message). Restore registration from $registrationBackup." -ForegroundColor Red}
    }
    Write-Host 'If configuration was saved before installation failed, its backup remains beside config.local.json.'
    exit 1
}
