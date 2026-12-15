# Paseo Script Relay

[한국어 안내](README.ko.md) · [CHAT-RELAY setup](CHAT-RELAY-SETUP.md) · [Validation](VALIDATION.md)

**Keep your orchestration tools. Close the communication loop.**

Delegate tasks from ChatGPT to external AI agents using your existing tools,
and receive status notifications back in the original conversation.

An experimental Windows integration for Paseo, with pasear (MCP) as an example
of the existing outbound task delegation path.

The goal is to keep the ChatGPT conversation that already knows your working context
as your command center. In the tested setup, no direct external delivery path to
that conversation was available, so a Codex thread serves as the return bridge.
The notification is a trigger, not a full report: the original conversation can
retrieve detailed results through its existing tools and decide what to do next.

## How it works

```mermaid
flowchart TD
    A["Original ChatGPT conversation"]
    subgraph OUT["Existing outbound path"]
        B["pasear (MCP) or other configured tools"]
        C["Paseo work agent (Claude Code, Codex, etc.)"]
        B --> C
    end
    subgraph RET["Return path — this project"]
        D["Script Relay Provider (no model calls)"]
        E["PowerShell helper (queue + wake)"]
        F["Codex CHAT-RELAY (uses model quota)"]
        D --> E --> F
    end
    A -->|"Task request"| B
    C -->|"Status notification"| D
    F -->|"Forward original status text"| A
```

The Provider validates incoming notifications. The helper preserves the original
text, deduplicates events, queues them in an existing Codex thread and requests
Desktop wake. CHAT-RELAY verifies the destination and forwards the notification.
Detailed work results stay in the work session.

This project supplies the return path, not the outbound dispatcher. Other
orchestration platforms or applications may be able to reuse the helper, but
those integrations have not been validated.

## Requirements

- Windows; PowerShell 7; running, authenticated Paseo Desktop **0.21.3**.
  The manifest accepts `>=0.21.3 <0.22.0`; other versions in that range are not independently tested.
- Codex CLI on PATH (`codex.exe`); tested **0.171.0**.
- Signed-in Codex Desktop, tested **26.1209.5187.0**, and the registered `codex:` handler.
- An existing Codex CHAT-RELAY thread with the app tools needed to find, send to,
  and read ChatGPT threads. A generic CLI/Paseo Codex session may not expose them.
- Trusted Paseo plugins enabled by the user. The installer does not change that setting.

No LLM/API call is made by this Provider. CHAT-RELAY does use a model and account
quota. Choose a model available in your account; **5.6 Luna / low** is a previously
tested example, not a requirement or a guarantee of minimum usage.

## Install

Download the ZIP from [Releases](https://github.com/woorinarada/paseo-script-relay/releases),
extract it to a permanent directory, and run **Install-ScriptRelay.cmd at the root**.
You can also clone the repository and run the same command. It asks for:

1. Destination **Codex CHAT-RELAY thread UUID** (not a Paseo agent ID or the final ChatGPT ID).
2. `Preview` or `Send` (default: Preview for a fresh install).
3. Exclusive character limit (default 1500: 1499 accepted, 1500 rejected).

The installer discovers Paseo, derives package paths, writes both send gates,
backs up existing settings, and installs the local plugin if absent. SDK
development dependencies are not needed by consumers. It does not create agents
or transmit a test message. Create a Paseo agent using **Script Relay / script**;
ordinary initial messages are ignored. A persistent receiver can process multiple notifications.

Read-only preflight:

```powershell
pwsh -NoProfile -File .\Install-ScriptRelay.ps1 -CheckOnly -NonInteractive -DestinationThreadId <CODEX-THREAD-UUID>
```

## Update, relocation and removal

Run the root installer again to update thread UUID, mode and length. Reload the
Provider with `paseo plugin reload script-relay-provider` after settings changes.
It snapshots configuration until reload; the helper reads its JSON for each invocation.

If another directory already owns this plugin ID, choose **1** to update that
installation's settings, **2** to migrate registration to this bundle, or **3**
to cancel. Option 1 does not copy new source code. Migration briefly stops the
Provider, preserves and copies session/deduplication state, rejects conflicting
state files, and attempts old-registration restoration if the new install fails.
Do this while senders are idle. Original files remain; verify session reopening
after migration. Automated migration tests use a mock daemon, not a live cutover.
Noninteractive callers use `-InstallationAction Existing` or `Migrate` explicitly.

To update code at the same directory, back up settings and state, replace only
source files from the new release, rerun the installer and reload. Never replace
existing state with an empty release directory. Keep CHAT delivery records too.

To remove: stop senders, run `paseo plugin remove script-relay-provider`, then
archive unused receiver agents through Paseo. Removal does not delete local
settings or records. Keep them if reinstalling; deleting records can allow duplicate delivery.

## Use

Configure senders with the receiver's actual server/agent IDs and the final
ChatGPT name/thread ID at task assignment time. Do not search for a replacement
if a configured target is invalid. See [sender protocol](script-relay-provider/SENDER-GUIDE.md).
Start in Preview; approve a synthetic Send test and the matching CHAT scope before live use.

The helper's configuration is `notify-relay/relay.config.example.json` (retained
filename for compatibility). It becomes local installation data and must not be
committed after setup. Provider settings are `script-relay-provider/config.local.json`.
The installer manages `server/location.example.json` as a compiled path pointer;
leave its published template blank and rerun setup after moving the bundle.

**Important for Git clones:** the installer writes local values into these tracked
example files. Keep populated copies private. Before committing or pushing, review
`git status` and `git diff --cached`; do not stage populated example files, local
settings or delivery records. Prefer installing from an extracted release ZIP
outside a source checkout when you intend to contribute changes.

## Delivery states and limits

| State | Meaning |
| --- | --- |
| Preview | No queue or Desktop call |
| queued | Codex CLI confirmed queue insertion |
| wake_requested | Windows dispatch requested; not proof the turn ran |
| accepted (CHAT) | Final send tool accepted the original text |
| received (CHAT) | Destination history contains the same event and original text |
| duplicate / uncertain | Do not automatically resend |

An uncertain or failed wake must not requeue the event. After checking existing
records, explicitly wake only the existing queue:

```powershell
pwsh -NoProfile -File .\notify-relay\scripts\Invoke-CodexDesktopWake.ps1 -DestinationThreadId <CODEX-THREAD-UUID> -Mode Send
```

The wake URI `codex://threads/wake/<UUID>` was verified on the Desktop version
above. It is an observed installed-version entry point, not a promised stable
public API. Recheck after Desktop updates. No server or replacement thread is created.

Messages must start with `[작업 통보 / RELAY]`. Keep the Korean protocol header
and field labels exactly as shown in the [sender guide](script-relay-provider/SENDER-GUIDE.md),
even when the work title and summary are in English. Unicode code points in the whole
received message, including metadata, are counted. No truncation or rewriting.
Ordinary messages are ignored, oversized notifications rejected, and individual
errors finish normally so later messages can run. No automatic resend, polling,
exactly-once guarantee or final-receipt service is installed. Queue batching by
Paseo, multi-sender bursts, logout/service/locked-screen startup and live migration
reconnection remain limitations. Use sequential sending until batching is verified.

## Development and security

Node 24+, npm and PowerShell 7 on Windows:

```powershell
npm --prefix script-relay-provider install --ignore-scripts
npm --prefix script-relay-provider run typecheck
npm --prefix script-relay-provider test
pwsh -NoProfile -File .\Test-Relay.ps1
pwsh -NoProfile -File .\Build-RelayBundle.ps1
```

Tests use generated fixtures, mock CLI calls, Preview/Simulate and temporary
directories; they do not queue messages or wake Desktop. The build excludes
runtime data and regenerates blank destinations, paths and Preview gates.

Plugins are trusted host code. Only install reviewed helpers; protect local
configuration, timeline data and state with your normal host account permissions.
Text is passed as data in a UTF-8 file/native argument list, never evaluated as
shell code. Sender IDs in text are not authentication. Review allowed destinations
in CHAT and do not grant arbitrary inbound notifications new permissions.

[MIT](LICENSE) for project-owned files; see [third-party notices](THIRD-PARTY-NOTICES.md).
