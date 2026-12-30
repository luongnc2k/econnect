import 'package:client/core/failure/failure.dart';
import 'package:client/core/localization/app_language.dart';
import 'package:client/core/providers/current_user_notifier.dart';
import 'package:client/core/router/app_router.dart';
import 'package:client/features/payments/model/payment_summary.dart';
import 'package:client/features/payments/repositories/payments_remote_repository.dart';
import 'package:client/features/profile/view/widgets/my_profile_view.dart';
import 'package:client/features/tutor/view/screens/tutor_home_tab.dart';
import 'package:client/features/tutor/view/screens/tutor_schedule_screen.dart';
import 'package:client/features/tutor/viewmodel/tutor_home_viewmodel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';

class TutorNavShell extends ConsumerStatefulWidget {
  const TutorNavShell({super.key});

  @override
  ConsumerState<TutorNavShell> createState() => _TutorNavShellState();
}

class _TutorNavShellState extends ConsumerState<TutorNavShell> {
  int _currentIndex = 0;

  late final List<Widget> _screens = [
    TutorHomeTab(
      onProfileTap: () => setState(() => _currentIndex = 3),
      onScheduleTap: () => setState(() => _currentIndex = 1),
    ),
    const TutorScheduleScreen(),
    const _TutorPaymentTab(),
    const _ProfileTab(),
  ];

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);

    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: _screens),
      floatingActionButton: _currentIndex == 0
          ? FloatingActionButton.extended(
              onPressed: () async {
                await context.push(AppRoutes.teacherCreateClass);
                if (!mounted) {
                  return;
                }
                await ref
                    .read(tutorHomeViewModelProvider.notifier)
                    .refresh(silent: true);
              },
              icon: const Icon(Icons.add_rounded),
              label: Text(strings.createClassNow),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) => setState(() => _currentIndex = index),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home_rounded),
            label: strings.text(en: 'Home', vi: 'Trang chủ'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.calendar_month_outlined),
            selectedIcon: const Icon(Icons.calendar_month_rounded),
            label: strings.text(en: 'Schedule', vi: 'Lịch dạy'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.payments_outlined),
            selectedIcon: const Icon(Icons.payments_rounded),
            label: strings.text(en: 'Payments', vi: 'Thanh toán'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline_rounded),
            selectedIcon: const Icon(Icons.person_rounded),
            label: strings.text(en: 'Profile', vi: 'Hồ sơ'),
          ),
        ],
      ),
    );
  }
}

class _TutorPaymentTab extends ConsumerStatefulWidget {
  const _TutorPaymentTab();

  @override
  ConsumerState<_TutorPaymentTab> createState() => _TutorPaymentTabState();
}

class _TutorPaymentTabState extends ConsumerState<_TutorPaymentTab> {
  final _controller = TextEditingController();
  PaymentSummary? _summary;
  String? _error;
  bool _loading = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadSummary() async {
    final strings = ref.read(appStringsProvider);
    final user = ref.read(currentUserProvider);
    if (user == null) {
      return;
    }
    final code = _controller.text.trim().toUpperCase();
    if (code.isEmpty) {
      setState(() {
        _error = strings.text(
          en: 'Enter a class code to look up payments.',
          vi: 'Nhập mã lớp để tra cứu thanh toán.',
        );
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    final result = await ref
        .read(paymentsRemoteRepositoryProvider)
        .getSummaryByClassCode(token: user.token, classCode: code);
    if (!mounted) {
      return;
    }

    setState(() => _loading = false);
    if (result is Left<AppFailure, PaymentSummary>) {
      setState(() {
        _summary = null;
        _error = result.value.message;
      });
      return;
    }

    if (result is Right<AppFailure, PaymentSummary>) {
      setState(() {
        _summary = result.value;
        _error = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = ref.watch(appStringsProvider);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            strings.text(en: 'Payment tracking', vi: 'Theo dõi thanh toán'),
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            strings.text(
              en: 'Enter a class code to view the creation fee, escrow amount, tutor payout, and current disputes.',
              vi: 'Nhập mã lớp để xem phí tạo lớp, học phí đang giữ, chi trả cho bạn và khiếu nại hiện tại.',
            ),
            style: TextStyle(color: cs.onSurfaceVariant, height: 1.45),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: strings.text(en: 'Class code', vi: 'Mã lớp'),
              hintText: strings.text(
                en: 'E.g. CLS-260315-ABCD',
                vi: 'VD: CLS-260315-ABCD',
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _loading ? null : _loadSummary,
            child: Text(
              _loading
                  ? strings.text(en: 'Loading...', vi: 'Đang tải...')
                  : strings.text(en: 'View status', vi: 'Xem trạng thái'),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: cs.error)),
          ],
          if (_summary != null) ...[
            const SizedBox(height: 20),
            _SummaryCard(summary: _summary!),
          ],
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final PaymentSummary summary;

  const _SummaryCard({required this.summary});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppStrings(Localizations.localeOf(context).languageCode);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings.text(
              en: 'Reconciliation overview',
              vi: 'Tổng quan đối soát',
            ),
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          _SummaryRow(
            label: strings.text(en: 'Class status', vi: 'Trạng thái lớp'),
            value: strings.genericStatusLabel(summary.classStatus),
          ),
          _SummaryRow(
            label: strings.text(en: 'Creation fee', vi: 'Phí tạo lớp'),
            value: '${summary.creationFeeAmount} VND',
          ),
          _SummaryRow(
            label: strings.text(
              en: 'Creation fee payment',
              vi: 'Thanh toán phí tạo lớp',
            ),
            value: strings.paymentCreationStatusLabel(
              summary.creationPaymentStatus,
            ),
          ),
          _SummaryRow(
            label: strings.text(
              en: 'Current students',
              vi: 'Học viên hiện tại',
            ),
            value: '${summary.currentParticipants}/${summary.maxParticipants}',
          ),
          _SummaryRow(
            label: strings.text(
              en: 'Minimum threshold',
              vi: 'Ngưỡng tối thiểu',
            ),
            value: summary.minParticipants.toString(),
          ),
          _SummaryRow(
            label: strings.text(
              en: 'Minimum students reached',
              vi: 'Đã đủ học viên tối thiểu',
            ),
            value: summary.currentParticipants >= summary.minParticipants
                ? strings.text(en: 'Yes', vi: 'Có')
                : strings.text(en: 'No', vi: 'Chưa'),
          ),
          _SummaryRow(
            label: strings.text(en: 'Tutor confirmation', vi: 'Xác nhận dạy'),
            value: strings.genericStatusLabel(summary.tutorConfirmationStatus),
          ),
          _SummaryRow(
            label: strings.text(
              en: 'Total escrow',
              vi: 'Học phí EConnect đang giữ',
            ),
            value: '${summary.totalEscrowHeld} VND',
          ),
          _SummaryRow(
            label: strings.text(en: 'Tutor payout', vi: 'Chi trả cho bạn'),
            value: strings.genericStatusLabel(summary.tutorPayoutStatus),
          ),
          _SummaryRow(
            label: strings.text(en: 'Payout amount', vi: 'Số tiền chi trả'),
            value: '${summary.tutorPayoutAmount} VND',
          ),
          _SummaryRow(
            label: strings.text(en: 'Open disputes', vi: 'Dispute đang mở'),
            value: summary.activeDisputes.toString(),
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;

  const _SummaryRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileTab extends ConsumerWidget {
  const _ProfileTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const SafeArea(child: MyProfileView());
  }
}
