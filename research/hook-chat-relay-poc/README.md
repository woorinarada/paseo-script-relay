# Codex Hook CHAT-RELAY 무모델 PoC

격리 폴더의 합성 입력만 사용한다. 원본 `paseo-script-relay`, 운영 Provider, 전역 Codex 설정, 기존 세션을 사용하지 않는다.

## 확인 절차

```powershell
$p = (Resolve-Path .\codex-hook-chat-relay-poc).Path
$env:CODEX_HOME = Join-Path $p 'codex-home'
New-Item -ItemType Directory -Force $env:CODEX_HOME | Out-Null
Copy-Item .\codex-hook-chat-relay-poc\config.toml $env:CODEX_HOME\config.toml -Force
& '<CODEX_EXE>' exec --ephemeral --ignore-user-config --dangerously-bypass-hook-trust -C $p 'POC 정상 입력: 모델 응답은 짧게 종료'
Get-Content .\codex-hook-chat-relay-poc\evidence\hook-events.jsonl
```

큐 입력은 기존 세션 UUID가 필요하므로 이 격리 PoC에서는 운영/기존 세션을 대상으로 하지 않는다. 공식 CLI가 제공하는 `queue --thread <UUID> --message <TEXT>` 형태와 Hook의 `UserPromptSubmit` 입력을 별도 정적 검증했다.

## 실측 결과

* 설치 실행 파일: `codex-cli 0.167.0-alpha.3.2` (`<CODEX_EXE>`).
* 공식 OpenAI Docs 검색 결과상 `UserPromptSubmit` 지원, stdin의 `prompt`, `session_id`, `cwd`, `turn_id` 필드가 문서화되어 있다.
* Hook 스크립트는 PowerShell로 stdin JSON을 읽고 합성 이벤트 파일에 기록하며 exit 0이다.
* 세션/폴더 한정은 Hook 내부에서 `cwd`를 비교하는 방식으로 구성했다.
* 모델 호출 없이 턴 종료: **미확인**. Hook은 모델 턴의 lifecycle 확장 지점이며, 공식 문서에서 Hook 자체가 모델 호출을 대체해 턴을 성공 종료한다고 확인되지 않았다. `decision:block`은 문서화되어 있지만 CHAT-RELAY 전송 도구 호출을 보장하지 않는다.
* ChatGPT 전송 도구의 Hook 직접 호출: **미확인/지원 근거 없음**. 공식 앱 자격증명, 비공개 IPC, 실제 전송은 시험하지 않았다.

따라서 Hook은 원문·세션 식별자 수집과 로컬 스크립트 실행에는 적합하지만, 무모델 CHAT-RELAY 구현의 공식 지원 여부는 이 PoC만으로 확인되지 않는다.

## 증거 정제 안내 (저장소 보관본)

* `config.toml`, `hook.ps1`은 원본과 동일하다. `codex-home/`(세션 DB, 로그, 설치 ID, 시스템 스킬 사본)은 민감·비재현 항목이라 보관하지 않았다. 재현 시 위 절차로 새로 만든다.
* `evidence/hook-events.sanitized.jsonl`: 세션/턴 ID와 작업 경로를 자리표시자로 바꾸고 프롬프트 본문은 제거했다(원본은 인코딩이 깨져 있었다).
* `evidence/codex-run.sanitized.txt`: 원본(UTF-16)을 디코딩해 세션 ID, 사용자 경로, 깨진 한글 줄을 제거하고 반복되는 재연결 줄을 접었다.
* 증거가 보여주는 것: `UserPromptSubmit` Hook이 모델 호출 시도 **이전에** 실행되어 완료됐다. 이후 모델 호출은 이 격리 환경의 네트워크 제한으로 실패했다.
* 증거가 보여주지 않는 것: Hook이 모델 호출을 대체하거나 턴을 정상 종료할 수 있는지, Hook에서 ChatGPT 전송 도구를 호출할 수 있는지(모델 호출 없이 턴 종료: 미확인). 모델 호출이 네트워크 때문에 실패했으므로 차단 효과도 구별할 수 없다.
