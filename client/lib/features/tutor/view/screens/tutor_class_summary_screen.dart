import 'package:client/core/failure/failure.dart';
import 'package:client/core/localization/app_language.dart';
import 'package:client/core/providers/current_user_notifier.dart';
import 'package:client/features/payments/model/payment_summary.dart';
import 'package:client/features/payments/repositories/payments_remote_repository.dart';
import 'package:fpdart/fpdart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TutorClassSummaryScreen extends ConsumerStatefulWidget {
  final String classCode;

  const TutorClassSummaryScreen({required this.classCode, super.key});

  @override
  ConsumerState<TutorClassSummaryScreen> createState() =>
      _TutorClassSummaryScreenState();
}

class _TutorClassSummaryScreenState
    extends ConsumerState<TutorClassSummaryScreen> {
  PaymentSummary? _summary;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  Future<void> _loadSummary() async {
    final user = ref.read(currentUserProvider);
    if (user == null) {
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    final result = await ref
        .read(paymentsRemoteRepositoryProvider)
        .getSummaryByClassCode(token: user.token, classCode: widget.classCode);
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

    return Scaffold(
      appBar: AppBar(
        title: Text(
          strings.text(en: 'Tutor class details', vi: 'Tình trạng lớp'),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _loadSummary,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.classCode,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    strings.text(
                      en: 'This screen is optimized for notification deeplinks so tutors can quickly open class and payout status.',
                      vi: 'Xem nhanh tình trạng lớp, học phí đang giữ và chi trả cho bạn.',
                    ),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            if (_loading && _summary == null) ...[
              const SizedBox(height: 32),
              const Center(child: CircularProgressIndicator()),
            ] else if (_error != null && _summary == null) ...[
              const SizedBox(height: 20),
              _TutorSummaryMessageCard(
                icon: Icons.error_outline_rounded,
                message: _error!,
                actionLabel: strings.text(en: 'Reload', vi: 'Tải lại'),
                onPressed: _loading ? null : _loadSummary,
              ),
            ] else if (_summary != null) ...[
              const SizedBox(height: 20),
              _TutorSummaryCard(summary: _summary!),
            ],
          ],
        ),
      ),
    );
  }
}

class _TutorSummaryCard extends StatelessWidget {
  final PaymentSummary summary;

  const _TutorSummaryCard({required this.summary});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppStrings(Localizations.localeOf(context).languageCode);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings.text(en: 'Payment overview', vi: 'Tổng quan thanh toán'),
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          _TutorSummaryRow(
            label: strings.text(en: 'Class status', vi: 'Trạng thái lớp'),
            value: strings.genericStatusLabel(summary.classStatus),
          ),
          _TutorSummaryRow(
            label: strings.text(en: 'Creation fee', vi: 'Phí tạo lớp'),
            value: '${summary.creationFeeAmount} VND',
          ),
          _TutorSummaryRow(
            label: strings.text(
              en: 'Creation payment',
              vi: 'Thanh toán phí tạo lớp',
            ),
            value: strings.paymentCreationStatusLabel(
              summary.creationPaymentStatus,
            ),
          ),
          _TutorSummaryRow(
            label: strings.text(
              en: 'Current students',
              vi: 'Học viên hiện tại',
            ),
            value: '${summary.currentParticipants}/${summary.maxParticipants}',
          ),
          _TutorSummaryRow(
            label: strings.text(
              en: 'Minimum threshold',
              vi: 'Ngưỡng tối thiểu',
            ),
            value: summary.minParticipants.toString(),
          ),
          _TutorSummaryRow(
            label: strings.text(
              en: 'Minimum reached',
              vi: 'Đã đủ học viên tối thiểu',
            ),
            value: summary.currentParticipants >= summary.minParticipants
                ? strings.text(en: 'Yes', vi: 'Có')
                : strings.text(en: 'No', vi: 'Chưa'),
          ),
          _TutorSummaryRow(
            label: strings.text(
              en: 'Tutor teaching confirmation',
              vi: 'Xác nhận dạy',
            ),
            value: strings.genericStatusLabel(summary.tutorConfirmationStatus),
          ),
          _TutorSummaryRow(
            label: strings.text(
              en: 'Total escrow',
              vi: 'Học phí EConnect đang giữ',
            ),
            value: '${summary.totalEscrowHeld} VND',
          ),
          _TutorSummaryRow(
            label: strings.text(en: 'Payout status', vi: 'Trạng thái chi trả'),
            value: strings.genericStatusLabel(summary.tutorPayoutStatus),
          ),
          _TutorSummaryRow(
            label: strings.text(en: 'Payout amount', vi: 'Số tiền chi trả'),
            value: '${summary.tutorPayoutAmount} VND',
          ),
          _TutorSummaryRow(
            label: strings.text(en: 'Open disputes', vi: 'Khiếu nại đang mở'),
            value: summary.activeDisputes.toString(),
          ),
        ],
      ),
    );
  }
}

class _TutorSummaryRow extends StatelessWidget {
  final String label;
  final String value;

  const _TutorSummaryRow({required this.label, required this.value});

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

class _TutorSummaryMessageCard extends StatelessWidget {
  final IconData icon;
  final String message;
  final String? actionLabel;
  final Future<void> Function()? onPressed;

  const _TutorSummaryMessageCard({
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          Icon(icon, color: cs.onSurfaceVariant, size: 32),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          if (actionLabel != null && onPressed != null) ...[
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () => onPressed!.call(),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}
