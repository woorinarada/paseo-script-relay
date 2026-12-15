# Current development validation

The breaking v1/local-settings update passes type checking, 13 Node Provider tests
(the v0.1.0 regression intent restored in v1 form, including real PowerShell
Preview and helper Simulate) and Test-Relay.ps1 (helper, installer, path switch/
migration/Reset reload with a mock CLI, bundle). Live install, migration, reload,
queue and final ChatGPT checks were NOT run for this update.
The sections below describe the earlier baseline, not proof of this new build.
See MANUAL-UPDATE.md for the user-run verification plan.

# Validation and publication scope

## Reused functional evidence

The existing private deployment verified CLI queue insertion, Desktop wake of an
existing Codex CHAT thread, and one synthetic event appearing unchanged in the
final ChatGPT history with a receiver response. Desktop 26.1209.5187.0, CLI 0.171.0
and Paseo 0.21.3 were used. Private identifiers, messages and operational logs are
not included. A separate remote-origin regression reached the receiver and queue;
its final receipt was not independently confirmed before that test was stopped.
No new live delivery is necessary to validate the public-source packaging changes.

## Public source checks

Run the commands in README. Tests cover SDK event contracts; no model catalog;
exact Korean/newline/quote content; code-point boundaries; per-message failure
recovery; config snapshots; persistence replay without helper execution; raw argv;
event ID priority; duplicate/uncertain guards; queue/wake separation; wake failure
without requeue; install/update/CheckOnly; path conflict selection; migration state
copies and rollback; sanitized ZIP extraction and root installation with mock CLI.
Public tests generate their own config and discovery stubs, never contact a daemon
for mutation, and never run codex queue or Desktop wake.

## Not established

Full clean-machine live setup; arbitrary Desktop/Paseo versions; live registration
migration with existing-agent reconnect; locked screen/logout/Windows service
startup; queue batching/multi-sender bursts; exactly-once transport; permanent
unattended operation across all destination approval/account states. Migration
rollback is best-effort and is not an atomic transaction with the daemon.

## Disclosure review

Only selected project-owned source/tests and newly written public documentation
are prepared in a fresh directory. Old Git history, private deployment skill,
logs, credentials, machine settings, session IDs and company context are excluded.
Example UUIDs are deliberately repeated-digit synthetic values. ZIP generation
resets install paths, destination and Preview gates. Review every tracked blob,
commit metadata and release entry before publication. The historical installed
environment remains independent and must not be changed by publication tests.
