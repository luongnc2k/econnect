import 'package:client/core/localization/app_language.dart';
import 'package:client/core/providers/current_user_notifier.dart';
import 'package:client/features/profile/model/teacher_my_profile_model.dart';
import 'package:client/features/profile/viewmodel/my_profile_viewmodel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Chan man hinh [child] (vd. tao lop) khi gia su chua co tai khoan nhan tien.
/// Khong ep chuyen trang: hien giai thich, nut mo [setupPath] va nut quay lai.
class TeacherBankAccountGate extends ConsumerStatefulWidget {
  final Widget child;
  final String setupPath;

  const TeacherBankAccountGate({
    super.key,
    required this.child,
    required this.setupPath,
  });

  static const setupButtonKey = Key('teacher-bank-gate-setup');

  @override
  ConsumerState<TeacherBankAccountGate> createState() =>
      _TeacherBankAccountGateState();
}

class _TeacherBankAccountGateState
    extends ConsumerState<TeacherBankAccountGate> {
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadProfile);
  }

  Future<void> _loadProfile() async {
    final currentUser = ref.read(currentUserProvider);
    final state = ref.read(myProfileViewModelProvider);
    if (currentUser?.role == 'teacher' &&
        (state.profile == null || state.profile?.id != currentUser?.id)) {
      await ref.read(myProfileViewModelProvider.notifier).fetchMyProfile();
    }
    if (mounted) setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final isTeacher = ref.watch(currentUserProvider)?.role == 'teacher';
    final profile = ref.watch(myProfileViewModelProvider).profile;
    final needsBank =
        isTeacher &&
        profile is TeacherMyProfileModel &&
        !profile.hasPayoutBankAccount;
    if (!needsBank) return widget.child;

    final strings = ref.watch(appStringsProvider);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(
                  Icons.account_balance_outlined,
                  size: 36,
                  color: cs.primary,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                strings.text(
                  en: 'Add a payout bank account first',
                  vi: 'Cần tài khoản ngân hàng nhận tiền',
                ),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                strings.text(
                  en:
                      'You need a bank account to receive tuition and refunds '
                      'before creating a class.',
                  vi:
                      'Bạn cần thêm tài khoản ngân hàng để nhận học phí và '
                      'hoàn phí trước khi tạo lớp.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  key: TeacherBankAccountGate.setupButtonKey,
                  onPressed: () => context.push(widget.setupPath),
                  child: Text(
                    strings.text(en: 'Set up now', vi: 'Thiết lập ngay'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
