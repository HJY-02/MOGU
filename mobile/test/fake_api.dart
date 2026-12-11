import 'package:mogu/api.dart';

/// Answers API calls from a script instead of the network. Starts logged in.
class FakeApi extends Api {
  final dynamic Function(String path) answer;
  FakeApi(this.answer) {
    token = 'test-token';
    nickname = '테스터';
  }

  /// Skips secure storage, which has no platform channel in widget tests.
  @override
  Future<void> logout() async {
    token = null;
    notifyListeners();
  }

  /// Same as above: the choice only lives in memory during tests.
  @override
  Future<void> setEmotesMuted(bool muted) async {
    emotesMuted = muted;
    notifyListeners();
  }

  @override
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Object? data,
  }) async => answer(path);
}
