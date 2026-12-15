# v0.1.0 — Experimental Windows relay

Initial public release of the no-model Paseo Script Relay Provider, PowerShell
queue/wake helper, root installer and English/Korean documentation.

- Existing Codex thread queue insertion and Desktop wake without creating a server.
- Complete original-text forwarding, event IDs, persistent duplicate/uncertain guards.
- Per-message failure recovery, configurable exclusive character limit (default 1500).
- Install/update/path selection, record-preserving migration and rollback attempts.
- CHAT-RELAY setup guide and synthetic sender example.

Tested integration versions: Paseo 0.21.3, Codex CLI 0.171.0,
Codex Desktop 26.1209.5187.0. Requires Windows and PowerShell 7.
Consumers do not need SDK development dependencies. Select your own CHAT model;
5.6 Luna/low was a tested example. CHAT uses quota; the Provider does not infer.

Public-source validation: TypeScript check and 11 Provider tests passed;
helper Preview/Simulate, mock install/update/CheckOnly, migration/rollback and
ZIP extraction/root-install tests passed. No live operations were changed by
these tests. An existing deployment previously verified a synthetic final
ChatGPT receipt; the public package was not tested on an unrelated clean machine.

Known limits: Desktop wake URI is version-dependent; dispatch is not a receipt;
live migration reconnect, queue batching/bursts and logout/service startup are
not established. No exactly-once guarantee or automatic resend. Use Preview
first, approve the CHAT work/destination scope, and preserve all delivery records.

Project-owned files: MIT. SDKs/products remain separately licensed and are not
bundled. See THIRD-PARTY-NOTICES.md. No private deployment history or operational
logs are included. Verify the ZIP against the attached SHA256SUMS.txt.
