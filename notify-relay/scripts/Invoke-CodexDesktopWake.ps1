#requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$DestinationThreadId,
    [ValidateSet('Preview','Send','Simulate')][string]$Mode='Preview'
)
$ErrorActionPreference='Stop'
$thread=[guid]::Empty
if (![guid]::TryParseExact($DestinationThreadId,'D',[ref]$thread)) { throw 'A canonical destination thread UUID is required.' }
# Installed Desktop 26.1209: wakeQueuedThread checks thread/queue/list, then
# resumes that existing thread. No prompt, new thread, queue insertion or UI input.
$uri="codex://threads/wake/$($thread.ToString('D'))"
$result=[ordered]@{transport='desktop_uri';uri=$uri;status='not_attempted';queue='not_attempted';receipt='unverified'}
if ($Mode -eq 'Send') {
    if (!$IsWindows) { throw 'Desktop wake currently requires Windows and the registered codex URI handler.' }
    $start=[Diagnostics.ProcessStartInfo]::new()
    $start.FileName=$uri
    $start.UseShellExecute=$true
    $start.WindowStyle=[Diagnostics.ProcessWindowStyle]::Hidden
    $process=[Diagnostics.Process]::Start($start)
    if ($process) { $process.Dispose() }
    # OS dispatch is not proof of resume or final delivery.
    $result.status='requested'
} elseif ($Mode -eq 'Simulate') { $result.status='simulated' }
[pscustomobject]$result
