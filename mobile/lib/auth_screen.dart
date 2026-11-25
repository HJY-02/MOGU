import 'package:flutter/material.dart';

import 'api.dart';
import 'design.dart';

class AuthScreen extends StatefulWidget {
  final Api api;
  const AuthScreen(this.api, {super.key});
  @override
  State<AuthScreen> createState() => _AuthState();
}

class _AuthState extends State<AuthScreen> {
  final email = TextEditingController(),
      password = TextEditingController(),
      passwordConfirm = TextEditingController(),
      nickname = TextEditingController();
  bool register = false, busy = false, hidden = true;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    passwordConfirm.dispose();
    nickname.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (register && password.text != passwordConfirm.text) {
      showError(context, '비밀번호가 서로 달라요. 다시 확인해줘.');
      return;
    }
    setState(() => busy = true);
    try {
      await widget.api.authenticate(
        email.text.trim(),
        password.text,
        nickname.text.trim(),
        register,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> loginKakao() async {
    setState(() => busy = true);
    try {
      await widget.api.kakaoLogin();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> requestPasswordReset() async {
    final recoveryEmail = TextEditingController(text: email.text.trim());
    final requested = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '비밀번호 재설정',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            const Text('가입할 때 사용한 이메일을 입력해줘.', style: TextStyle(color: muted)),
            const SizedBox(height: 20),
            TextField(
              controller: recoveryEmail,
              keyboardType: TextInputType.emailAddress,
              autofocus: true,
              decoration: const InputDecoration(labelText: '이메일'),
            ),
            const SizedBox(height: 20),
            SolidButton('재설정 링크 요청', onTap: () => Navigator.pop(context, true)),
          ],
        ),
      ),
    );
    if (requested != true) {
      recoveryEmail.dispose();
      return;
    }
    setState(() => busy = true);
    try {
      await widget.api.requestPasswordReset(recoveryEmail.text.trim());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('재설정 안내를 요청했어요. 이메일 설정 후 실제 발송이 활성화됩니다.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      recoveryEmail.dispose();
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        children: [
          const Center(child: Mogu(size: 150)),
          Text(
            register ? '모구의 새 친구가 되어줘!' : '다시 만나서 반가워!',
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          const Text('나의 승부와 기록을 차곡차곡.', style: TextStyle(color: muted)),
          const SizedBox(height: 28),
          if (register) ...[
            TextField(
              controller: nickname,
              maxLength: 24,
              decoration: const InputDecoration(labelText: '닉네임'),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(labelText: '이메일'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: password,
            obscureText: hidden,
            onSubmitted: (_) {
              if (!busy) submit();
            },
            decoration: InputDecoration(
              labelText: '비밀번호',
              helperText: register ? '8~16자로 입력해주세요.' : null,
              suffixIcon: IconButton(
                tooltip: hidden ? '비밀번호 보기' : '비밀번호 숨기기',
                onPressed: () => setState(() => hidden = !hidden),
                icon: Icon(
                  hidden
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          if (register) ...[
            const SizedBox(height: 16),
            TextField(
              controller: passwordConfirm,
              obscureText: hidden,
              onSubmitted: (_) {
                if (!busy) submit();
              },
              decoration: const InputDecoration(labelText: '비밀번호 확인'),
            ),
          ],
          const SizedBox(height: 24),
          SolidButton(
            busy
                ? '잠시만 기다려줘...'
                : register
                ? '회원가입'
                : '로그인',
            onTap: busy ? null : submit,
          ),
          const SizedBox(height: 18),
          TextButton(
            onPressed: busy ? null : () => setState(() => register = !register),
            child: Text(register ? '이미 계정이 있어요' : '처음이에요 · 회원가입'),
          ),
          if (!register)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: busy
                      ? null
                      : () => showDialog<void>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('아이디 찾기'),
                            content: const Text(
                              '모구의 아이디는 가입할 때 사용한 이메일이에요. 이메일 계정이 기억나지 않으면 해당 이메일 서비스의 계정 찾기를 이용해줘.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('확인'),
                              ),
                            ],
                          ),
                        ),
                  child: const Text('아이디 찾기'),
                ),
                const Text('·', style: TextStyle(color: muted)),
                TextButton(
                  onPressed: busy ? null : requestPasswordReset,
                  child: const Text('비밀번호 찾기'),
                ),
              ],
            ),
          const Divider(height: 32),
          OutlinedButton(
            onPressed: Api.kakaoKey.isEmpty || busy ? null : loginKakao,
            child: Text(
              Api.kakaoKey.isEmpty ? '카카오 로그인 · 연동 준비 중' : '카카오로 시작하기',
            ),
          ),
        ],
      ),
    ),
  );
}
