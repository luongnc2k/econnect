import 'package:client/core/constants/legal_links.dart';
import 'package:client/core/localization/app_language.dart';
import 'package:client/core/providers/current_user_notifier.dart';
import 'package:client/features/auth/viewmodel/auth_viewmodel.dart';
import 'package:client/features/profile/repositories/account_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart' show Left, Right;

const deleteAccountButtonKey = Key('profile-delete-account');
const deleteAccountConfirmFieldKey = Key('profile-delete-account-field');
const deleteAccountConfirmKey = Key('profile-delete-account-confirm');

/// Dieu khoan, chinh sach bao mat va xoa tai khoan (yeu cau cua Google Play).
class AccountSettingsSection extends ConsumerStatefulWidget {
  const AccountSettingsSection({super.key});

  @override
  ConsumerState<AccountSettingsSection> createState() =>
      _AccountSettingsSectionState();
}

class _AccountSettingsSectionState
    extends ConsumerState<AccountSettingsSection> {
  bool _deleting = false;

  Future<void> _confirmDelete() async {
    final strings = ref.read(appStringsProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _DeleteAccountDialog(strings: strings),
    );
    if (confirmed != true || !mounted) return;
    final token = ref.read(currentUserProvider)?.token;
    if (token == null) return;

    setState(() => _deleting = true);
    final result = await ref
        .read(accountRepositoryProvider)
        .deleteMyAccount(token);
    if (!mounted) return;
    setState(() => _deleting = false);
    final messenger = ScaffoldMessenger.of(context);
    switch (result) {
      case Left(value: final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
      case Right():
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              strings.text(
                en: 'Your account has been deleted.',
                vi: 'Tài khoản của bạn đã được xóa.',
              ),
            ),
          ),
        );
        ref.read(authViewModelProvider.notifier).logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.description_outlined),
          title: Text(
            strings.text(en: 'Terms of use', vi: 'Điều khoản sử dụng'),
          ),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => LegalLinks.open(LegalLinks.terms),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.privacy_tip_outlined),
          title: Text(
            strings.text(en: 'Privacy policy', vi: 'Chính sách bảo mật'),
          ),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => LegalLinks.open(LegalLinks.privacy),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          key: deleteAccountButtonKey,
          onPressed: _deleting ? null : _confirmDelete,
          style: TextButton.styleFrom(foregroundColor: cs.error),
          icon: _deleting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.delete_forever_outlined),
          label: Text(strings.text(en: 'Delete account', vi: 'Xóa tài khoản')),
        ),
      ],
    );
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  final AppStrings strings;

  const _DeleteAccountDialog({required this.strings});

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  static const _confirmWord = 'XOA';
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final cs = Theme.of(context).colorScheme;
    final ready = _controller.text.trim().toUpperCase() == _confirmWord;
    return AlertDialog(
      title: Text(strings.text(en: 'Delete account?', vi: 'Xóa tài khoản?')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.text(
                en:
                    'Your name, email, phone, avatar, bank account and profile are deleted and cannot be restored. '
                    'Transaction history is kept anonymously for accounting.\n\n'
                    'You cannot delete the account while you still have upcoming classes, held tuition or open complaints.',
                vi:
                    'Họ tên, email, số điện thoại, ảnh đại diện, tài khoản ngân hàng và hồ sơ sẽ bị xóa, không khôi phục được. '
                    'Lịch sử giao dịch được giữ ở dạng ẩn danh cho kế toán.\n\n'
                    'Bạn không xóa được khi còn lớp sắp học/sắp dạy, học phí đang giữ hoặc khiếu nại đang mở.',
              ),
            ),
            const SizedBox(height: 12),
            Text(
              strings.text(
                en: 'Type $_confirmWord to confirm',
                vi: 'Nhập $_confirmWord để xác nhận',
              ),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            TextField(
              key: deleteAccountConfirmFieldKey,
              controller: _controller,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(strings.text(en: 'Back', vi: 'Quay lại')),
        ),
        FilledButton(
          key: deleteAccountConfirmKey,
          onPressed: ready ? () => Navigator.of(context).pop(true) : null,
          style: FilledButton.styleFrom(
            backgroundColor: cs.error,
            foregroundColor: cs.onError,
          ),
          child: Text(strings.text(en: 'Delete', vi: 'Xóa vĩnh viễn')),
        ),
      ],
    );
  }
}
