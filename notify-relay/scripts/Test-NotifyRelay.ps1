#requires -Version 7.0
$ErrorActionPreference='Stop'
$helper=Join-Path $PSScriptRoot 'Invoke-NotifyRelay.ps1'
$root=Join-Path ([IO.Path]::GetTempPath()) ('relay-v1-'+[guid]::NewGuid())
[IO.Directory]::CreateDirectory($root)|Out-Null
$cfg=Join-Path $root 'config.local.json'
@{codexHome='unused';codexExecutable='DO-NOT-EXECUTE.exe';stateDirectory=$root;allowSend=$false;resume=$true;resumeTransport='desktop_uri'}|ConvertTo-Json|Set-Content $cfg
$text=@'
[RELAY v1]
event_id: 11111111-1111-4111-8111-111111111111
source_server: srv_example
source_agent: 22222222-2222-4222-8222-222222222222
task_id: DEMO-001
target_thread: 33333333-3333-4333-8333-333333333333
status: completed
action: 한글 "따옴표" 😀 $(throw "NO") ` & | ;
'@
$raw=$text+"`n`n<paseo-message message-id=`"example`"/>"
$params=@{Message=$raw;ConfigPath=$cfg;DestinationThreadId='44444444-4444-4444-8444-444444444444'}
$preview=& $helper @params -Mode Preview|ConvertFrom-Json
if($preview.payload -cne $raw -or $preview.cliArguments[4] -cne $raw){throw 'Original changed'}
foreach($bad in @(($raw.Replace('[RELAY v1]','[작업 통보 / RELAY]')),($text+"`nstatus: failed"),($text.Replace('status: completed','status: invalid')))){
 $failed=$false;try{& $helper -Message $bad -ConfigPath $cfg -DestinationThreadId $params.DestinationThreadId -Mode Preview|Out-Null}catch{$failed=$true}
 if(!$failed){throw 'Invalid protocol accepted'}
}
$one=& $helper @params -Mode Simulate|ConvertFrom-Json
$two=& $helper @params -Mode Simulate|ConvertFrom-Json
if($one.status -ne 'queued' -or $one.resume -ne 'wake_simulated' -or $two.status -ne 'duplicate'){throw 'Queue/wake/dedup regression'}
Write-Host 'PASS: v1 validation, exact original, Korean/quotes/emoji, duplicate/status errors, queue/wake separation; Preview/Simulate only.'

# Restored v0.1.0 regression intent, rewritten for RELAY v1.
function New-Event([string]$EventId,[string]$Metadata='') {
    $value=$text.Replace('11111111-1111-4111-8111-111111111111',$EventId)
    if($Metadata){$value+="`n`n<paseo-message message-id=`"$Metadata`"/>"}
    return $value
}
function Assert-Throws([scriptblock]$Block,[string]$Message) {$threw=$false;try{& $Block|Out-Null}catch{$threw=$true};if(!$threw){throw $Message}}
$target=$params.DestinationThreadId
$base=@{ConfigPath=$cfg;DestinationThreadId=$target}
# The reported 260-character synthetic original passes the helper unchanged.
$synthetic="[RELAY v1]`nevent_id: e37f20b1-13f4-4d7b-b89f-a0f34365b86a`nsource_server: srv_SYNTHETIC001`nsource_agent: 00000000-0000-4000-8000-000000000260`ntask_id: RELAY-V1-SYNTHETIC-20261216`ntarget_thread: 11111111-1111-4111-8111-000000000260`nstatus: completed`naction: none"
if($synthetic.Length -ne 260){throw 'Synthetic fixture length'}
$syntheticPreview=& $helper @base -Message $synthetic -Mode Preview|ConvertFrom-Json
if($syntheticPreview.payload -cne $synthetic -or $syntheticPreview.messageId -ne 'e37f20b1-13f4-4d7b-b89f-a0f34365b86a'){throw '260-character synthetic changed or rejected'}
# File input is byte-exact (UTF-8, CRLF, trailing metadata).
$crlf=(New-Event 'aaaaaaaa-0000-4000-8000-000000000001' 'file').Replace("`n","`r`n")
$inputFile=Join-Path $root 'message.txt'
[IO.File]::WriteAllText($inputFile,$crlf,[Text.UTF8Encoding]::new($false))
$filePreview=& $helper @base -InputPath $inputFile -Mode Preview|ConvertFrom-Json
if($filePreview.cliArguments[4] -cne $crlf){throw 'File input changed'}
# Uncertain retry guard: an unknown queue response is never retried automatically.
$uncertainEvent=New-Event 'aaaaaaaa-0000-4000-8000-000000000002'
$unknown=& $helper @base -Message $uncertainEvent -Mode Simulate -Simulation Unknown|ConvertFrom-Json
$blocked=& $helper @base -Message $uncertainEvent -Mode Simulate|ConvertFrom-Json
if($unknown.status -ne 'uncertain' -or $unknown.PSObject.Properties.Name -contains 'wake' -or $blocked.status -ne 'duplicate' -or $blocked.previous.status -ne 'uncertain'){throw 'Uncertain retry guard or wake-before-queue'}
# Event identity ignores transport metadata but never a changed body.
$metaEvent=New-Event 'aaaaaaaa-0000-4000-8000-000000000003' 'first'
$metaFirst=& $helper @base -Message $metaEvent -Mode Simulate|ConvertFrom-Json
$metaSecond=& $helper @base -Message (New-Event 'aaaaaaaa-0000-4000-8000-000000000003' 'second') -Mode Simulate|ConvertFrom-Json
if($metaFirst.status -ne 'queued' -or !$metaFirst.bodyHash -or $metaSecond.status -ne 'duplicate' -or $metaSecond.transportMetadataChanged -ne $true -or $metaSecond.previous.queueId -ne $metaFirst.queueId){throw 'Metadata-only resend was not a duplicate'}
Assert-Throws {& $helper @base -Message ($metaEvent.Replace('action: ','action: changed ')) -Mode Simulate} 'Changed body reused an event_id'
# Records from before bodyHash keep strict full-text comparison.
$legacyEvent=New-Event 'aaaaaaaa-0000-4000-8000-000000000004' 'legacy'
$legacyKey=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("$target|aaaaaaaa-0000-4000-8000-000000000004")))
[ordered]@{messageId='aaaaaaaa-0000-4000-8000-000000000004';contentHash='0000';destination=$target;status='queued'}|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $root "simulation\$legacyKey.json")
Assert-Throws {& $helper @base -Message $legacyEvent -Mode Simulate} 'Legacy record without bodyHash was not compared strictly'
# Destination isolation, disabled Send and canonical target validation.
$isolated=& $helper -ConfigPath $cfg -DestinationThreadId '55555555-5555-4555-8555-555555555555' -Message $raw -Mode Simulate|ConvertFrom-Json
if($isolated.status -ne 'queued'){throw 'Destination isolation'}
Assert-Throws {& $helper @base -Message (New-Event 'aaaaaaaa-0000-4000-8000-000000000005') -Mode Send} 'Disabled send not blocked'
Assert-Throws {& $helper -ConfigPath $cfg -DestinationThreadId 'not-configured' -Message (New-Event 'aaaaaaaa-0000-4000-8000-000000000006') -Mode Simulate} 'Invalid target accepted'
# Desktop transport queues without --resume; wake URI is strict.
if($preview.cliArguments -contains '--resume' -or $preview.resumeTransport -ne 'desktop_uri'){throw 'Desktop mode must use queue-only CLI'}
if($one.wake.uri -ne "codex://threads/wake/$target" -or $one.wake.queue -ne 'not_attempted' -or $one.receipt -ne 'unverified'){throw 'Wake URI or receipt incorrect'}
Assert-Throws {& (Join-Path $PSScriptRoot 'Invoke-CodexDesktopWake.ps1') -DestinationThreadId "${target}?prompt=injected" -Mode Preview} 'Wake URI accepted injected arguments'
# Wake failure keeps queue acceptance and never requeues.
$wakeDir=Join-Path $root 'wake-failure'
[IO.Directory]::CreateDirectory($wakeDir)|Out-Null
foreach($name in @('Invoke-NotifyRelay.ps1','Read-RelayNotification.ps1')){Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $wakeDir}
Set-Content -LiteralPath (Join-Path $wakeDir 'Invoke-CodexDesktopWake.ps1') -Value 'throw "mock Desktop dispatch failure"'
$wakeEvent=New-Event 'aaaaaaaa-0000-4000-8000-000000000007'
$wakeFailure=& (Join-Path $wakeDir 'Invoke-NotifyRelay.ps1') @base -Message $wakeEvent -Mode Simulate|ConvertFrom-Json
if($wakeFailure.status -ne 'queued' -or $wakeFailure.resume -ne 'failed' -or !$wakeFailure.queueId){throw 'Wake failure lost queue acceptance'}
$afterFailure=& $helper @base -Message $wakeEvent -Mode Simulate|ConvertFrom-Json
if($afterFailure.status -ne 'duplicate' -or $afterFailure.previous.queueId -ne $wakeFailure.queueId){throw 'Wake failure caused a requeue'}
# Unknown transport is rejected.
$badCfg=Join-Path $root 'bad-transport.json'
@{stateDirectory=$root;allowSend=$false;resume=$true;resumeTransport='untrusted-transport'}|ConvertTo-Json|Set-Content $badCfg
Assert-Throws {& $helper -ConfigPath $badCfg -DestinationThreadId $target -Message $raw -Mode Preview} 'Unknown transport accepted'
Write-Host "PASS: 260-char synthetic, file input, uncertain retry guard, wake only after queue, metadata-only duplicate / changed body rejected / legacy strict hash, destination isolation, disabled Send, UUID and wake URI validation, wake failure without requeue, unknown transport. No CLI or Desktop launched. $root"
