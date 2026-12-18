# Current development update

Only RELAY v1 is accepted. server/protocol.ts and Read-RelayNotification.ps1
validate the same seven fields and separate body/wire length without changing
forwarded text. Config templates remain immutable; generated *.local.json files
are ignored and excluded from ZIP. Run setup before plugin load and npm lifecycle
hooks before development typecheck/tests. See README.md for installation.

# Development

See the root README for pinned dependencies and test commands. Runtime source is
in script-relay-provider/server/, registered from index.server.ts through the public Paseo Provider SDK.
Configuration is read once per Provider registration/runner. After installation,
the generated JSON path pointer identifies the local config file; an explicit
PASEO_SCRIPT_RELAY_CONFIG environment variable retains priority.

The SDK exposes completed/failed/canceled turn states, not ignored/rejected states.
Business outcomes are JSON timeline results followed by a completed turn so a bad
message does not poison the receiver. session.persistence restores stored history
without sending another prompt or rerunning the helper. State must be retained.
Provider/history schema validation uses the installed pinned SDK. No internal
Paseo module imports or external model calls are used.

The fixed PowerShell bootstrap reads a UTF-8 message file. Native ArgumentList
passes the message to codex.exe. Queue acceptance is recorded before Desktop wake;
dispatch does not prove turn execution or final delivery. Do not introduce a
retry loop to address an uncertain queue.

## Local checks

Run `pwsh -NoProfile -File ./Test-Relay.ps1` from the root for isolated PowerShell
checks. In script-relay-provider, install the pinned development dependencies
with npm install, then run npm run typecheck and npm test. Test the bundle
with a clean extraction. Never include local settings, backups or state.

Mock tests cannot verify Windows URI dispatch, account access or final receipt.
For a live check use the one-event procedure in README.md. Keep the sender
paused during maintenance. Preserve bodyHash (body only) and contentHash
(entire message) when inspecting duplicate events. A metadata change alone
does not authorize a second delivery.
