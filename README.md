# 모구 (Mogu)

귀엽고 살짝 멍한 문어 모구와 즐기는 Android 가위바위보 앱.

## 구성

- `mobile/`: Flutter Android 앱. 홈, 연습, PVP, 서바이벌, 랭킹, 내 기록, 자체/카카오 로그인.
- `backend/`: Spring Boot 4.1.1 / Java 25. JWT, 서버 판정, PostgreSQL 저장, WebSocket 동기화 알림.
- `compose.yaml`: localhost에만 노출되는 PostgreSQL 17.
- `.tools/`: 이 PC에 내려받은 Flutter 및 PostgreSQL 도구. Git 제외.
- `.local/`, `.env`: 실행 데이터, 로그, 생성된 로컬 비밀값. Git 제외.

## 로컬 실행

PowerShell 7 및 Java 25가 필요합니다. 아래 명령은 프로젝트 루트에서 실행합니다.

```powershell
# Docker Desktop이 정상 실행되는 환경
.\scripts\start-local.ps1

# 이 PC에서는 Docker 초기화 오류 때문에 독립 PostgreSQL을 사용
.\scripts\start-local.ps1 -Portable -Background

# Android 에뮬레이터를 실행한 후
cd mobile
..\.tools\flutter\bin\flutter.bat run
```

앱의 기본 API 주소는 Android 에뮬레이터에서 PC를 가리키는 `http://10.0.2.2:8080`입니다. 실제 기기를 USB로 연결하면 `adb reverse tcp:8080 tcp:8080` 후 `--dart-define=API_URL=http://127.0.0.1:8080`으로 실행합니다. 서버는 `127.0.0.1`에 바인딩되어 외부에 공개되지 않습니다. HTTP는 debug manifest에서만 허용합니다.

개발 서버는 `http://127.0.0.1:8080/actuator/health`에서 확인합니다. 독립 PostgreSQL 데이터는 `.local/pgdata`, 포트는 `54329`입니다. Docker와 독립 PostgreSQL을 동시에 실행하지 마세요.

## 로그인

자체 회원가입은 이메일, 비밀번호(8~16자), 닉네임으로 진행합니다. 비밀번호는 BCrypt 해시, 토큰은 Android 보안 저장소에 저장합니다. 현재 액세스 토큰 유효기간은 1시간이며 만료 후 재로그인합니다.

카카오 로그인은 기본 비활성화입니다. Kakao Developers 앱에서 Android 패키지 `com.mogu.mogu`와 개발 키 해시를 등록하고 카카오 로그인을 활성화해야 합니다. 서버 `.env`에 `KAKAO_APP_ID`를 추가하고 Flutter 실행 시 `--dart-define=KAKAO_NATIVE_APP_KEY=...`를 전달합니다. Android 리다이렉트 스킴도 같은 네이티브 앱 키로 설정해야 합니다. 카카오 토큰은 서버에서 앱 ID까지 검증합니다. 이메일 일치만으로 자체 계정과 자동 연결하지 않습니다.

## 게임

연습은 오프라인 랜덤 봇이며 저장하지 않습니다. 공식 게임은 로그인과 로컬 서버가 필요합니다. PVP는 두 계정이 각각 매칭에 진입해야 시작합니다. 서버가 양측 선택을 모아 결과를 확정하고 WebSocket 알림 후 앱이 자신의 상태를 갱신합니다. 연결 끊김에도 1초 간격으로 복구를 시도합니다.

서바이벌은 서버 랜덤 봇에게 패배할 때 승+무 기록을 저장합니다. 도중에 포기한 기록은 저장하지 않습니다. 랭킹에는 가짜 데이터를 넣지 않으며, PVP는 최소 10경기 이후 노출됩니다. AI 문장 리포트는 보류하고 실제 선택 비율만 보여줍니다.

## 현재 개발 범위와 남은 작업

로컬 프로토타입입니다. 매칭과 진행 중 라운드는 서버 메모리에 있으며 재시작 시 소실됩니다. 다중 서버 지원, 운영용 요청 제한, 실제 이메일 발송 기반의 비밀번호 재설정, refresh token 회전, 앱 종료 후 진행 매치 자동 복구, 앱스토어 서명은 후속 단계입니다. 카카오 실계정 테스트는 개발자 앱 설정이 필요합니다. 배포나 유료 리소스 생성은 하지 않습니다.

## 검증 명령

```powershell
cd mobile
..\.tools\flutter\bin\flutter.bat analyze
..\.tools\flutter\bin\flutter.bat test
..\.tools\flutter\bin\flutter.bat build apk --debug
cd ..\backend
.\mvnw.cmd "-Dmaven.repo.local=C:\RPS\.tools\m2" "-Dtest=RulesTest" test
```

서버 전체 컨텍스트 테스트는 `.env`의 변수를 프로세스 환경에 로드하고 PostgreSQL 실행 후 진행합니다. [게임 결정 사항](docs/DECISIONS.md)도 참고하세요.
