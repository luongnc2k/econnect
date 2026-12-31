import 'package:client/core/localization/app_language.dart';
import 'package:client/core/theme/status_colors.dart';
import 'package:client/features/student/model/student_complaint_status.dart';
import 'package:client/features/student/view/widgets/class_list_items.dart';
import 'package:flutter/material.dart';

const int complaintReasonMaxLength = 1000;
const complaintReasonFieldKey = Key('class-complaint-reason');
const complaintSubmitKey = Key('class-complaint-submit');

/// Thẻ khiếu nại trên màn chi tiết lớp: gửi khiếu nại trong 2 giờ sau buổi học
/// và theo dõi kết quả xử lý.
class ClassComplaintCard extends StatelessWidget {
  final StudentComplaintStatus status;
  final AppStrings strings;
  final bool submitting;
  final VoidCallback onStartComplaint;
  final VoidCallback onCallHotline;

  static const startButtonKey = Key('class-complaint-start');

  const ClassComplaintCard({
    super.key,
    required this.status,
    required this.strings,
    required this.submitting,
    required this.onStartComplaint,
    required this.onCallHotline,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final badge = _badge(context.status);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.report_gmailerrorred_rounded, color: cs.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _title(),
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
              ),
              if (badge != null) badge,
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _description(),
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: cs.onSurfaceVariant,
            ),
          ),
          if (status.reason != null &&
              status.status != StudentComplaintStatus.none) ...[
            const SizedBox(height: 12),
            _QuoteBlock(
              label: strings.text(
                en: 'Your complaint',
                vi: 'Nội dung khiếu nại',
              ),
              text: status.reason!,
              meta: _openedMeta(),
            ),
          ],
          if (status.isResolved && status.resolutionNote != null) ...[
            const SizedBox(height: 10),
            _QuoteBlock(
              label: strings.text(
                en: 'EConnect response',
                vi: 'Phản hồi của EConnect',
              ),
              text: status.resolutionNote!,
              meta: status.resolvedAt == null
                  ? null
                  : classDayTimeLabel(status.resolvedAt!, strings),
            ),
          ],
          const SizedBox(height: 14),
          if (status.canComplain)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: startButtonKey,
                onPressed: submitting ? null : onStartComplaint,
                icon: submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.edit_note_rounded),
                label: Text(
                  strings.text(en: 'Submit a complaint', vi: 'Gửi khiếu nại'),
                ),
              ),
            ),
          if (status.canComplain) const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onCallHotline,
              icon: const Icon(Icons.support_agent_rounded, size: 18),
              label: Text(
                strings.text(
                  en: 'Call hotline ${status.hotline}',
                  vi: 'Gọi hotline ${status.hotline}',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _title() => switch (status.status) {
    StudentComplaintStatus.open => strings.text(
      en: 'Complaint under review',
      vi: 'Khiếu nại đang được xử lý',
    ),
    StudentComplaintStatus.resolvedValid => strings.text(
      en: 'Complaint accepted',
      vi: 'Khiếu nại được chấp nhận',
    ),
    StudentComplaintStatus.resolvedRejected => strings.text(
      en: 'Complaint not accepted',
      vi: 'Khiếu nại không được chấp nhận',
    ),
    _ => strings.text(
      en: 'Problem with this class?',
      vi: 'Buổi học có vấn đề?',
    ),
  };

  String _description() {
    switch (status.status) {
      case StudentComplaintStatus.open:
        return strings.text(
          en: 'EConnect is verifying your complaint. The tutor payout for this class is on hold, and you will be notified of the result.',
          vi: 'EConnect đang xác minh khiếu nại của bạn. Khoản chi trả cho gia sư được tạm giữ, kết quả sẽ được gửi qua thông báo.',
        );
      case StudentComplaintStatus.resolvedValid:
        return strings.text(
          en: 'Your tuition is refunded to the bank account in your profile.',
          vi: 'Học phí của bạn được hoàn về tài khoản ngân hàng trong hồ sơ.',
        );
      case StudentComplaintStatus.resolvedRejected:
        return strings.text(
          en: 'Each class can only be complained about once. Call the hotline if you need more help.',
          vi: 'Mỗi buổi học chỉ được khiếu nại một lần. Gọi hotline nếu bạn cần hỗ trợ thêm.',
        );
      default:
        final deadline = status.deadline;
        final until = deadline == null
            ? ''
            : classDayTimeLabel(deadline, strings);
        return strings.text(
          en: 'If the tutor was absent, late or the class did not match its description, you can complain until $until. The tutor payout is held until EConnect verifies it.',
          vi: 'Nếu gia sư vắng mặt, đến muộn hoặc buổi học không đúng mô tả, bạn có thể khiếu nại đến $until. Khoản chi trả cho gia sư sẽ được tạm giữ đến khi EConnect xác minh.',
        );
    }
  }

  String? _openedMeta() {
    final openedAt = status.openedAt;
    final parts = <String>[
      if (openedAt != null) classDayTimeLabel(openedAt, strings),
      if (status.openedByAdmin)
        strings.text(en: 'recorded via hotline', vi: 'ghi nhận qua hotline'),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  Widget? _badge(StatusColors tones) {
    final (String label, Color fg, Color bg)? spec = switch (status.status) {
      StudentComplaintStatus.open => (
        strings.text(en: 'Reviewing', vi: 'Đang xử lý'),
        tones.warning.fg,
        tones.warning.container,
      ),
      StudentComplaintStatus.resolvedValid => (
        strings.text(en: 'Refunded', vi: 'Hoàn tiền'),
        tones.success.fg,
        tones.success.container,
      ),
      StudentComplaintStatus.resolvedRejected => (
        strings.text(en: 'Rejected', vi: 'Từ chối'),
        tones.danger.fg,
        tones.danger.container,
      ),
      _ => null,
    };
    if (spec == null) return null;
    final (label, fg, bg) = spec;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

class _QuoteBlock extends StatelessWidget {
  final String label;
  final String text;
  final String? meta;

  const _QuoteBlock({required this.label, required this.text, this.meta});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            text,
            style: TextStyle(fontSize: 14, height: 1.4, color: cs.onSurface),
          ),
          if (meta != null) ...[
            const SizedBox(height: 6),
            Text(
              meta!,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

/// Bottom sheet nhập lý do khiếu nại. Trả về lý do đã nhập hoặc null nếu hủy.
Future<String?> showComplaintSheet(BuildContext context, AppStrings strings) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ComplaintSheet(strings: strings),
  );
}

class _ComplaintSheet extends StatefulWidget {
  final AppStrings strings;

  const _ComplaintSheet({required this.strings});

  @override
  State<_ComplaintSheet> createState() => _ComplaintSheetState();
}

class _ComplaintSheetState extends State<_ComplaintSheet> {
  final _controller = TextEditingController();
  bool _confirmed = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final cs = Theme.of(context).colorScheme;
    final reason = _controller.text.trim();
    final canSubmit = reason.isNotEmpty && _confirmed;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings.text(en: 'Submit a complaint', vi: 'Gửi khiếu nại'),
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            strings.text(
              en: 'Describe what happened. EConnect will contact you and the tutor to verify.',
              vi: 'Mô tả điều đã xảy ra. EConnect sẽ liên hệ bạn và gia sư để xác minh.',
            ),
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            key: complaintReasonFieldKey,
            controller: _controller,
            autofocus: true,
            minLines: 4,
            maxLines: 8,
            maxLength: complaintReasonMaxLength,
            textInputAction: TextInputAction.newline,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: strings.text(en: 'Reason', vi: 'Lý do khiếu nại'),
              hintText: strings.text(
                en: 'E.g. the tutor arrived 40 minutes late',
                vi: 'Ví dụ: gia sư đến muộn 40 phút',
              ),
              alignLabelWithHint: true,
            ),
          ),
          CheckboxListTile(
            value: _confirmed,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            onChanged: (value) => setState(() => _confirmed = value ?? false),
            title: Text(
              strings.text(
                en: 'I understand each class can only be complained about once.',
                vi: 'Tôi hiểu mỗi buổi học chỉ được khiếu nại một lần.',
              ),
              style: const TextStyle(fontSize: 13),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: complaintSubmitKey,
              onPressed: canSubmit
                  ? () => Navigator.of(context).pop(reason)
                  : null,
              child: Text(
                strings.text(en: 'Send complaint', vi: 'Gửi khiếu nại'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
