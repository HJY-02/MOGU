# 모구 Flutter 앱

Android용 Flutter 앱입니다. 실행 방법, 검사 명령, 게임 규칙은 [루트 README](../README.md)를 참고하세요.

| 파일 | 역할 |
| --- | --- |
| `lib/main.dart` | 앱 시작, 홈 화면(진행 중인 경기 이어하기 배너), 하단 탭 |
| `lib/api.dart` | 서버 호출, 토큰 저장, `ApiException` |
| `lib/game_screen.dart` | 연습, PVP, 서바이벌 경기 화면 |
| `lib/records_screen.dart` | 랭킹(내 순위 포함), 내 기록 |
| `lib/settings_screen.dart` | 계정, 게임 규칙, 문의, 앱 정보 |
| `lib/auth_screen.dart` | 로그인, 회원가입, 비밀번호 재설정 요청 |
| `lib/design.dart` | 색상, 모구 이미지, 공통 위젯 |
| `test/` | 위젯 테스트. `fake_api.dart`로 네트워크 없이 화면을 검사 |
