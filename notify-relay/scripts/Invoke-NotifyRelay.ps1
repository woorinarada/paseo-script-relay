#requires -Version 7.0
[CmdletBinding(DefaultParameterSetName='Text')]
param(
    [Parameter(Mandatory,ParameterSetName='Text')][AllowEmptyString()][string]$Message,
    [Parameter(Mandatory,ParameterSetName='File')][string]$InputPath,
    [Parameter(Mandatory)][string]$ConfigPath,
    [Parameter(Mandatory)][string]$DestinationThreadId,
    [int]$PayloadLimitExclusive=500,
    [int]$MessageLimitExclusive=1500,
    [ValidateSet('Preview','Send','Simulate')][string]$Mode='Preview',
    [ValidateSet('Queued','ResumeFailed','Unknown','Failed')][string]$Simulation='Queued'
)
$ErrorActionPreference='Stop'
if ($PSCmdlet.ParameterSetName -eq 'File') { $Message=[IO.File]::ReadAllText((Resolve-Path -LiteralPath $InputPath),[Text.Encoding]::UTF8) }
$notification=& (Join-Path $PSScriptRoot 'Read-RelayNotification.ps1') -Message $Message -PayloadLimitExclusive $PayloadLimitExclusive -MessageLimitExclusive $MessageLimitExclusive
$configFile=(Resolve-Path -LiteralPath $ConfigPath).Path
$config=Get-Content -Raw -LiteralPath $configFile | ConvertFrom-Json
if ($config.resumeTransport -and $config.resumeTransport -notin @('cli','desktop_uri')) { throw 'Unsupported resumeTransport; use cli or desktop_uri.' }
$hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Message))).ToLowerInvariant()
# contentHash preserves the complete received text (with transport metadata);
# bodyHash identifies the event itself, so a metadata-only difference is a duplicate.
$bodyHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($notification.body))).ToLowerInvariant()
$messageId=$notification.fields['event_id'].ToLowerInvariant()
$payload=$Message
$target=$DestinationThreadId
$desktopWake=($config.resume -eq $true -and $config.resumeTransport -eq 'desktop_uri')
# Build the same argv in every mode; Preview and Simulate inspect it without launching.
$cliArguments=@('queue','--thread',$target,'--message',$payload)
if ($config.resume -eq $true -and !$desktopWake) { $cliArguments+= '--resume' }
if ($Mode -eq 'Preview') {
    [ordered]@{status='preview';messageId=$messageId;destination=$target;payload=$payload;cliArguments=$cliArguments;queue='not_attempted';resume='not_attempted';resumeTransport=if ($desktopWake) {'desktop_uri'} else {'cli'};receipt='unverified'} | ConvertTo-Json -Depth 5
    return
}
$guid=[guid]::Empty
if (![guid]::TryParseExact($target,'D',[ref]$guid)) { throw 'Configure a canonical destination Codex thread UUID first.' }
if ($Mode -eq 'Send' -and $config.allowSend -ne $true) { throw 'Sending is disabled; separate approval and configuration are required.' }
$root=[string]$config.stateDirectory
if (![IO.Path]::IsPathRooted($root)) { $root=Join-Path (Split-Path $configFile) $root }
if ($Mode -eq 'Simulate') { $root=Join-Path $root 'simulation' }
[IO.Directory]::CreateDirectory($root) | Out-Null
$key=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("$target|$messageId")))
$recordPath=Join-Path $root "$key.json"
$lock=$null
try {
    # One exclusive OS handle serializes all attempts using this state directory.
    $lock=[IO.File]::Open((Join-Path $root '.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    if (Test-Path -LiteralPath $recordPath) {
        $prior=Get-Content -Raw -LiteralPath $recordPath | ConvertFrom-Json
        # Records without bodyHash predate this check: keep the strict full-text comparison.
        $sameEvent=if ($prior.bodyHash) {$prior.bodyHash -eq $bodyHash} else {$prior.contentHash -eq $hash}
        if (!$sameEvent) { throw 'Message ID reused with changed content; operator review required.' }
        [ordered]@{status='duplicate';messageId=$messageId;transportMetadataChanged=($prior.contentHash -ne $hash);previous=$prior} | ConvertTo-Json -Depth 8
        return
    }
    $record=[ordered]@{messageId=$messageId;contentHash=$hash;bodyHash=$bodyHash;destination=$target;mode=$Mode;status='uncertain';queueId=$null;resume='unknown';receipt='unverified';startedUtc=[DateTime]::UtcNow.ToString('o')}
    # Persist before launching. A crash cannot silently cause an automatic resend.
    $record | ConvertTo-Json | Set-Content -LiteralPath $recordPath -Encoding utf8
    $output=''; $exitCode=-1
    try {
        if ($Mode -eq 'Simulate') {
            $record.simulatedMessage=$cliArguments[4]
            $fakeQueue='00000000-0000-0000-0000-000000000001'
            switch ($Simulation) {
                'Queued' {$output="Queued message $fakeQueue for thread $target."; $exitCode=0}
                'ResumeFailed' {$output="Warning: message was queued, but could not resume thread ${target}: start a local daemon or specify a server with --remote`nQueued message $fakeQueue for thread $target."; $exitCode=0}
                'Unknown' {$output='unexpected response'; $exitCode=0}
                'Failed' {$output='Error: simulated failure'; $exitCode=1}
            }
        } else {
            $exe=(Get-Command -Name $config.codexExecutable -CommandType Application -ErrorAction Stop).Source
            if ([IO.Path]::GetExtension($exe) -ne '.exe') { throw 'Use a native codex.exe, not a shell wrapper.' }
            $start=[Diagnostics.ProcessStartInfo]::new()
            $start.FileName=$exe; $start.UseShellExecute=$false
            $start.RedirectStandardOutput=$true; $start.RedirectStandardError=$true
            $start.Environment['CODEX_HOME']=[string]$config.codexHome
            foreach ($arg in $cliArguments) { $start.ArgumentList.Add($arg) }
            $process=[Diagnostics.Process]::new(); $process.StartInfo=$start
            try {
                $null=$process.Start()
                $stdout=$process.StandardOutput.ReadToEndAsync(); $stderr=$process.StandardError.ReadToEndAsync()
                if (!$process.WaitForExit(60000)) { $process.Kill($true); throw 'CLI timeout; reconcile queue before retry.' }
                $output=$stdout.GetAwaiter().GetResult()+"`n"+$stderr.GetAwaiter().GetResult()
                $exitCode=$process.ExitCode
            } finally { $process.Dispose() }
        }
        $queued=[regex]::Match($output,'Queued message ([0-9a-fA-F-]{36}) for thread ([0-9a-fA-F-]{36})')
        if ($queued.Success -and $queued.Groups[2].Value -eq $target) {
            $record.status='queued'; $record.queueId=$queued.Groups[1].Value
            $record.resume=if ($config.resume -ne $true) {'not_requested'} elseif ($output -match 'could not resume thread') {'failed'} else {'no_failure_reported'}
            if ($desktopWake) {
                # Commit queue acceptance before wake. Wake errors must never
                # erase acceptance or make a caller requeue an existing event.
                $record.resume='not_attempted'
                $record | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $recordPath -Encoding utf8
                try {
                    $record.wake=& (Join-Path $PSScriptRoot 'Invoke-CodexDesktopWake.ps1') -DestinationThreadId $target -Mode $Mode
                    $record.resume=if ($Mode -eq 'Simulate') {'wake_simulated'} else {'wake_requested'}
                } catch {
                    $record.resume='failed'
                    $record.wakeError=$_.Exception.Message
                }
            }
        }
        $record.exitCode=$exitCode; $record.cliOutput=$output
    } catch { $record.error=$_.Exception.Message }
    $record.finishedUtc=[DateTime]::UtcNow.ToString('o')
    $temp="$recordPath.tmp"
    $record | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $temp -Encoding utf8
    [IO.File]::Move($temp,$recordPath,$true)
    $record | ConvertTo-Json -Depth 6
} finally { if ($lock) { $lock.Dispose() } }
