# Script Relay Paseo 인계

## 기준과 변경 범위

- 개발 기준은 GitHub `woorinarada/paseo-script-relay`의 `main`이다. 정리 전 로컬과 원격은 모두 `108425815c9519302d477badb28d9abb69771fd4`였다. LAB의 이전 보고에도 동일 SHA가 기록돼 있다. LAB의 현재 HEAD와 working tree는 LAB에서 다시 확인한다.
- 기존 작업분에는 루트 설치·복구·등록 해제 진입점, RELAY v1 작업 ID 및 최종 목적지 허용 목록, CHAT 오류 알림, 관련 테스트와 문서 재구성이 포함된다. 초기 허용 목록 템플릿은 비어 있다.
- 번들 생성 단계에서 환경 파일, 로그, 임시파일, 일반적인 키·인증서 파일을 제외한다. 설치·라우팅·전송 로직에 인계 작업으로 추가한 변경은 없다.

## 검증

- 격리 Windows 사본에서 `pwsh -NoProfile -File ./Test-Relay.ps1` 통과. NOTIFY, 설치, 경로 전환, ZIP, 루트 등록 해제, 알림 검사 6개가 완료됐다.
- Node v26.15.0에서 격리 설치 후 `npm.cmd run typecheck` 통과, `npm.cmd test` 14개 통과.
- 배포 ZIP에서 합성 환경 파일, 로그, 임시파일, 키 및 인증서 파일 7개가 빠졌음을 확인했다.
- 실제 Paseo 설치·리로드, Codex Desktop 깨우기와 원격 최종 채팅 수신은 미검증이다.

## Paseo 전환

1. 대상 호스트에서 GitHub `main`의 인계 커밋을 체크아웃하고, 기존 등록 경로·수신 에이전트·대기 큐와 운영 기록의 위치를 확인한다. 이전 중 송신을 일시 중지하고 잘못된 재전송을 피하기 위해 기존 event ID와 ledger를 보존한다.
2. 새 경로에서 번들을 생성한다. 기존 `dist/`는 검사 이력이 없는 로컬 산출물로 취급한다. 로컬 설정과 상태는 호스트 내부에서 별도로 관리한다. 경로 포인터, CHAT 수신 스레드, 허용할 작업 ID와 최종 채팅 UUID를 대상 환경에서 확인한다.
3. README 절차로 Preview부터 검사한다. 운영 전송 단계에서는 설치된 Provider 소스와 목적지를 확인한 뒤 승인된 테스트 이벤트 한 건으로 큐 등록, Desktop 깨우기, 최종 원문 수신을 각각 확인한다.

저장소 밖에 유지할 항목은 `relay-state/`, `provider-state/` 및 백업, `*.local.json`, `server/location.json`, 등록 백업, 빌드 산출물, 의존성, 키와 환경 파일이다.

## Copilot 후속 작업

- 깨끗한 Windows clone에서 PowerShell 검사, TypeScript 검사, Provider 테스트의 재현 절차를 정비한다.
- ZIP 민감 파일 제외 검사를 기존 번들 테스트에 추가한다. 기존 옵션 호환성 검토가 필요하면 이전 인자와 새 루트 진입점의 차이를 테스트한다.
- Codex는 운영 전환 전에 호스트별 등록 경로, 재개·중복 처리, 실제 수신 증거를 교차검증한다.
