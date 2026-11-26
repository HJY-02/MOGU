# 단계 1 보고: 게임 규칙과 API 검증

작업 브랜치: `feature/stage-1-game-rules` (`develop`에서 분기)

## 변경

- `GameService`가 `Clock`을 주입받는다(`MoguApplication`의 기본 빈은 `Clock.systemUTC()`). 30초 제한을 테스트에서 시간 이동으로 검증하기 위함이다.
- **버그 수정:** `leave()`가 만료 검사(`expire()`)를 먼저 실행한다. 제한시간이 지난 양측 미제출 경기는 나가기 요청이 와도 기권 승패가 아니라 `VOID`로 처리된다.
- **버그 수정:** 경기 상태의 `score`를 요청한 사용자 기준 승수로 계산한다. 이전에는 PVP 두 번째 플레이어도 첫 플레이어의 점수를 받았다(PVP 화면에는 미표시).
- 제한시간 판정을 `deadline`과 같은 시각부터 만료로 본다(`!deadline.isAfter(now)`).

## 자동 검증 (`backend/src/test/java/com/mogu/PvpFlowTest.java`)

두 계정을 실제로 가입시켜 HTTP API로 플레이하고 PostgreSQL에 저장된 전적까지 확인한다.

| 규칙 (`docs/DECISIONS.md`) | 테스트 |
| --- | --- |
| 두 계정 매칭, 같은 경기 ID | `matchingPairsTwoAccountsIntoTheSameGame` |
| 양측 제출 전 상대 패 비공개, 제출 후 변경 불가 | `movesStayHiddenUntilBothSubmitAndCannotBeChanged` |
| 3승 조기 종료, 양쪽 전적·패 기록·프로필 | `threeWinsEndEarlyAndBothRecordsAreSaved` |
| 5라운드 승수 차이로 종료 | `fiveRoundsWithAWinGapFinishWithoutThreeWins` |
| 5라운드 동률 → 첫 비무승부까지 서든데스 | `regulationTieContinuesIntoSuddenDeathUntilFirstDecisiveRound` |
| 라운드마다 30초 재설정 | `eachRoundGetsAFreshThirtySecondLimit` |
| 한 명 미제출 → 미제출자 기권패 | `timeoutForfeitsOnlyThePlayerWhoDidNotSubmit` |
| 양측 미제출 → 무효, 전적 없음 | `timeoutWithoutAnySubmissionVoidsTheGameWithoutRecords` |
| 만료 후 나가기도 무효 (회귀) | `leavingAfterTheLimitStillVoidsInsteadOfForfeiting` |
| 진행 중 나가기 → 상대 승 | `leavingDuringPlayGivesTheOpponentTheWin` |
| 매칭 취소 | `cancellingTheQueueKeepsAPlayerOutOfTheNextMatch` |
| 지난 라운드 제출 409, 남의 경기 404, 미인증 401 | `staleRoundsAndForeignGamesAreRejected` |
| 서바이벌: 패배 라운드 제외 기록 | `survivalRecordsRoundsBeforeTheLosingRound` |

회귀 테스트는 `leave()`의 수정만 되돌렸을 때 실패하는 것을 확인했다.

## 실행 결과

- 백엔드 전체 테스트 17건 통과(규칙 3, 컨텍스트 1, PVP 흐름 13).
- 로컬 실행은 개발 DB 오염을 막기 위해 별도 DB를 사용한다. `.env`를 현재 프로세스에만 로드한 뒤:

```powershell
$env:DB_URL = 'jdbc:postgresql://localhost:54329/mogu_test'
cd backend; .\mvnw.cmd "-Dmaven.repo.local=C:\RPS\.tools\m2" test
```

`mogu_test` DB는 `createdb -h 127.0.0.1 -p 54329 -U mogu mogu_test`로 한 번 만든다. CI는 기존대로 임시 PostgreSQL을 쓴다.

## 정책 확인 필요 (코드 변경 안 함)

- 서바이벌 도중 나가면 `ABANDONED`로 끝나고 기록이 저장되지 않는다. 그때까지의 생존 기록을 남길지 결정이 필요하다.
- 서바이벌에는 라운드 제한시간이 없다.
- 만료 판정은 요청이 들어올 때만 실행된다. 양쪽 앱이 모두 꺼져 있으면 다음 요청 전까지 상태가 `PLAYING`으로 남는다(결과는 같음, 단계 2에서 확인).

## 남은 위험

- 종료된 경기가 서버 메모리 `games`에서 제거되지 않는다(단계 2).
- PVP 화면에 상대 승수(`losses`)가 표시되지 않는다(단계 3).
- 최고 생존 라운드/점수 분리 계산 문제는 그대로다(단계 3).
