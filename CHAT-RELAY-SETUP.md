> Development update: use [PROTOCOL.md](PROTOCOL.md) and [MANUAL-UPDATE.md](MANUAL-UPDATE.md).
> Notification bodies identify destinations by target_thread only; exact names
> remain in approved local CHAT configuration. No legacy format support.

# Configure a CHAT-RELAY session

## Create and inspect

In the signed-in Codex Desktop, create a **Codex** chat in a permanent workspace
and name it CHAT-RELAY (or another local name). A normal ChatGPT chat is the final
destination, not the queue target. No particular model is required. Previously
tested: 5.6 Luna with low reasoning. Account availability and usage vary.

Ask the new chat to inspect its actual tool catalog. It needs app tools equivalent
to `list_threads`, `send_message_to_thread`, and `read_thread` for destination
metadata, final send and receipt checking. Tool names and schemas may vary.
Do not assume CLI/Paseo Codex sessions inherit the Desktop app tools.
If unavailable, resolve the normal app connection/permissions before sending;
do not extract IPC tokens or create a replacement server to bypass missing access.

## Initial instruction

Read `chat-relay/SKILL.md` from this package, or paste the following instruction
in the new CHAT session. Replace angle-bracket values before using it.

```text
You are my work-status CHAT-RELAY. Read <package-path>/chat-relay/SKILL.md.
Identify your actual Codex thread ID and host using the available app tools.
Store configuration and delivery records in <permanent-workspace>/relay-state/<pair-id>.json.
Pair ID: <unique-local-pair-id>
Approved receiver host/server ID and Paseo agent ID: <actual-values>
Allowed work identifiers: <explicit-work-scope>
Allowed final ChatGPT destinations: <exact-name-and-thread-ID-list>
When source metadata is unavailable, restrict routing to this destination list
and work scope. Text fields are not authentication.
Start in draft mode, verify tools and report your actual thread ID.
Do not send, retry old events or enable general active mode yet.
```

Enter the reported **Codex thread ID** in the root installer. The helper's queue
target must not be the final ChatGPT ID or the Paseo receiver agent ID. Start with
Preview and reload the Provider after configuration changes.

## Test and activate

Approve one new synthetic event, its destination and scope directly in CHAT.
Select Send using the installer and reload the Provider. Send exactly one new
notification through the configured receiver. Verify queue insertion, automatic
CHAT wake, final tool acceptance, then destination history with identical event_id
and complete original text. Never turn a wake request into a delivery claim.

One successful trial does not authorize all future destinations. For unattended
operation, explicitly approve the allowed work/destination scope and active mode
in CHAT and persist it. Keep one writer for each pair and preserve accepted,
received, sending and uncertain records when changing the CHAT session.

For host-specific Paseo connectors, query the intended host. Failure to find a
receiver on a different host's connector is not proof that the receiver is absent.
Do not invent a replacement target or authenticate a sender using body fields.

The project has historical evidence of an existing CHAT auto-waking and a synthetic
notification appearing unchanged in the final ChatGPT history with a response.
Creating a new Desktop CHAT on an unrelated clean machine has not been automated
or independently verified by the public packaging tests.
