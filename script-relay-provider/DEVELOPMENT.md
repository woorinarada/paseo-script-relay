# Development

See the root README for pinned dependencies and test commands. Runtime source is
in server/, registered from index.server.ts through the public Paseo Provider SDK.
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
retry loop to address an uncertain queue. See VALIDATION.md for practical limits.
