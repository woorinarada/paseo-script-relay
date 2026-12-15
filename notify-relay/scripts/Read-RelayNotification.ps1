#requires -Version 7.0
param([Parameter(Mandatory)][string]$Message,[int]$PayloadLimitExclusive=500,[int]$MessageLimitExclusive=1500)
$ErrorActionPreference='Stop'
function Count-CodePoints([string]$Value) {$n=0;foreach($rune in $Value.EnumerateRunes()){$n++};return $n}
if ($PayloadLimitExclusive -lt 1 -or $MessageLimitExclusive -lt 1) {throw 'Invalid message limits'}
if ((Count-CodePoints $Message) -ge $MessageLimitExclusive) {throw 'message_too_long'}
if ($Message -cnotmatch '^\[RELAY v1\](?:\r?\n|$)') {throw 'missing_or_invalid_header'}
$body=[regex]::Replace($Message,'\r?\n\r?\n<paseo-message\b[^\r\n]*/>\s*$','')
$count=Count-CodePoints $body
if ($count -ge $PayloadLimitExclusive) {throw 'payload_too_long'}
$keys=@('event_id','source_server','source_agent','task_id','target_thread','status','action')
$fields=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
foreach($line in ($body -split '\r?\n' | Select-Object -Skip 1)) {
    if (!$line.Trim()) {continue}
    $match=[regex]::Match($line,'^([a-z_]+):[ \t]*(\S[^\r\n]*)$')
    if (!$match.Success -or $match.Groups[1].Value -cnotin $keys -or $fields.ContainsKey($match.Groups[1].Value)) {throw 'invalid_or_duplicate_field'}
    $fields.Add($match.Groups[1].Value,$match.Groups[2].Value.Trim())
}
foreach($key in $keys) {if (!$fields.ContainsKey($key) -or !$fields[$key]) {throw 'missing_field'}}
foreach($key in @('event_id','source_agent','target_thread')) {
    if ($fields[$key] -notmatch '^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$') {throw 'invalid_uuid'}
}
if ($fields['status'] -cnotin @('running','completed','failed','blocked','waiting_input','cancelled')) {throw 'invalid_status'}
[pscustomobject]@{fields=$fields;payloadCharacterCount=$count;body=$body}
