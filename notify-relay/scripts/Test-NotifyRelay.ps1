#requires -Version 7.0
$ErrorActionPreference='Stop'
$helper=Join-Path $PSScriptRoot 'Invoke-NotifyRelay.ps1'
$temp=Join-Path ([IO.Path]::GetTempPath()) ('notify-relay-test-'+[guid]::NewGuid())
$null=[IO.Directory]::CreateDirectory($temp)
$cfg=Join-Path $temp 'config.json'
@{codexHome='unused';codexExecutable='DO-NOT-EXECUTE.exe';stateDirectory=(Join-Path $temp 'state');allowSend=$false;resume=$true} | ConvertTo-Json | Set-Content $cfg
$target='11111111-1111-1111-1111-111111111111'
$text='[작업 통보 / RELAY]' + "`r`nevent_id: test-1`r`n통보 ID: fallback-id`r`n작업명: 테스트`n" + '$(throw "INJECTION") ` & | ; "한글"' + "`r`n<paseo-message message-id=`"fallback-paseo`"/>`r`n  "
$base=@{ConfigPath=$cfg;DestinationThreadId=$target;Message=$text}
$preview=& $helper @base -Mode Preview | ConvertFrom-Json
if (![string]::Equals($preview.payload,$text,[StringComparison]::Ordinal) -or ![string]::Equals($preview.cliArguments[4],$text,[StringComparison]::Ordinal)) {throw 'Payload changed'}
if ($preview.messageId -ne 'test-1') {throw 'event_id priority'}
$jsonEvent=$text.Replace('event_id: test-1','{"event_id": "json-event"}')
$jsonPreview=& $helper -ConfigPath $cfg -DestinationThreadId $target -Message $jsonEvent -Mode Preview | ConvertFrom-Json
if ($jsonPreview.messageId -ne 'json-event') {throw 'JSON event_id'}
$fallback=$text.Replace('event_id: test-1','no event')
$fallbackPreview=& $helper -ConfigPath $cfg -DestinationThreadId $target -Message $fallback -Mode Preview | ConvertFrom-Json
if ($fallbackPreview.messageId -ne 'fallback-paseo') {throw 'Paseo fallback'}
$fallback=$fallback.Replace('<paseo-message message-id="fallback-paseo"/>','')
$fallbackPreview=& $helper -ConfigPath $cfg -DestinationThreadId $target -Message $fallback -Mode Preview | ConvertFrom-Json
if ($fallbackPreview.messageId -ne 'fallback-id') {throw 'Notification ID fallback'}
$inputFile=Join-Path $temp 'message.txt'
[IO.File]::WriteAllText($inputFile,$text,[Text.UTF8Encoding]::new($false))
$filePreview=& $helper -ConfigPath $cfg -DestinationThreadId $target -InputPath $inputFile -Mode Preview | ConvertFrom-Json
if (![string]::Equals($filePreview.cliArguments[4],$text,[StringComparison]::Ordinal)) {throw 'File input changed'}
$first=& $helper @base -Mode Simulate -Simulation ResumeFailed | ConvertFrom-Json
if ($first.status -ne 'queued' -or $first.resume -ne 'failed' -or $first.receipt -ne 'unverified') {throw 'Resume failure classification'}
if (![string]::Equals($first.simulatedMessage,$text,[StringComparison]::Ordinal)) {throw 'Simulated argv changed'}
$second=& $helper @base -Mode Simulate | ConvertFrom-Json
if ($second.status -ne 'duplicate') {throw 'Duplicate guard'}
$base.Message=$text.Replace('test-1','test-2')
$unknown=& $helper @base -Mode Simulate -Simulation Unknown | ConvertFrom-Json
$blocked=& $helper @base -Mode Simulate | ConvertFrom-Json
if ($unknown.status -ne 'uncertain' -or $blocked.status -ne 'duplicate') {throw 'Uncertain retry guard'}
$base.Message=$text
$base.DestinationThreadId='22222222-2222-2222-2222-222222222222'
$other=& $helper @base -Mode Simulate | ConvertFrom-Json
if ($other.status -ne 'queued') {throw 'Destination isolation'}
$blockedSend=$false
try { & $helper @base -Mode Send | Out-Null } catch {$blockedSend=$true}
if (!$blockedSend) {throw 'Disabled send not blocked'}
$base.DestinationThreadId='not-configured'
$invalid=$false
try { & $helper @base -Mode Simulate | Out-Null } catch {$invalid=$true}
if (!$invalid) {throw 'Invalid target accepted'}
$desktopConfig=Get-Content -Raw -LiteralPath $cfg | ConvertFrom-Json
$desktopConfig | Add-Member -NotePropertyName resumeTransport -NotePropertyValue desktop_uri
$desktopConfig | ConvertTo-Json | Set-Content -LiteralPath $cfg
$base.DestinationThreadId=$target
$base.Message=$text.Replace('test-1','desktop-wake-1')
$desktopPreview=& $helper @base -Mode Preview | ConvertFrom-Json
if ($desktopPreview.cliArguments -contains '--resume') {throw 'Desktop mode must use queue-only CLI'}
if ($desktopPreview.resumeTransport -ne 'desktop_uri' -or $desktopPreview.cliArguments[4] -cne $base.Message) {throw 'Desktop Preview changed payload'}
$desktopResult=& $helper @base -Mode Simulate | ConvertFrom-Json
if ($desktopResult.status -ne 'queued' -or $desktopResult.resume -ne 'wake_simulated' -or $desktopResult.wake.queue -ne 'not_attempted') {throw 'Desktop wake classification'}
if ($desktopResult.wake.uri -ne "codex://threads/wake/$target" -or $desktopResult.receipt -ne 'unverified') {throw 'Wake URI or receipt incorrect'}
$desktopDuplicate=& $helper @base -Mode Simulate | ConvertFrom-Json
if ($desktopDuplicate.status -ne 'duplicate') {throw 'Desktop duplicate requeued'}
$base.Message=$text.Replace('test-1','desktop-unknown-1')
$desktopUnknown=& $helper @base -Mode Simulate -Simulation Unknown | ConvertFrom-Json
if ($desktopUnknown.status -ne 'uncertain' -or $desktopUnknown.PSObject.Properties.Name -contains 'wake') {throw 'Wake attempted before queue confirmation'}
$wakeScript=Join-Path $PSScriptRoot 'Invoke-CodexDesktopWake.ps1'
$badWake=$false
try { & $wakeScript -DestinationThreadId "${target}?prompt=injected" -Mode Preview | Out-Null } catch { $badWake=$true }
if (!$badWake) {throw 'Wake URI accepted injected arguments'}
$isolated=Join-Path $temp 'wake-failure'
$null=[IO.Directory]::CreateDirectory($isolated)
Copy-Item -LiteralPath $helper -Destination (Join-Path $isolated 'Invoke-NotifyRelay.ps1')
Set-Content -LiteralPath (Join-Path $isolated 'Invoke-CodexDesktopWake.ps1') -Value 'throw "mock Desktop dispatch failure"'
$base.Message=$text.Replace('test-1','desktop-failure-1')
$wakeFailure=& (Join-Path $isolated 'Invoke-NotifyRelay.ps1') @base -Mode Simulate | ConvertFrom-Json
if ($wakeFailure.status -ne 'queued' -or $wakeFailure.resume -ne 'failed' -or !$wakeFailure.queueId) {throw 'Wake failure lost queue acceptance'}
$afterFailure=& $helper @base -Mode Simulate | ConvertFrom-Json
if ($afterFailure.status -ne 'duplicate' -or $afterFailure.previous.queueId -ne $wakeFailure.queueId) {throw 'Wake failure caused a requeue'}
$desktopConfig.resumeTransport='untrusted-transport'
$desktopConfig | ConvertTo-Json | Set-Content -LiteralPath $cfg
$badTransport=$false
try { & $helper @base -Mode Preview | Out-Null } catch {$badTransport=$true}
if (!$badTransport) {throw 'Unknown transport accepted'}
"PASS: exact raw argv (Preview/Simulate/file), event_id priority (text/JSON), fallback IDs, resume failure, deduplication, uncertain retry guard, destination isolation, disabled send, UUID validation. No CLI launched. Test records: $temp"
"PASS: Desktop queue-only argv, separate wake state, deduplication, uncertain queue does not wake, strict wake UUID, wake failure retains queue ID without requeue, unknown transport rejected. No Desktop launched."
