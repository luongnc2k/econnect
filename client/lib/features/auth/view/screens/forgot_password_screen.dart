import 'package:client/core/localization/app_language.dart';
import 'package:client/core/router/app_router.dart';
import 'package:client/features/auth/repositories/account_recovery_repository.dart';
import 'package:client/features/auth/view/widgets/auth_scroll_body.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart' show Left, Right;
import 'package:go_router/go_router.dart';

const forgotPasswordEmailKey = Key('forgot-password-email');
const forgotPasswordSendKey = Key('forgot-password-send');
const forgotPasswordCodeKey = Key('forgot-password-code');
const forgotPasswordNewKey = Key('forgot-password-new');
const forgotPasswordConfirmKey = Key('forgot-password-confirm');

/// Quen mat khau: nhap email -> nhan ma 6 so -> dat mat khau moi.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  final String? initialEmail;

  const ForgotPasswordScreen({super.key, this.initialEmail});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  late final _emailController = TextEditingController(
    text: widget.initialEmail ?? '',
  );
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  bool _obscure = true;

  @override
  void dispose() {
    _emailController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _show(String message) {
    if (message.isEmpty) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _sendCode() async {
    final strings = ref.read(appStringsProvider);
    final email = _emailController.text.trim();
    if (!email.contains('@')) {
      _show(strings.text(en: 'Enter a valid email', vi: 'Nhập email hợp lệ'));
      return;
    }
    setState(() => _busy = true);
    final result = await ref
        .read(accountRecoveryRepositoryProvider)
        .requestPasswordReset(email);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case Left(value: final failure):
        _show(failure.message);
      case Right(value: final message):
        setState(() => _codeSent = true);
        _show(message);
    }
  }

  Future<void> _confirm() async {
    final strings = ref.read(appStringsProvider);
    final code = _codeController.text.trim();
    final password = _passwordController.text;
    if (code.length != 6) {
      _show(
        strings.text(en: 'Enter the 6-digit code', vi: 'Nhập mã gồm 6 chữ số'),
      );
      return;
    }
    if (password.length < 8) {
      _show(
        strings.text(
          en: 'Password must have at least 8 characters',
          vi: 'Mật khẩu phải có ít nhất 8 ký tự',
        ),
      );
      return;
    }
    setState(() => _busy = true);
    final result = await ref
        .read(accountRecoveryRepositoryProvider)
        .confirmPasswordReset(
          email: _emailController.text.trim(),
          code: code,
          newPassword: password,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case Left(value: final failure):
        _show(failure.message);
      case Right(value: final message):
        _show(message);
        context.go(AppRoutes.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(strings.text(en: 'Forgot password', vi: 'Quên mật khẩu')),
      ),
      body: AuthScrollBody(
        isLoading: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _codeSent
                  ? strings.text(
                      en: 'Enter the 6-digit code sent to your email and choose a new password. Check the Spam folder if you cannot find it.',
                      vi: 'Nhập mã 6 số đã gửi tới email và đặt mật khẩu mới. Không thấy thư thì kiểm tra mục Thư rác (Spam).',
                    )
                  : strings.text(
                      en: 'Enter your account email. We will send a 6-digit code to reset your password.',
                      vi: 'Nhập email tài khoản. EConnect sẽ gửi mã 6 số để bạn đặt lại mật khẩu.',
                    ),
              style: TextStyle(color: cs.onSurfaceVariant, height: 1.5),
            ),
            const SizedBox(height: 20),
            TextField(
              key: forgotPasswordEmailKey,
              controller: _emailController,
              enabled: !_codeSent,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: InputDecoration(
                labelText: 'Email',
                prefixIcon: const Icon(Icons.mail_outline, size: 20),
              ),
            ),
            if (_codeSent) ...[
              const SizedBox(height: 14),
              TextField(
                key: forgotPasswordCodeKey,
                controller: _codeController,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: strings.text(en: 'Code', vi: 'Mã xác nhận'),
                  prefixIcon: const Icon(Icons.pin_outlined, size: 20),
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                key: forgotPasswordNewKey,
                controller: _passwordController,
                obscureText: _obscure,
                autofillHints: const [AutofillHints.newPassword],
                decoration: InputDecoration(
                  labelText: strings.text(
                    en: 'New password',
                    vi: 'Mật khẩu mới',
                  ),
                  prefixIcon: const Icon(Icons.lock_outline, size: 20),
                  suffixIcon: IconButton(
                    tooltip: strings.text(
                      en: _obscure ? 'Show password' : 'Hide password',
                      vi: _obscure ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                    ),
                    icon: Icon(
                      _obscure ? Icons.visibility : Icons.visibility_off,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: _codeSent
                    ? forgotPasswordConfirmKey
                    : forgotPasswordSendKey,
                onPressed: _busy ? null : (_codeSent ? _confirm : _sendCode),
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : Text(
                        _codeSent
                            ? strings.text(
                                en: 'Set new password',
                                vi: 'Đặt mật khẩu mới',
                              )
                            : strings.text(en: 'Send code', vi: 'Gửi mã'),
                      ),
              ),
            ),
            if (_codeSent)
              TextButton(
                onPressed: _busy ? null : _sendCode,
                child: Text(strings.text(en: 'Resend code', vi: 'Gửi lại mã')),
              ),
          ],
        ),
      ),
    );
  }
}
