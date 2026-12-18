#requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][guid]$RelayId,
    [Parameter(Mandatory,ParameterSetName='Success')][guid]$Accepted,
    [Parameter(Mandatory,ParameterSetName='Error')][ValidateSet('invalid_message','send_failed','uncertain')][string]$Failure
)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
$dir=Join-Path $root 'relay-state'
[IO.Directory]::CreateDirectory($dir) | Out-Null
$file=Join-Path $dir "alerts-$RelayId.json"
$guard=[IO.File]::Open("$file.lock",'OpenOrCreate','Write','None')
try {
    $state=if(Test-Path -LiteralPath $file){
        Get-Content -Raw -LiteralPath $file | ConvertFrom-Json -AsHashtable
    } else {@{lastTarget='';lastAttempt=0L;pending=0}}
    $result=@{notify=$false}
    if($PSCmdlet.ParameterSetName -eq 'Success'){
        if($Accepted -eq $RelayId -or $Accepted -eq [guid]::Empty){throw 'Invalid destination'}
        $state.lastTarget=$Accepted.ToString('D')
    } else {
        $now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $state.pending++
        if($state.lastTarget -and ($now-$state.lastAttempt) -ge 3600){
            # Reserve before sending. Even an uncertain alert must not cause a retry loop.
            $target=[guid]::ParseExact($state.lastTarget,'D')
            if($target -eq $RelayId){throw 'Self target'}
            $result=@{notify=$true;threadId=$target.ToString('D');prompt="[RELAY ERROR] latest=$Failure count=$($state.pending)"}
            $state.lastAttempt=$now
            $state.pending=0
        }
    }
    $temp="$file.tmp"
    [IO.File]::WriteAllText($temp,($state|ConvertTo-Json))
    [IO.File]::Move($temp,$file,$true)
    $result | ConvertTo-Json -Compress
} finally {$guard.Dispose()}
