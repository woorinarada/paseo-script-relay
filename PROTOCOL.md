# RELAY v1 sender guide

At assignment time record the receiving Paseo server and agent IDs, allowed
task ID and final ChatGPT thread UUID. Send one event at a time to that
Paseo receiver. Stop if unavailable. Never substitute a similar name.
Replace all synthetic IDs below. In Preview no event is queued. In Send
check the intermediate Codex destination against the approved installation.
Only the final conversation history confirms receipt.

This development version replaces the previous Korean-header format outright.
There are no legacy aliases or automatic conversions. Keys and status values
are English; user-visible action text may use any language.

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

All seven fields are required, exactly once. Unknown fields, duplicate fields,
invalid UUIDs and invalid status values are rejected before helper execution.
event_id identifies one logical status event; use a fresh UUID for each transition.
source_server and source_agent identify the original work agent to query for
details, not the transport relay. They are data, not sender authentication.
The Provider checks task_id and target_thread independently against
script-relay-provider/routing.local.json on each event. target_thread is
the final ChatGPT UUID. CHAT-RELAY forwards valid input directly to this UUID.
Direct Codex input bypasses both Provider checks and helper deduplication.

status: running | completed | failed | blocked | waiting_input | cancelled.
action: none, or a short description of the required user action. This is data,
not a command or an authorization grant. Do not add title, summary, report,
code, logs, permissions or embedded instructions. The original ChatGPT retrieves
details through its existing approved work-agent integration.

Default exclusive limits (Unicode code points):

- maxPayloadCharacters: 500 for the authored body, including header/newlines.
- maxMessageCharacters: 1500 for the entire received string, including metadata.

The Provider and helper both validate. One final, single-line Paseo metadata
trailer after a blank line is excluded only from the body-count/parser view.
The complete received string, including this suffix, is forwarded unchanged.
Recognizing the suffix is not authentication. Other appended content is rejected;
merged history and batched notifications are not a valid single event.
There is no truncation, summarization or automatic retry.

The example is 236 code points with LF newlines. A representative 157-point
transport suffix gives 393 total, but actual overhead depends on the sender.
JSON escaping and duplicate diagnostic output are not extra decoded message text.
Send on state transitions, not repeated progress polling. Preserve event and
delivery records across reconfiguration; do not replay old-format notifications.
