# Paseo Script Relay

[English README](README.md) · [CHAT 구성](CHAT-RELAY-SETUP.md) · [검증 범위](VALIDATION.md)

**기존 ChatGPT 대화는 그대로, 실행은 외부 에이전트에게, 작업 상태는 다시 원래 대화로.**

Paseo Script Relay는 원격 에이전트의 작업 상태를 최초 지시한 ChatGPT 대화로
돌려보내는 실험적 Windows 릴레이 도구다.

## 왜 사용하는가?

ChatGPT를 개인 비서나 업무 관리자로 활용하면서 쌓아 둔 대화 컨텍스트를 유지하고,
실제 작업은 별도로 구성한 Paseo 연동을 통해 Claude Code나 Codex 등의 외부
에이전트에게 위임할 수 있다.

- 완료·실패·승인 필요 등의 작업 상태를 최초 지시 대화에서 확인한다.
- 세션 사이에 상태 메시지를 수동으로 복사하는 일을 줄인다.
- 상세 작업 결과는 원래 작업 세션에 보관한다.
- 모델로 상태를 주기적으로 확인하는 대신 무모델 수신 에이전트를 반복 사용한다.

### 동작 흐름

```mermaid
flowchart TD
    A["기존 ChatGPT 대화"] -->|"별도로 구성한 경로로 위임"| B["Paseo 작업 에이전트"]
    B -->|"짧은 상태 통보"| C["Script Relay Provider (무모델)"]
    C --> D["PowerShell helper: 큐 등록 및 재개"]
    D --> E["Codex CHAT-RELAY (모델 사용량 발생)"]
    E -->|"상태 원문 전달"| A
```

예를 들어 기존 Paseo 연동으로 Claude Code에게 작업을 맡기면, 완료 시 짧은
상태 통보를 최초 지시한 ChatGPT 대화에서 받아 다음 조치를 판단할 수 있다.

이 프로젝트는 **작업 상태의 복귀 경로**를 제공하며, 작업 위임 자체를 처리하는
디스패처나 완전한 오케스트레이션 플랫폼은 아니다. 현재 Paseo 연동을 제공하며,
다른 오케스트레이터나 일반 프로그램에서 helper를 재사용할 가능성은 있지만
아직 검증하지 않았다. 전체 모델 사용량의 절감 폭을 보장하지 않는다.

## 릴레이 구성

원격 작업 상태를 `Paseo 무모델 Provider/helper → Codex CHAT-RELAY → 최초 지시 ChatGPT`로
전달하는 실험적 Windows 도구다. 상세 보고서는 원래 작업 세션에 보관한다.

## 설치와 실행

Windows, PowerShell 7, 실행 중인 Paseo 0.21.3, PATH의 Codex CLI 0.171.0,
로그인된 Codex Desktop 26.1209.5187.0에서 검증했다. Provider 호환 범위는 0.21.3 이상
0.22 미만이다. 다른 버전과 로그아웃·서비스·잠금 화면 환경은 별도 확인이 필요하다.

Release ZIP을 고정 폴더에 풀고 **루트 Install-ScriptRelay.cmd**를 실행한다.
전달받을 Codex CHAT-RELAY thread UUID, Preview/Send, 최대 문자 수를 입력한다.
기본 상한 1500은 1499자 허용, 1500자 거부다. Paseo agentId나 최종 ChatGPT ID를
설치기의 목적지에 넣지 않는다. 두 설정 파일과 내부 경로는 설치기가 함께 관리한다.

**Git clone 사용 시 주의:** 설치기가 Git 추적 대상인 `notify-relay/relay.config.example.json`과
`server/location.example.json`에도 로컬 값을 기록한다. 실제 설정과 기록을 공개하지 말고,
커밋·푸시 전에 `git status`와 `git diff --cached`를 확인한다. 코드 기여용 저장소와
실제 설치 폴더를 분리하는 것을 권장한다.

Paseo에서 Script Relay/script 수신 에이전트를 만든다. 첫 메시지는 일반 문장이어도
ignored로 처리되며 영속 세션을 반복 사용할 수 있다. 설치기는 에이전트 생성이나
시험 전송을 하지 않는다. SDK 개발 의존성은 사용자 설치에 필요하지 않다.

## 갱신·이전·제거

같은 CMD로 설정을 갱신한 뒤 `paseo plugin reload script-relay-provider`를 실행한다.
다른 경로에 이미 등록됐다면 1번은 기존 설치 설정 갱신, 2번은 현재 폴더로 이전,
3번은 취소다. 1번은 새 소스 코드를 복사하지 않는다. 2번은 Provider를 잠시 중지하고
기존 세션·중복 기록을 보존하며 실패 시 등록 복구를 시도한다. 실제 운영 이전은
모의 시험과 구분되므로 송신이 없는 때 수행하고 기존 세션 재연결을 확인한다.

코드 갱신 시 설정과 기록을 백업하고 새 소스만 교체한다. 기록을 빈 폴더로 덮어쓰지
않는다. 제거는 송신 중지 후 `paseo plugin remove script-relay-provider`로 한다.
로컬 기록은 남으며, 삭제 후 재설치하면 중복 방지 근거를 잃을 수 있다.

## CHAT-RELAY와 사용량

별도 Codex Desktop 채팅에 목적지 검증·원문 전달 역할을 설정한다.
도구가 있는지 확인하고, [초기 지시와 생성 절차](CHAT-RELAY-SETUP.md)를 따른다.
모델은 사용자가 선택하며 5.6 Luna/low는 기존 검증 예시다. Provider는 무모델이지만
CHAT-RELAY는 모델 사용량이 발생한다. 자동 기동 URI는 검증한 Desktop 설치판에
의존하며 공개 안정 API 보장이 아니다.

원문과 event_id를 유지한다. 전체 통보·메타데이터 길이를 검사하고 잘라 보내지 않는다.
queued는 큐 등록, wake_requested는 재개 요청, accepted는 최종 도구 접수,
received는 목적지 이력 확인이다. 실패·불명 시 자동 재전송하지 않는다.
송신 규격·예제는 [SENDER-GUIDE](script-relay-provider/SENDER-GUIDE.md)를 참고한다.

개발 검증·배포 생성 명령과 알려진 제약은 영문 README에 있다.
프로젝트 코드는 MIT이며 외부 SDK·제품 라이선스는 별도다.
