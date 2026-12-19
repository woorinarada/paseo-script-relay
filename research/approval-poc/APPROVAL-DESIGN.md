# PSR-APPROVAL-RESEARCH — 사용자 승인형 task_id / target_thread 등록 (Mock PoC)

호스트 Windows 시험 PC, Node v26.15.0. 작업 폴더 `<POC_DIR>` (Script Relay HEAD c50ecf2 tracked 사본).
**범위**: 격리 Mock 하니스로 "구조의 구현 가능성"과 계약 일관성만 확인했다. 실제 Paseo 데몬·helper·큐·Codex·네트워크는 사용하지 않았다.
표기: **[확인]** = 이 샌드박스에서 코드/시험으로 직접 확인, **[추정]** = 근거로부터의 추론, **[미검증]** = 확인 불가(문서 없음 포함).

---

## (a) SDK 계약 근거와 문서 공백

경로 접두: `script-relay-provider\node_modules\@getpaseo\plugin\dist\server\`

### 확인한 계약 (타입·스키마·참조 구현)
| 항목 | 근거 | 내용 |
|---|---|---|
| 능력 목록 | `provider.js:23-25`, `provider.d.ts:5` | `permission`, `permission.tool_policy`, `request.cancel`이 PROVIDER_CAPABILITIES에 있음 |
| 협상 | `provider.js:74-82` | `negotiateProviderCapabilities(offered, supported)`: **Paseo가 제시(offered)한 것 ∩ Provider가 지원(supported)** 만 성립. 즉 `permission`은 Paseo가 제시해야 쓸 수 있다 |
| 입력 필요 능력 | `provider.js:124-125`, `136-141` | `session.permission` 입력은 `permission` 능력이 협상되지 않았으면 `requireProviderCapabilities`가 throw |
| 요청 이벤트 | `provider.js:777-790`, `914-918` | `session.permission{sessionId, request{id,name,kind(tool\|plan\|question\|mode\|other),title,description,input,detail,suggestions,actions[],metadata}}` |
| 액션 | `provider.js:768-776` | `{id,label,behavior:allow\|deny,variant?,intent?(implement\|implement_resume\|dismiss)}` |
| 응답 입력 | `provider.js:183-199`, `377-387` | `{type:"session.permission",sessionId,permissionId,response}`; allow: `selectedActionId?,updatedInput?,updatedPermissions?`; deny: `selectedActionId?,message?,interrupt?` |
| 해제 이벤트 | `provider.js:920-924` | `session.permission_resolved{sessionId,permissionId}` |
| 요청 취소 | `provider.d.ts:393-401` | `request.cancel{requestId}`는 **requestId 기반**(카탈로그 새로고침 같은 요청 취소). **권한 요청 취소가 아니다** [확인]. 권한 대기 해제는 `permission_resolved`로 한다 |
| prompt 필드 | `provider.js:342`, `provider.d.ts:233` | `prompt.clearPendingPermissions?: boolean` — 새 prompt가 대기 중 권한을 정리하도록 요청하는 플래그 |
| 플러그인 훅 | `lifecycle.js:15-16,29-30` | `agent.permission.before/after`(waits:false) — 관찰용 훅이며 응답 경로 아님 |

### 참조 구현에서 읽은 동작 (ACP 연결, `acp-internal\connection.js`) — Paseo 데몬의 동작이 아니라 **SDK가 제공하는 Provider 쪽 참조 구현**
- 권한은 **턴에 묶인다**: 요청 시 `turnId: this.activePrompt?.turnId` 저장(1397-1400).
- 턴이 끝나면 그 턴의 미해결 권한은 자동 취소: `finishPromptTurn → finishTurnPermissions(turnId)`(1905, 1037-1047). 세션 종료 시 전부 취소(`closeSession → cancelPendingPermissions`, 1138, 1880-1892).
- `clearPendingPermissions` prompt는 대기 권한을 정리(1940-1942). 응답 시점에 턴이 취소 중이면 응답 무시(1021-1022).
- **알 수 없거나 이미 처리된 permissionId 응답은 조용히 무시**(1017-1019) → 중복/지각 응답이 멱등이라는 선례. PoC도 같은 방식.
- 대기 중 권한이 있으면 "작업 중"으로 간주(`hasPendingWork`, 1878) — 설정 변경 차단 등에 사용.
- 응답은 `selectedActionId`가 제시된 액션과 불일치하면 오류 처리(1027-1029) → PoC도 불일치 시 거부 의미가 아니라 **무시**(승인으로 취급하지 않음).

### 문서·SDK 모두에 **없음 / 미검증** (추측하지 않음)
1. **턴 밖** `session.permission` 발행의 허용 여부(데몬이 거부/무시/표시할지). 참조 구현은 항상 턴 안에서만 발행한다 → 턴 밖은 **계약상 미보증**.
2. 요청 `kind: "other"`와 `actions`의 **UI 표현**(버튼 라벨 길이, 개수 제한, 줄바꿈이 들어간 description 렌더링, variant/intent 처리).
3. 대기 중 권한이 **이후 prompt를 막는지** (참조 구현은 막지 않으나 데몬 쪽 UI/큐 동작은 문서 없음).
4. Provider 재시작·세션 close·interrupt 시 데몬이 대기 권한을 어떻게 정리하는지, 재시작 후 같은 `request.id`를 다시 발행해도 되는지.
5. 같은 `request.id` 재발행 시 중복 표시 여부, `permission_resolved` 없이 남은 요청의 수명.
6. 응답이 `permissionId`가 이미 해제된 후 데몬에서 Provider로 오는 경우의 보장(PoC는 무시로 방어).
7. 사용자 승인 응답이 **누구의 것인지**(발신 에이전트 vs 사용자) — 데몬이 응답 주체를 어떻게 제한하는지 문서 없음.

### 스크립트만으로 가능한가? 별도 관리자/도구 필요성 — 판단
- **[확인]** Provider 코드 + 시험 수준에서는 스크립트(Node)만으로 구현·시험 가능했다. 별도 관리자 프로세스·DB·새 도구 불필요(파일 기반 pending 저장 + 파일 잠금).
- **[미검증]** 실제 Paseo가 `permission`을 제시하고 턴 밖 요청을 사용자에게 표시·응답 전달하는지는 데몬 시험이 필요하다. 이것이 안 되면 대안: (1) 변형 B(턴 유지), (2) Provider 밖의 승인 채널(예: 별도 CLI `relay-approve <eventId> ...`가 같은 pending 저장소와 잠금을 사용; 본 PoC의 `ApprovalManager.respond`를 그대로 재사용 가능). 대안 (2)는 이 PoC에서 시험하지 않았다.

---

## (b) 추천 구조

### 구성
- `server/approval.ts` (신규): `ApprovalManager`, `withLock`, `updateRouting`, `buildQuestion`, `parseSender`.
- `server/routing.ts`: `readRouting()` 읽기 전용 export 추가(기존 `checkRoute`는 **변경 없음**).
- `server/provider.ts`: 옵션 `ApprovalOptions`(4번째 인자 또는 `config.approval.enabled`)로 **기본 꺼짐**. 꺼져 있거나 `permission` 능력이 협상되지 않으면 기존 즉시 거절 동작 그대로 [확인: 시험 16, 기존 시험 통과].
- `server/runner.ts`: `LocalConfig.approval?` 타입만 추가.

### 흐름
```
RELAY 수신 → 형식 검증(기존) → (같은 event_id 기록 있음? → duplicate/conflict, 전송 안 함)
 → checkRoute
    ├ 통과 → 기존대로 runner
    ├ task_not_allowed / destination_not_allowed → inspect(): 목록을 다시 읽어 두 항목을 각각 판정
    │     ├ relay_loop, task_id가 허용 형식 아님(와일드카드·공백 등), 목록 읽기 실패 → 즉시 거절(승인 대상 아님)
    │     └ 승인 가능 → pending 기록(원문 그대로) → session.permission 질문 → 턴 종료(A) 또는 대기(B)
    └ 그 외(routing_*, relay_loop) → 즉시 거절(기존)
사용자 응답(session.permission) → respond(): 단일 처리 전이 'applying' (동시·중복 응답은 여기서 탈락)
 → 선택 액션이 가리키는 값만 updateRouting (잠금 + 임시파일 후 교체)
 → 남은 미승인 항목이 있으면 round+1 로 다시 질문(보류 유지), 없으면 ready
ready → 라우팅 재검사(checkRoute) → 'dispatching' 영속 → runner 정확히 1회 → processed/uncertain/failed
```

### pending 레코드 (`<provider-state>\approvals\<event_id>.json`, UTF-8, 임시파일 후 rename)
```jsonc
{
  "version": 1,
  "eventId": "<UUID, 소문자>",         // 파일명 = 중복 방지 키
  "bodyHash": "<sha256(rawText)>",      // 로드 때마다 검증. 불일치 = .corrupt-* 로 격리하고 사용 안 함
  "rawText": "<수신 문자열 전체, 무변경(CRLF·trailer 포함)>",
  "fields": { "...검증된 v1 필드 7개..." },
  "sender": {                           // 전부 '주장'. authenticated 는 항상 false
    "claimedSourceServer": "...", "claimedSourceAgent": "<uuid>",
    "trailer": { "source-agent-id": "...", "message-id": "...", "...": "..." } | null,
    "trailerAgentMatchesClaim": true | false | null,
    "authenticated": false
  },
  "sessionId": "<질문이 나간 런타임 세션 | null=고아>", "nativeSessionId": "<영속 세션 id | null>",
  "receivedAt": 0, "expiresAt": 0,     // 기본 TTL 24h (ttlMs)
  "state": "pending|applying|dispatching|processed|uncertain|failed|denied|expired",
  "round": 1, "permissionId": "psr:<eventId>:<round>",
  "task":   { "value": "<task_id>",       "needed": true, "decision": "none|approved" },
  "target": { "value": "<target_thread>", "needed": true, "decision": "none|approved" },
  "history": [ { "at": 0, "state": "...", "note": "..." } ],
  "result": "<runner 결과, 있을 때>"
}
```
- 파일 위치: 운영이라면 `dirname(configPath)\provider-state\approvals\`(코드의 `config.approval.enabled` 경로; **운영 적용·시험은 하지 않음**). 시험은 임시 디렉터리만 사용.
- 환경변수(`s.config.env`)는 **영속하지 않는다**. 재시작 후 dispatch는 새 세션의 env를 쓴다.

### 상태 전이
```
(없음) ─submit→ pending ─respond(deny)→ denied
                 │ ─TTL→ expired
                 │ ─respond(allow+유효 액션)→ applying ─목록갱신 실패→ failed
                 │                                     ├ 남은 항목 있음→ pending (round+1, 재질문)
                 │                                     └ 완료→ [라우팅 재검사 실패→ failed]
                 │                                            └ beginDispatch→ dispatching ─runner→ processed | uncertain | failed
재시작 복구: dispatching→uncertain(재전송 금지) / applying→pending(round+1, 아무것도 전송된 적 없음) / pending→재질문(프로세스당 1회)
```
`dispatching`을 **runner 호출 전에** 영속하므로 at-most-once. 자동 재시도는 없다. 결과 저장이 실패해도 재전송하지 않는다(기존 uncertain 규칙과 동일).

### 잠금·원자성
- `withLock(path)`: 프로세스 내 FIFO + `O_EXCL` 잠금 파일(`approvals.lock`, `routing.local.json.lock`). 잠금이 30초 넘게 남아 있으면 stale로 제거, 5초 내 못 얻으면 `lock_timeout`(= 목록 갱신 실패 처리, 전송 안 함).
- 목록 갱신: 잠금 안에서 최신 파일을 읽고(BOM 제거, 기존과 동일한 UUID·문자열 검증) **지정 값만 추가** → 임시파일(`wx`) 작성 → `rename`(Windows EPERM/EBUSY 재시도). 기존 항목·순서·미지 키 보존. 기록은 BOM 없는 UTF-8(`checkRoute`는 BOM 유무 모두 읽음) — 원본이 BOM이었어도 BOM은 보존하지 않음.
- 승인 락 순서: approvals 락과 routing 락은 **중첩하지 않는다**(교착 방지).

### 승인 범위 규칙
- 값은 오직 **저장된 레코드의 task_id / target_thread**와 **선택한 액션 id**에서 결정. 응답의 `updatedInput`/`updatedPermissions`/`message`는 사용하지 않음 [확인: 시험 6].
- `allow`만 있고 `selectedActionId`가 없거나, 제시되지 않은 id이거나, allow인데 deny 액션 id인 경우 → **무시(승인 아님, pending 유지)** [확인: 시험 6]. 즉 막연한 "허용"은 어떤 권한도 부여하지 않는다.
- task_id는 `^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$`만 승인 후보가 됨(와일드카드 `*`, 공백, 경로·셸 문자는 즉시 거절) [확인: 시험 7]. `checkRoute`가 정확 일치만 하므로 와일드카드는 원래도 의미가 없지만 목록에 쓰이지 않도록 이중 방어.
- 본문(`action:` 등)은 질문에 **따옴표로 감싼 잘린 데이터**로만 표시, 지시로 해석하지 않음 [확인: 시험 8].

### 변형 A vs B (턴 안/밖 발행은 **문서 없음**)
| | A: 턴 종료 후 별도 권한 요청 (구현 기본, `mode:'detach'`) | B: 턴을 열어 둔 채 대기 (`mode:'hold'`) |
|---|---|---|
| 코드 구조 | 보류 이벤트 턴을 `pending_approval` 결과로 즉시 completed. 승인 시 **새 턴**을 열어 `tail` 뒤에서 runner 실행 | 해당 턴 안에서 `waitFor()`; 승인되면 같은 턴에서 runner 실행 |
| 이후 정상 통보 | **막지 않음** [확인: 시험 9a] | **막음**: `tail`이 직렬이라 대기 중 도착한 허용 이벤트가 응답/만료/interrupt까지 처리되지 않음 [확인: 시험 9b]. 응답이 영영 안 오면 TTL까지 정체 |
| 데몬 계약 위험 | 질문이 **턴 밖**에 존재, 승인 후 dispatch도 prompt 없이 시작되는 `session.turn started/completed`(턴 밖 턴 이벤트) — 둘 다 [미검증]. SDK 참조 구현은 턴 종료 시 그 턴의 권한을 취소하므로, 데몬이 비슷하게 정리하면 질문이 사라질 수 있음 | 질문이 열린 턴 안에 있어 **참조 구현과 같은 형태**(가장 보수적) |
| interrupt/close | 영향 없음(레코드는 파일에 있음) | interrupt 시 대기만 해제, 레코드는 pending 유지, 이후 승인은 A 경로로 1회 dispatch [확인: 시험 9c] |
| 재시작 | 복구·재질문 쉬움 | 턴이 사라지므로 결국 A와 같은 복구 필요 |
| 결론 | **기본 권장**(비차단). 단 실제 Paseo에서 턴 밖 요청이 안 보이면 B 또는 승인 채널 분리로 후퇴 | 소량·저빈도 환경에서만. 통보 지연이 허용될 때 |

### 재시작·세션 바인딩
- `connect` 시 `recover()` 후, **세션이 열릴 때** 고아(pending, sessionId=null) 레코드를 그 세션에 붙여 질문한다(프로세스당 같은 permissionId는 1회) [확인: 시험 11a]. 세션 close 시 해당 pending은 고아로 되돌린다.
- 한계: 고아 레코드는 "다음에 열리는 아무 세션"에 붙는다(단일 사용자 가정). 다중 사용자·다중 에이전트 환경이면 `nativeSessionId` 일치 규칙이 필요.

### 발신 메타데이터 검증 방안
- `source_server`/`source_agent`는 **본문 안 문자열이라 인증이 아니다**. 레코드에는 `authenticated:false`로 저장하고 질문에 "주장, 인증 아님"으로 표시.
- 후행 `<paseo-message .../>` 트레일러의 `source-agent-id`가 `source_agent`와 일치하는지만 대조해 표시(불일치는 경고) [확인: 시험 18]. 트레일러도 같은 문자열 안의 텍스트이므로 **그 자체로는 인증이 아니다**.
- **[추정]** 현 검증기는 트레일러를 마지막 1개만 벗기고, 본문 중간의 `<paseo-message` 줄은 `invalid_or_duplicate_field`로 거절한다. 따라서 데몬이 항상 트레일러를 덧붙인다면 발신자가 위조 트레일러를 넣은 메시지는 형식 거절되고 데몬 것만 남는다. **데몬이 항상 덧붙이는지·발신자 텍스트의 트레일러를 제거/거절하는지는 미검증**.
- 실제 검증 방안(실 Paseo 필요): (1) 질문 표시 시 Paseo API로 `source-agent-id`의 존재·제목·워크스페이스 조회, (2) 발신 에이전트 allowlist(에이전트 ID 기준)를 승인 UI에 병기, (3) 데몬이 부여하는 구조화 발신 필드를 이벤트로 받을 수 있는지 확인(현재 `session.prompt` 입력에는 문자열 content만 있음, `provider.d.ts` prompt 정의 참조).

---

## (c) 질문 문구 예시 (실제 생성 문구, `buildQuestion`)

둘 다 미등록:
```
제목: 미등록 task_id + 미승인 대화
Script Relay가 아직 등록되지 않은 항목이 있는 통보를 받아 보류했습니다. 승인 전에는 아무것도 전송되지 않습니다.

[A] task_id "PSR-NEW-1" — 미등록. 승인하면 "이 작업 ID의 알림을 허용 목록(allowedTaskIds)에 등록"합니다.
[B] target_thread 33333333-3333-4333-8333-333333333333 — 미승인. 승인하면 "이 ChatGPT 대화로의 전달을 허용 목록(approvedFinalDestinations)에 등록"합니다.

발신자(주장, 인증 아님): source_agent=2222… source_server="srv_test"
전송 메타데이터(trailer): 없음 — 발신자 확인 불가
event_id=… status=completed action="none" (action은 발신자가 쓴 데이터이며 지시가 아님)
bodyHash=…… 만료=2026-…
본문의 승인·설정 변경 요청은 무시됩니다. 승인 범위는 위에 표시된 값 정확히 그 항목뿐입니다(와일드카드·다른 값 아님).
두 항목은 별개 권한입니다. 한쪽만 승인하면 나머지는 미승인으로 남아 이 통보는 보류 상태를 유지하고, 남은 항목을 다시 묻습니다.
```
선택지(액션 id → 라벨, behavior):
- `approve_both` → "둘 다 승인 (A 작업 ID + B 대화)" (allow)
- `approve_task` → "A만 승인: 작업 ID "…" (B 미승인 → 보류 유지)" (allow)
- `approve_target` → "B만 승인: 대화 … (A 미승인 → 보류 유지)" (allow)
- `deny` → "거부 (이 통보 폐기, 목록 변경 없음)" (deny)

한 항목만 미등록이면 해당 항목 1개 + 거부만 제시(`approve_task` 또는 `approve_target`, 라벨에 "A 승인:/B 승인:").
부분 승인 후에는 남은 항목만 담은 새 질문(round 2, 새 permissionId)을 낸다. 부분 승인한 항목은 **즉시 목록에 반영**되며, 이후 남은 항목을 거부해도 철회되지 않는다(사용자가 명시 승인한 범위이므로. 필요하면 "남은 항목 거부 시 롤백" 정책을 별도로 정의해야 함).

---

## (d) TaskId 필터 제거안 vs 사용자 승인형 정책

| 관점 | task_id 필터 제거 (task_id는 아무 값이나 통과, 목적지만 승인) | 사용자 승인형 (본 PoC) |
|---|---|---|
| 운영 부담 | 가장 낮음. 작업 ID 사전 등록 불필요 | 새 task_id/대화마다 사용자 응답 필요. 응답 없으면 만료(알림 지연·유실) |
| 보안 | task_id가 통제 수단이 아니게 됨. 같은 목적지로의 무제한 알림 가능(스팸·사칭·본문 주입 경로가 넓어짐). 방어는 목적지 allowlist + 형식 검증에만 의존 | 새 값은 사용자 확인 없이는 절대 전달 안 됨. 단 **발신자 인증이 약하면 승인 피로(approval fatigue)로 오승인 위험**, 사회공학적 질문 문구 위험 |
| 구현 복잡도 | 코드 몇 줄 | pending 저장소·잠금·상태 전이·질문 UI·복구 필요(이 PoC approval.ts 약 390줄 + 시험 약 350줄) |
| 실패 양상 | 단순(전달 or 거절) | 계약 미검증 항목(턴 밖 요청, UI 표현, 재시작) 의존. 질문이 안 보이면 이벤트가 만료로 사라짐 |
| 감사 | 이벤트 로그만 | pending 레코드에 원문·해시·결정 이력 보존 |
| 권장 | 목적지가 이미 신뢰되고 발신자 풀이 닫혀 있을 때 | 발신자/작업이 열려 있거나 자주 바뀔 때, 또는 목적지(ChatGPT 대화) 신규 등록을 사람이 통제하고 싶을 때 |

권고: **target_thread는 승인형 유지**(전달 대상 확대는 가장 위험). task_id만 완화하려면 "task_id 형식 정규식 + 승인된 target 한정 + 발신 에이전트 allowlist"의 중간안을 고려. 어느 쪽이든 실제 Paseo 시험(아래 f) 전에는 운영 적용 금지.

---

## (e) 제한사항과 미검증 항목

- **실제 Paseo 동작 전부 미검증**: (a)의 7개 공백. 이 PoC의 모든 통과는 Mock(`ProviderEventSchema.parse`로 이벤트 형식만 검증) 위의 계약 일치이며, 실제 UI/데몬이 요청을 표시·전달한다는 증거가 **아니다**.
- 이 호스트에는 PowerShell 7(`pwsh.exe`)이 없어 기존 `tests\provider.test.ts` 14개 중 **실제 PowerShell helper를 띄우는 2개가 실행 불가**(`spawn ...pwsh.exe ENOENT`). 12개 통과. 이 2개는 승인 기능을 쓰지 않으며 spawn 단계에서 실패했으므로 변경과 무관하다고 **추정**하나(원본 비교 실행은 하지 않음), 실제로 확인한 것은 "12 통과 / 2 환경 실패"뿐이다. 해당 2개는 helper 연동이므로 PoC 지침(실제 helper 금지)에 따라 대체 실행도 하지 않았다.
- 실제 helper/큐/Send 경로 통합 미시험(항상 mock runner). helper 자체 중복 방지(`duplicate`)와의 상호작용은 기존 시험 범위에 의존.
- 시간·TTL 시험은 주입 시계 + `sweep()`로 했다. 실제 `setTimeout` 타이머 경로(`timers:true`)는 시험하지 않음.
- 프로세스 간(다중 Provider 프로세스) 잠금은 파일 잠금으로 설계했으나 **단일 프로세스 내 동시성만 시험**(시험 14). 프로세스 충돌 후 stale 잠금 제거(30초)는 시험하지 않음.
- 질문 폭주 방지는 `maxPending`(기본 20) 한 가지뿐. 같은 task_id에 대한 질문 합치기(coalescing) 없음 → 같은 미등록 task의 이벤트가 여러 개면 질문이 여러 개.
- 승인된 항목을 되돌리는(철회) 기능 없음. 목록 편집은 수동.
- 목록 파일을 BOM 없이 다시 쓴다. 사람이 쓴 주석/서식은 보존되지 않음(JSON이라 주석 없음, 들여쓰기는 2칸으로 재작성).
- 고아 pending이 "다음에 열린 세션"에 붙는 단순 규칙. 다중 세션 구분 없음.
- 승인 후 dispatch를 별도 턴(`session.turn`)으로 표시하는 방식은 데몬이 prompt 없는 턴을 허용하는지 미검증. 대안은 `timeline.item`만 내보내기.
- 사용자 응답의 진위(누가 눌렀는지)는 데몬에 의존. Provider는 `permissionId` 일치 + 세션 일치 + 유효 액션만 확인.
- 운영 설정(허용 목록, config, CHAT-RELAY)은 일절 변경하지 않았다. 코드의 `config.approval.enabled` 경로는 **시험하지 않았다**(Mock 옵션 경로만 시험).

---

## (f) 실제 Paseo에서 확인해야 할 시험 항목 (운영과 분리된 테스트 데몬/격리 프로필에서, 별도 승인 후)

1. `permission` 능력이 Paseo `request.capabilities`에 포함되어 오는가(협상 결과 로그).
2. **턴 밖**에서 `session.permission`을 낸 요청이 UI에 표시되는가, 거부/무시되는가, 오류를 내는가 (변형 A 성립 여부).
3. 같은 요청을 **턴 안**(B)에서 냈을 때의 표시, 그 동안 이후 prompt가 큐에 쌓이는지/거절되는지.
4. 요청 표현: `kind:"other"`/`"question"` 중 무엇이 적합한가, `actions` 4개와 긴 라벨·여러 줄 description·variant/intent 렌더링.
5. 응답 형식: 사용자가 액션을 누르면 `selectedActionId`가 항상 채워지는가. "허용" 단일 버튼류 UI에서 `selectedActionId`가 비어 오는가(비면 PoC는 승인으로 취급하지 않음 → UI 호환 확인 필수).
6. `session.permission_resolved` 발행 시 UI에서 질문이 사라지는가, 만료/거부/승인 후 모두 동일한가.
7. Provider 재시작 후 같은 `request.id` 재발행의 중복 표시 여부, 이전 요청의 데몬 쪽 잔존 여부.
8. 세션 close / interrupt / archive 시 대기 요청의 처리.
9. `prompt.clearPendingPermissions=true`가 오는 시점(어떤 사용자 동작인지)과 이때 Provider가 pending을 어떻게 취급해야 하는지(PoC는 무시 = 레코드 유지).
10. 응답이 지각/중복으로 두 번 오는지, 오면 데몬이 걸러 주는지.
11. 승인 후 prompt 없이 내는 `session.turn started/completed`와 `timeline.item`의 표시 여부.
12. 후행 `<paseo-message .../>` 트레일러: 데몬이 항상 덧붙이는가, 발신자가 넣은 트레일러를 제거/거절하는가, `source-agent-id`가 실제 발신 에이전트인가. 질문 표시 시 조회 가능한 Paseo API가 있는가.
13. 질문이 사용자가 아닌 다른 에이전트의 응답으로 해소될 수 있는가(응답 주체 제한).
14. 대용량/연속 통보(예: 20건) 시 질문 UI 부하와 만료 동작.

---

## 시험 요약 (원문: `TEST-RESULTS.txt`)
- 명령(작업 디렉터리 `script-relay-provider`): `node --test --experimental-strip-types tests/approval.test.ts` → **22 pass / 0 fail** (3회 반복 동일), `npx tsc --noEmit` exit 0.
- 회귀: `node --test --experimental-strip-types tests/provider.test.ts` → **12 pass / 2 fail**(두 건 모두 `pwsh.exe ENOENT`, 호스트에 PowerShell 7 없음).
- 시험이 다루는 시나리오: 승인, 거부, 만료, 재시작 복구(질문 1회·dispatching→uncertain·applying→pending·변조 격리), 중복/충돌 event_id, 동시 승인(동일 질문·서로 다른 이벤트), 부분 승인(A/B 순서·잔여 거부), 목록 갱신 실패(파일 없음/손상)·BOM+CRLF, 비차단(A)·차단(B)·interrupt(B), 원문 보존(CRLF·트레일러·특수문자), 승인 전 runner 미호출, 범위 확대 불가(updatedInput·와일드카드), 본문 속 승인 유도 무시, 승인 후 라우팅 재검사, helper 실패/throw/uncertain 자동 재시도 없음, 큐 한도, `permission` 미협상 시 기존 동작.
