$ErrorActionPreference='Stop'
$dir=Join-Path ([IO.Path]::GetTempPath()) ("relay-alert-"+[guid]::NewGuid())
$chat=Join-Path $dir 'chat-relay'
[IO.Directory]::CreateDirectory($chat)|Out-Null
Copy-Item -LiteralPath (Join-Path (Split-Path (Split-Path $PSScriptRoot)) 'chat-relay\Alert.ps1') -Destination $chat
$script=Join-Path $chat 'Alert.ps1'
$id=New-Guid
$a=New-Guid
$b=New-Guid
function Get-TestAlert { & $script -RelayId $id -Failure invalid_message | ConvertFrom-Json }
if((Get-TestAlert).notify){throw 'No previous target'}
& $script -RelayId $id -Accepted $a | Out-Null
$first=Get-TestAlert
if(!$first.notify -or $first.threadId -ne $a.ToString()){throw 'First alert'}
if((Get-TestAlert).notify -or (Get-TestAlert).notify){throw 'Not throttled'}
& $script -RelayId $id -Accepted $b | Out-Null
$file=Join-Path $dir "relay-state\alerts-$id.json"
$state=Get-Content -Raw $file|ConvertFrom-Json
$state.lastAttempt-=3601
$state|ConvertTo-Json|Set-Content $file
$next=Get-TestAlert
if(!$next.notify -or $next.threadId -ne $b.ToString() -or $next.prompt -notmatch 'count=3$'){throw 'Wrong aggregate'}
Write-Host 'PASS: alert throttling, rollover count, last successful target.'
