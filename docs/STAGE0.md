# 단계 0 기준 검사와 현황

검사 환경: Windows 11, Flutter 3.47.4 / Dart 3.13.3, Java 25.0.3, Maven 3.9.16, PostgreSQL 17.11. 로컬 SDK와 DB는 Git 제외 디렉터리에 있다.

## 실행 결과

| 검사 | 실행 명령 | 결과 |
| --- | --- | --- |
| Flutter 분석 | `cd mobile; ..\.tools\flutter\bin\flutter.bat analyze` | 통과, 문제 0건 |
| Flutter 위젯 테스트 | `cd mobile; ..\.tools\flutter\bin\flutter.bat test` | 통과, 1건 |
| Android debug APK | `cd mobile; ..\.tools\flutter\bin\flutter.bat build apk --debug` | 통과, `mobile/build/app/outputs/flutter-apk/app-debug.apk` 생성 |
| 백엔드 규칙 테스트 | `cd backend; .\mvnw.cmd "-Dmaven.repo.local=C:\RPS\.tools\m2" "-Dtest=RulesTest" test` | 통과, 3건 |
| 백엔드 전체 테스트 | PostgreSQL 실행 후 `.env`를 현재 프로세스 환경에만 로드하고 `cd backend; .\mvnw.cmd "-Dmaven.repo.local=C:\RPS\.tools\m2" test` | 통과, 4건. Flyway 마이그레이션 2개 검증 |

`analyze`와 APK 빌드는 실행 가능성과 컴파일을 검증하며 두 기기 PVP 동작까지 증명하지는 않는다. CI는 이 PC의 `.tools`/`.env`를 사용하지 않고 별도의 SDK와 임시 PostgreSQL을 사용한다.

## 실제 구현과 보류 사항

- 구현: 자체 로그인/JWT, 로컬 연습, 서버 판정 PVP/서바이벌, PostgreSQL 결과 저장, 랭킹과 선택 비율, 1초 상태 갱신.
- 보류 또는 별도 설정 필요: 카카오 실계정 로그인, 실제 이메일 재설정, refresh token, 서버 재시작 뒤 진행 경기 복구, 외부 접속, Play 서명, AI 리포트.
- `docs/DECISIONS.md`의 서바이벌 동률 기준은 같은 라운드에서 승수 우선이다. 화면의 `승 2점/무 1점` 표기는 같은 라운드라면 같은 순서를 만들지만 문구와 데이터 모델을 다음 단계에서 함께 검증한다.

## 다음 단계에서 검증할 문제

- PVP 제한시간이 지난 뒤 `leave` 요청이 만료 처리보다 먼저 실행되면 무효 경기 대신 기권 승패가 저장될 수 있다. `GameService.leave`와 `expire` 순서를 단계 1에서 검증한다.
- 프로필의 최고 생존 라운드와 최고 점수가 서로 다른 경기에서 독립 계산되어 실제로 없던 조합을 표시할 수 있다. 단계 3에서 같은 기록 기준으로 묶는다.
- WebSocket 연결이 닫힌 뒤 자동 재연결하지 않는다. 현재 앱은 1초 HTTP 갱신으로 상태를 가져오며, 단계 2에서 복구 정책을 검증한다.
- 게임 통합 검사는 아직 없다. 현재 서버 자동 테스트는 규칙 3건과 컨텍스트 1건, Flutter 자동 테스트는 연습 1건이다.
- 진행 중 경기는 서버 메모리에 있어 재시작하면 소실된다. 데모 범위의 허용 여부를 단계 2에서 확인한다.
