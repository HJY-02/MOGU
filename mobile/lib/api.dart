import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart';

/// A server response with an error status; [status] lets screens react to specific cases (e.g. 404 after a restart).
class ApiException implements Exception {
  final int status;
  final String message;
  const ApiException(this.status, this.message);
  @override
  String toString() => 'Exception: $message';
}

class Api extends ChangeNotifier {
  static const kakaoKey = String.fromEnvironment('KAKAO_NATIVE_APP_KEY');

  /// Contact address shown in settings. Override with --dart-define=SUPPORT_EMAIL.
  static const supportEmail = String.fromEnvironment(
    'SUPPORT_EMAIL',
    defaultValue: 'mogu.support.app@gmail.com',
  );
  static const base = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://10.0.2.2:8080',
  );
  final storage = const FlutterSecureStorage();
  String? token;
  String nickname = '플레이어';

  /// Hides the opponent's reactions and the reaction bar; kept on this device.
  bool emotesMuted = false;
  bool get loggedIn => token != null;
  Future<void> restore() async {
    token = await storage.read(key: 'token');
    nickname = await storage.read(key: 'nickname') ?? '플레이어';
    emotesMuted = await storage.read(key: 'emotesMuted') == 'true';
    notifyListeners();
  }

  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Object? data,
  }) async {
    try {
      final request = http.Request(method, Uri.parse('$base/api$path'));
      request.headers.addAll({
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      });
      if (data != null) request.body = jsonEncode(data);
      final response = await http.Response.fromStream(await request.send())
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 401) {
        if (!path.startsWith('/auth')) await logout();
        throw ApiException(
          401,
          path.startsWith('/auth') ? '이메일과 비밀번호를 확인해주세요.' : '다시 로그인해주세요.',
        );
      }
      if (response.statusCode >= 400) {
        String message = '요청을 처리하지 못했어요. 다시 시도해주세요.';
        try {
          message = jsonDecode(response.body)['message'] ?? message;
        } catch (_) {}
        throw ApiException(response.statusCode, message);
      }
      return response.body.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
    } on TimeoutException {
      throw Exception('서버 응답이 늦어요. 잠시 후 다시 시도해주세요.');
    } on http.ClientException {
      throw Exception('로컬 서버에 연결할 수 없어요. 서버 실행 상태를 확인해주세요.');
    }
  }

  Future<void> authenticate(
    String email,
    String password,
    String name,
    bool register,
  ) async {
    final result = await call(
      '/auth/${register ? 'register' : 'login'}',
      method: 'POST',
      data: {'email': email, 'password': password, 'nickname': name},
    );
    token = result['accessToken'];
    nickname = result['nickname'];
    await storage.write(key: 'token', value: token);
    await storage.write(key: 'nickname', value: nickname);
    notifyListeners();
  }

  Future<void> setEmotesMuted(bool muted) async {
    emotesMuted = muted;
    notifyListeners();
    await storage.write(key: 'emotesMuted', value: '$muted');
  }

  Future<void> logout() async {
    token = null;
    await storage.delete(key: 'token');
    await storage.delete(key: 'nickname');
    notifyListeners();
  }

  Future<void> requestPasswordReset(String email) async {
    await call(
      '/auth/password-reset/request',
      method: 'POST',
      data: {'email': email},
    );
  }

  Future<void> kakaoLogin() async {
    final kakao = await isKakaoTalkInstalled()
        ? await UserApi.instance.loginWithKakaoTalk()
        : await UserApi.instance.loginWithKakaoAccount();
    final result = await call(
      '/auth/kakao',
      method: 'POST',
      data: {'accessToken': kakao.accessToken},
    );
    token = result['accessToken'];
    nickname = result['nickname'];
    await storage.write(key: 'token', value: token);
    await storage.write(key: 'nickname', value: nickname);
    notifyListeners();
  }
}
