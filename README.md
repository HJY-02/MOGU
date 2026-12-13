<p align="center">
  <img src="docs/images/banner.png" alt="모구 — 문어와 함께하는 가위바위보" width="100%">
</p>

<h1 align="center">모구 (Mogu)</h1>

<p align="center">
  코랄색 문어 모구와 함께 즐기는 <b>실시간 가위바위보</b> Android 앱<br>
  매칭, 패 공개, 판정, 전적까지 서버가 책임집니다.
</p>

<p align="center">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-Android-02569B?logo=flutter&logoColor=white">
  <img alt="Spring Boot" src="https://img.shields.io/badge/Spring_Boot-4.1-6DB33F?logo=springboot&logoColor=white">
  <img alt="PostgreSQL" src="https://img.shields.io/badge/PostgreSQL-17-4169E1?logo=postgresql&logoColor=white">
  <img alt="상태" src="https://img.shields.io/badge/상태-Android_데모-DD4132">
</p>

<p align="center">
  <img src="docs/images/mogu-win.png" alt="이긴 모구" width="120">
  <img src="docs/images/mogu-draw.png" alt="비긴 모구" width="120">
  <img src="docs/images/mogu-loss.png" alt="진 모구" width="120">
</p>

지금 목표는 두 계정이 실제로 PVP를 하고 결과를 검증할 수 있는 **Android 데모 APK**입니다.

## 화면

<table>
  <tr>
    <td align="center"><img src="docs/images/home.png" width="220"><br><sub>홈</sub></td>
    <td align="center"><img src="docs/images/game.png" width="220"><br><sub>실시간 PVP</sub></td>
    <td align="center"><img src="docs/images/round-win.png" width="220"><br><sub>라운드 결과 공개</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/result.png" width="220"><br><sub>승리 화면</sub></td>
    <td align="center"><img src="docs/images/friend-room.png" width="220"><br><sub>친구 대전 (6자리 방 코드)</sub></td>
    <td align="center"><img src="docs/images/ranking.png" width="220"><br><sub>랭킹</sub></td>
  </tr>
</table>

<sub>화면의 닉네임과 전적은 시연용 가짜 계정입니다.</sub>

## 이런 게임이에요

| | |
| --- | --- |
| ⚡ **실시간 PVP** | 두 계정이 매칭되면 바로 시작하는 5라운드 승부. 동점이면 서든데스 |
| 👫 **친구 대전** | 6자리 방 코드를 알려 주면 친구와 바로 한 판. 랭킹에는 반영되지 않아요 |
| 💬 **리액션** | 대결 중에 ㅋㅋ, 헉!, GG 같은 정해진 리액션을 주고받아요. 모구 양옆에 뜨고, 끌 수도 있어요 |
| 🔥 **서바이벌** | 서버 봇에게 질 때까지 어디까지 살아남을 수 있을까 |
| 🎮 **연습 모드** | 오프라인 봇과 기록 부담 없이 연습 |
| 🏆 **랭킹과 내 기록** | PVP 승률, 서바이벌 생존 기록, 내 전적 |

## 현재 상태

| 단계 | 내용 | 상태 |
| --- | --- | --- |
| 0 | 개발 기반 (Git, CI, 기준 검사) | 완료 · [보고서](docs/STAGE0.md) |
| 1 | 게임 규칙과 API 검증 | 완료 · [보고서](docs/STAGE1.md) |
| 2 | 끊김과 복구 | 완료 · [보고서](docs/STAGE2.md) |
| 3 | 기록과 앱 흐름 | 완료 · [보고서](docs/STAGE3.md) |
| 4 | 두 기기 Android 데모 (USB) | 완료 · [보고서](docs/STAGE4.md) · [데모 절차](docs/DEMO.md) |
| 5 | 운영 방식과 Firebase 판단 | 비교 제안 작성, 결정 전 · [제안서](docs/STAGE5.md) |

데모(단계 0~4) 뒤에 추가하는 콘텐츠입니다.

| 콘텐츠 | 내용 | 상태 |
| --- | --- | --- |
| 1 | 친구 방과 1:1 친구 대전 | 완료 · [보고서](docs/CONTENT1.md) |
| 2 | 리액션 이모트 | 완료(에뮬레이터 확인) · [보고서](docs/CONTENT2.md) |
| 3 | 3:3 팀전 | 예정 |
| 4 | 일일 미션과 뱃지 | 예정 |

단계별 범위는 [docs/PLAN.md](docs/PLAN.md), 제품 규칙의 기준은 [docs/DECISIONS.md](docs/DECISIONS.md)입니다. 작업 규칙은 [AGENTS.md](AGENTS.md)를 따릅니다.

## 구성

- `mobile/`: Flutter Android 앱. 홈, 연습, 실시간 PVP, 친구 대전, 서바이벌, 랭킹, 내 기록, 설정, 자체/카카오 로그인.
- `backend/`: Spring Boot 4.1.1 / Java 25. JWT 인증, 서버 판정, PostgreSQL 저장, WebSocket 동기화 알림.
- `compose.yaml`: localhost에만 노출되는 PostgreSQL 17.
- `scripts/start-local.ps1`: DB와 서버를 한 번에 띄우는 로컬 실행 스크립트.
- Git 제외: `.tools/`(이 PC의 Flutter·PostgreSQL·Maven 저장소), `.local/`(DB 데이터·로그), `.env`(로컬 비밀값).

## 게임 규칙 요약

- **PVP:** 두 계정이 매칭되면 시작합니다. 정규 최대 5라운드이고 3승하면 조기 종료합니다. 5라운드 뒤 동점이면 첫 비무승부까지 서든데스로 이어집니다. 상대 패는 두 사람이 모두 낸 뒤에만 공개되고, 낸 패는 바꿀 수 없습니다.
- **제한 시간:** 라운드마다 30초입니다. 한 명만 내면 안 낸 사람이 기권패하고, 둘 다 안 내면 무효입니다. 앱 연결이 끊긴 것만으로는 바로 지지 않습니다.
- **서바이벌:** 서버 봇에게 질 때까지 도전합니다. 지기 전까지의 승리와 무승부가 기록되며, 30초 제한도 적용됩니다. 도중에 나가면 기록하지 않습니다.
- **친구 대전:** 방을 만들면 6자리 코드가 나오고, 친구가 코드를 입력하면 시작합니다. 방은 10분 동안 열려 있으며 결과는 랭킹과 전적에 반영되지 않습니다.
- **리액션:** PVP와 친구 대전 중에만 정해진 5개(ㅋㅋ, 헉!, 굿!, 아차, GG)를 보낼 수 있습니다. 자유 채팅은 없고, 한 사람이 10초에 3개까지 보낼 수 있습니다. 끄기 버튼을 누르면 상대 리액션이 보이지 않으며 기기에 저장됩니다. 리액션 버튼은 게임 화면 아래에 고정되고, 받은 리액션은 모구 양옆에 2.5초 동안 보입니다(나는 왼쪽, 상대는 오른쪽). 끝난 경기에는 보이지 않습니다.
- **연습:** 앱 안의 오프라인 봇이며 공식 기록에 남지 않습니다.
- **화면:** 게임 화면은 스크롤 없이 한 화면에 보이며, 작은 화면에서는 크기를 줄입니다.
- **랭킹:** PVP는 10경기 이상부터 승률순입니다. 서바이벌은 생존 라운드, 승리 수, 먼저 세운 기록 순입니다. 상위 50명과 함께 내 순위를 보여 줍니다.

공식 경기의 매칭, 판정, 전적은 모두 서버가 결정합니다.

## 로컬 실행

PowerShell 7, Java 25, Android SDK가 필요합니다. 프로젝트 루트(`C:\RPS`)에서 실행합니다.

```powershell
# 이 PC (Docker Desktop 오류로 독립 PostgreSQL 사용)
.\scripts\start-local.ps1 -Portable -Background

# Docker Desktop이 정상인 환경
.\scripts\start-local.ps1

# 서버 상태 확인
Invoke-RestMethod http://127.0.0.1:8080/actuator/health

# Android 에뮬레이터를 켠 뒤 앱 실행 (기본 API 주소 10.0.2.2:8080)
cd mobile
..\.tools\flutter\bin\flutter.bat run
```

두 기기 데모는 [docs/DEMO.md](docs/DEMO.md)의 `scripts/demo-usb.ps1` 절차를 따릅니다. 직접 연결할 때는 휴대폰을 USB로 연결한 뒤 `adb reverse tcp:8080 tcp:8080`을 설정하고 `--dart-define=API_URL=http://127.0.0.1:8080`으로 실행합니다. USB를 다시 연결하면 reverse 설정도 다시 해야 합니다. 서버는 `127.0.0.1`에만 바인딩되어 외부에 공개되지 않습니다. 독립 PostgreSQL은 포트 `54329`, 데이터는 `.local/pgdata`에 있으며 Docker DB와 동시에 띄우지 않습니다.

선택 설정 (`--dart-define`):
- `KAKAO_NATIVE_APP_KEY`: 카카오 로그인 활성화. 서버 `.env`에도 `KAKAO_APP_ID`가 필요합니다.
- `SUPPORT_EMAIL`: 설정 화면의 문의 주소. 기본값은 `mogu.support.app@gmail.com`입니다.

`.env` 값은 출력하거나 Git에 올리지 않습니다.

## 검사

```powershell
# Flutter: 분석, 위젯 테스트, debug APK
cd mobile
..\.tools\flutter\bin\flutter.bat analyze
..\.tools\flutter\bin\flutter.bat test
..\.tools\flutter\bin\flutter.bat build apk --debug

# 백엔드 규칙 테스트 (DB 불필요)
cd ..\backend
.\mvnw.cmd "-Dmaven.repo.local=C:\RPS\.tools\m2" "-Dtest=RulesTest" test
```

백엔드 **전체** 테스트(두 계정 PVP 흐름 포함)는 PostgreSQL이 필요합니다. 개발 DB 랭킹이 오염되지 않도록 테스트 전용 DB `mogu_test`를 씁니다. `.env`를 현재 PowerShell 프로세스에만 불러온 뒤 실행합니다.

```powershell
$env:DB_URL = 'jdbc:postgresql://localhost:54329/mogu_test'
cd backend; .\mvnw.cmd "-Dmaven.repo.local=C:\RPS\.tools\m2" test
```

`mogu_test`는 처음 한 번 `createdb -h 127.0.0.1 -p 54329 -U mogu mogu_test`로 만듭니다. GitHub Actions CI는 push할 때마다 임시 PostgreSQL로 같은 검사를 실행합니다.

## 브랜치

- `main`: 데모처럼 검증을 마친 버전만 올립니다. 병합하려면 별도 승인이 필요합니다.
- `develop`: 기본 브랜치입니다. 단계가 끝나고 CI를 통과하면 병합합니다.
- `feature/stage-N-...`, `feature/content-N-...`: 단계별 작업 브랜치이며 `develop`에서 분기합니다.

## 아직 없는 것

카카오 실계정 로그인 검증, 실제 이메일 비밀번호 재설정, refresh token(데모용 액세스 토큰은 7일, 출시 전 refresh token 필수), 외부 서버 운영, Play 스토어 서명과 출시, AI 패턴 리포트는 아직 없습니다. 진행 중인 경기는 서버 메모리에 있어 서버를 재시작하면 사라집니다(완료된 기록은 DB에 남음).
