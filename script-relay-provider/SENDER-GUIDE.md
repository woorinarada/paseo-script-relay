# Sender guide

At task assignment, supply the real receiver server/host ID, receiver Paseo
agent ID, final ChatGPT exact name/thread ID, and the permitted work identifier.
The receiver is the Script Relay agent; the Codex queue target is configured
locally, not selected from the incoming body. If a configured target is invalid,
fail and record the result instead of searching for another destination.

For initial discovery, locate the intended host and exact receiver name and
verify actual serverId/agentId. Multiple candidates or ambiguous host/name means
do not send. Store those identifiers for later sends. Send using your approved
Paseo client/connector route to the existing receiver; this project does not ship
or configure host credentials or create sender agents.

## Format

The first line must be exactly `[작업 통보 / RELAY]`. The Korean header and field
labels in the example are part of the current protocol: keep them unchanged,
even when the notification's work title and summary are in another language.
Use a new UUID event_id for
each logical event; keep it unchanged if reconciling the same event. Never change
content under a reused ID. Generate UUIDs with `[guid]::NewGuid().ToString()` or
your language's UUID library. All IDs below are synthetic examples; replace them
with your configured test values and obtain trial authorization before sending.

```text
[작업 통보 / RELAY]
event_id: 11111111-1111-4111-8111-111111111111
발신 호스트: example-host
발신 agentId: 22222222-2222-4222-8222-222222222222
작업 식별자: DEMO-001
작업명: Synthetic relay test
작업 상태: 완료
최초 지시 ChatGPT 채팅명: Example destination
최초 지시 ChatGPT thread ID: 33333333-3333-4333-8333-333333333333
사용자 조치: 없음
요약: Synthetic status event; no real work data.
```

The installer defaults to Preview; it sets both Provider/helper allowSend flags
only when the user selects Send. Query the actual receiver configuration before
assuming it can transmit. Full received text, including Paseo trailers, must be
below the configured exclusive code-point limit (default 1500). No reports,
credentials or code dumps; use a short status and leave details in the work chat.

Expected timeline: processed + helper preview, or queued with queueId and a
separate wake_requested state. ignored/rejected/failed/uncertain are per-message
outcomes; the receiver remains able to handle later independent messages.
The Provider's completed turn is not final delivery. Confirm destination receipt
through CHAT's supported history read. Duplicate/uncertain must never cause an
automatic resend. Serialize sending; concurrent queue batching is unverified.
