# Manual development update (0.2.0-dev)

This is a breaking development change. No live install, reload, real queue send,
new release, or existing-session update was performed automatically.

## Apply and reset

1. Pause test senders. Back up local settings, Provider history and dedup/CHAT
   records. Keep the original thread IDs; new sessions are not required.
2. Use this updated source folder, not the old v0.1.0 release ZIP. When selecting
   Existing from a different folder, only settings are updated: that does NOT
   deploy the new protocol code. The installer prints code fingerprints for this
   bundle and the registered installation and refuses Existing when they differ.
   To use this folder's code, choose Migrate, or replace the code at the
   registered installation and run that installation's own Reset/installer.
   Replaced code files are not loaded until the plugin is reloaded.
3. Run a read-only preflight (replace the placeholder with your CHAT Codex UUID):

```powershell
pwsh -NoProfile -File .\Reset-Relay.ps1 -DestinationThreadId <CODEX-UUID> -InstallationAction Migrate
```

Apply in Preview after reviewing the paths. Migrate briefly stops the Provider
and installs the new registration; a same-path update needs a reload:

```powershell
pwsh -NoProfile -File .\Reset-Relay.ps1 -DestinationThreadId <CODEX-UUID> -InstallationAction Migrate -Mode Preview -Apply -Reload
```

`-Reload` is performed by the installer on the same local daemon (`--host`) and
CLI it inspected, then checks that the plugin is running. Reset keeps the existing
exclusive message limit; pass `-MaxMessageCharacters` only to change it.

Upgrading a v0.1.0 folder in place: v0.1.0 wrote machine values into the tracked
`server/location.example.json` and `notify-relay/relay.config.example.json`.
Back them up before pulling/replacing files. The installer reads the old helper
values once (when no `relay.config.local.json` exists yet) and writes the ignored
`*.local.json` files; afterwards restore the tracked templates
(`git checkout -- script-relay-provider/server/location.example.json notify-relay/relay.config.example.json`).
The Provider imports `server/location.local.json` at compile time, so run the
installer before reloading new code; without it the reload fails to load.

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

- Confirm the loaded Provider is v1: an ignored/rejected result from the v1
  Provider contains `"expectedHeader": "[RELAY v1]"`. An `ignored` /
  `missing_or_invalid_header` result without that field for a valid v1 message
  means the old Provider code is still loaded (reload or migrate it).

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

This update ran type checking, 13 Node Provider tests and Test-Relay.ps1 with mock
CLI/Simulate only. Live installer/migration/reload/delivery regression is left for
manual validation; previous v0.1.0 results must not be presented as validation
of this change.

Duplicate handling: helper records now store `bodyHash` (the v1 body without the
trailing `<paseo-message .../>` metadata) beside `contentHash` (complete text). The
same event_id with the same body but different transport metadata is reported as
`duplicate` with `transportMetadataChanged: true` (never requeued); a changed body
still stops for operator review. Records written before this change have no
`bodyHash` and keep the strict complete-text comparison.
