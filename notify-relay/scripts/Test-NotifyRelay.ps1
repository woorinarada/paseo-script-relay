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
