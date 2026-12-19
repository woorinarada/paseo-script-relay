$ErrorActionPreference = 'Stop'
$raw = [Console]::In.ReadToEnd()
$event = $raw | ConvertFrom-Json
$allowedRoot = (Resolve-Path (Join-Path $env:CODEX_HOME '..')).Path
$cwd = [IO.Path]::GetFullPath([string]$event.cwd)
$ok = $cwd.StartsWith($allowedRoot, [StringComparison]::OrdinalIgnoreCase)
$record = [ordered]@{
  observed_at = [DateTime]::UtcNow.ToString('o')
  hook_event_name = $event.hook_event_name
  session_id = $event.session_id
  turn_id = $event.turn_id
  cwd = $event.cwd
  prompt = $event.prompt
  folder_guard = $ok
  script_exit = 0
}
$out = Join-Path $env:CODEX_HOME '..\evidence\hook-events.jsonl'
New-Item -ItemType Directory -Force (Split-Path $out) | Out-Null
($record | ConvertTo-Json -Compress) | Add-Content -LiteralPath $out -Encoding UTF8
exit 0
