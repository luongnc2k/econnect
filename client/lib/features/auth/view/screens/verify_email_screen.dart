import 'package:client/core/localization/app_language.dart';
import 'package:client/core/router/app_router.dart';
import 'package:client/features/auth/repositories/account_recovery_repository.dart';
import 'package:client/features/auth/view/widgets/auth_scroll_body.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart' show Left, Right;
import 'package:go_router/go_router.dart';

const verifyEmailCodeKey = Key('verify-email-code');
const verifyEmailConfirmKey = Key('verify-email-confirm');
const verifyEmailResendKey = Key('verify-email-resend');

/// Xac minh email sau khi dang ky bang email (ma 6 so).
class VerifyEmailScreen extends ConsumerStatefulWidget {
  final String email;

  /// Mo tu man dang nhap: gui ma moi ngay (ma cu co the da het han).
  final bool resendOnOpen;

  const VerifyEmailScreen({
    super.key,
    required this.email,
    this.resendOnOpen = false,
  });

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  final _codeController = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.resendOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _resend());
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _show(String message) {
    if (message.isEmpty || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _resend() async {
    setState(() => _busy = true);
    final result = await ref
        .read(accountRecoveryRepositoryProvider)
        .requestEmailVerification(widget.email);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case Left(value: final failure):
        _show(failure.message);
      case Right(value: final message):
        _show(message);
    }
  }

  Future<void> _confirm() async {
    final strings = ref.read(appStringsProvider);
    final code = _codeController.text.trim();
    if (code.length != 6) {
      _show(
        strings.text(en: 'Enter the 6-digit code', vi: 'Nhập mã gồm 6 chữ số'),
      );
      return;
    }
    setState(() => _busy = true);
    final result = await ref
        .read(accountRecoveryRepositoryProvider)
        .confirmEmailVerification(email: widget.email, code: code);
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
        title: Text(strings.text(en: 'Verify email', vi: 'Xác minh email')),
      ),
      body: AuthScrollBody(
        isLoading: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              strings.text(
                en: 'We sent a 6-digit code to ${widget.email}. Enter it to activate your account. Check the Spam folder if you cannot find it.',
                vi: 'EConnect đã gửi mã 6 số tới ${widget.email}. Nhập mã để kích hoạt tài khoản. Không thấy thư thì kiểm tra mục Spam.',
              ),
              style: TextStyle(color: cs.onSurfaceVariant, height: 1.5),
            ),
            const SizedBox(height: 20),
            TextField(
              key: verifyEmailCodeKey,
              controller: _codeController,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              maxLength: 6,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: strings.text(en: 'Code', vi: 'Mã xác minh'),
                prefixIcon: const Icon(Icons.pin_outlined, size: 20),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: verifyEmailConfirmKey,
                onPressed: _busy ? null : _confirm,
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : Text(strings.text(en: 'Verify', vi: 'Xác minh')),
              ),
            ),
            TextButton(
              key: verifyEmailResendKey,
              onPressed: _busy ? null : _resend,
              child: Text(strings.text(en: 'Resend code', vi: 'Gửi lại mã')),
            ),
          ],
        ),
      ),
    );
  }
}
