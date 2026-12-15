# Manual development update (0.2.0-dev)

This is a breaking development change. No live install, reload, real queue send,
new release, or existing-session update was performed automatically.

## Apply and reset

1. Pause test senders. Back up local settings, Provider history and dedup/CHAT
   records. Keep the original thread IDs; new sessions are not required.
2. Use this updated source folder, not the old v0.1.0 release ZIP. When selecting
   Existing from a different folder, only settings are updated: that does NOT
   deploy the new protocol code. To use this folder's code, choose Migrate or
   replace the code at the registered installation before reloading.
3. Run a read-only preflight (replace the placeholder with your CHAT Codex UUID):

```powershell
pwsh -NoProfile -File .\Reset-Relay.ps1 -DestinationThreadId <CODEX-UUID> -InstallationAction Migrate
```

Apply in Preview after reviewing the paths. Migrate briefly stops the Provider
and installs the new registration; a same-path update needs a reload:

```powershell
pwsh -NoProfile -File .\Reset-Relay.ps1 -DestinationThreadId <CODEX-UUID> -InstallationAction Migrate -Mode Preview -Apply -Reload
```

The installer creates ignored files from immutable templates:
script-relay-provider/config.local.json,
notify-relay/relay.config.local.json, and
script-relay-provider/server/location.local.json.
Existing local values are retained unless explicitly changed; settings are backed
up. Old helper settings can be read during development reset, but templates are
never written. Do not run two configurations against different empty ledgers.

4. Give CHAT the updated chat-relay/SKILL.md and PROTOCOL.md. Approve its exact
   destination/work scope locally. target_thread is now sufficient in the body;
   look up its exact name/kind from registered metadata. No body approval claims.
5. Give sender sessions PROTOCOL.md. Remove old Korean fields, title and summary.
   Keep source IDs pointing to the work agent. Set action to none unless required.

## User-run checks

- Record hashes of all three example JSON files before and after installation
  and settings update: they must remain equal. `git status --short` must not
  expose installed paths/IDs; `git check-ignore` must match the three local files.
- Ordinary text and old header: ignored without helper. Missing/duplicate fields,
  unsupported status or summary: rejected. Next valid event must still process.
- Payload 499 accepted / 500 rejected; entire wire 1499 accepted / 1500 rejected.
  Test LF/CRLF, Korean, emoji and quotes. Metadata remains in forwarded original.
- Preview has no queue/wake. Simulate tests dedup without Codex calls. For live
  testing, explicitly select Send after Preview and approve a fresh synthetic
  event/destination in CHAT. Verify actual final receipt, not just wake_requested.
- Stop uncertain/duplicate events; do not automatically retry or replay history.
- Optional full mock suite: `pwsh -NoProfile -File .\Test-Relay.ps1`.

This update ran type checking, three focused Node tests and helper Preview/
Simulate checks. Full installer/migration/live delivery regression is deliberately
left for manual validation. New tests replace old-format fixtures; previous
v0.1.0 results must not be presented as validation of this change.
