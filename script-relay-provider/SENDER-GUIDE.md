# Sender guide: RELAY v1

Use [PROTOCOL.md](../PROTOCOL.md). No old Korean aliases or summary fields.
At assignment time, store the receiving Paseo server/agent IDs, final ChatGPT
thread UUID and allowed work scope. Do not rediscover or substitute targets on
failure. source_server/source_agent refer to the original work agent for detail
retrieval; they do not authenticate the sender or select the intermediate Codex.
The intermediate CHAT Codex UUID stays in local installer configuration.

```text
[RELAY v1]
event_id: 11111111-1111-4111-8111-111111111111
source_server: srv_example
source_agent: 22222222-2222-4222-8222-222222222222
task_id: DEMO-001
target_thread: 33333333-3333-4333-8333-333333333333
status: completed
action: none
```

Replace all synthetic IDs before testing. Each logical transition gets a fresh
UUID event_id. Retain IDs during reconciliation; never change content under an
existing ID or automatically retry uncertain delivery. Transmit the seven fields
exactly once, with no title, summary or report. Status values are English; action
may be short user-language text. Send on transitions, not progress polling.

Body <500 and complete received text <1500 Unicode code points by default.
Transport metadata consumes the full-message budget and is forwarded unchanged.
Use only one event per message; serialize sends. Preview/Send and both send gates
come from actual local settings, not assumptions. Provider completed/queued/wake
requested are not final receipt. CHAT validates target metadata and reports
accepted/received separately. No automatic resend or replacement destination.
