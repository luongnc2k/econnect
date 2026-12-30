import 'package:client/core/localization/app_language.dart';
import 'package:client/core/router/app_router.dart';
import 'package:client/features/admin/model/admin_models.dart';
import 'package:client/features/admin/repositories/admin_repository.dart';
import 'package:client/features/auth/viewmodel/auth_viewmodel.dart';
import 'package:client/features/student/model/class_session_mapper.dart';
import 'package:client/features/student/view/widgets/class_list_items.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart' show Left, Right;
import 'package:go_router/go_router.dart';

const adminComplaintAcceptKey = Key('admin-complaint-accept');
const adminComplaintRejectKey = Key('admin-complaint-reject');
const adminResolveConfirmKey = Key('admin-resolve-confirm');
const adminRetryKey = Key('admin-issue-retry');

String _vnDateTime(DateTime? value, AppStrings strings) {
  if (value == null) return '--';
  final vn = ClassSessionMapper.parseBackendTime(value.toUtc());
  return '${classTimeLabel(vn)} ${classDayHeader(vn, strings)}';
}

/// Khu vuc admin: xu ly khieu nai va thu lai chi tra/hoan tien that bai.
class AdminHomeScreen extends ConsumerWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('EConnect Admin'),
          actions: [
            IconButton(
              tooltip: strings.text(en: 'Notifications', vi: 'Thông báo'),
              icon: const Icon(Icons.notifications_outlined),
              onPressed: () => context.push(AppRoutes.notifications),
            ),
            IconButton(
              tooltip: strings.text(en: 'Sign out', vi: 'Đăng xuất'),
              icon: const Icon(Icons.logout_rounded),
              onPressed: () =>
                  ref.read(authViewModelProvider.notifier).logout(),
            ),
          ],
          bottom: TabBar(
            tabs: [
              Tab(
                text: strings.text(en: 'Complaints', vi: 'Khiếu nại'),
              ),
              Tab(
                text: strings.text(en: 'Failed payouts', vi: 'Chi trả lỗi'),
              ),
            ],
          ),
        ),
        body: const TabBarView(
          children: [AdminComplaintsTab(), AdminPaymentIssuesTab()],
        ),
      ),
    );
  }
}

class AdminComplaintsTab extends ConsumerStatefulWidget {
  const AdminComplaintsTab({super.key});

  @override
  ConsumerState<AdminComplaintsTab> createState() => _AdminComplaintsTabState();
}

class _AdminComplaintsTabState extends ConsumerState<AdminComplaintsTab> {
  String _status = 'open';
  List<AdminComplaint> _items = const [];
  bool _loading = true;
  String? _error;
  String? _busyBookingId;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await ref
        .read(adminRepositoryProvider)
        .getComplaints(status: _status);
    if (!mounted) return;
    setState(() {
      _loading = false;
      switch (result) {
        case Left(value: final failure):
          _error = failure.message;
        case Right(value: final items):
          _items = items;
      }
    });
  }

  Future<void> _resolve(AdminComplaint item, {required bool isValid}) async {
    final strings = ref.read(appStringsProvider);
    final note = await showDialog<String>(
      context: context,
      builder: (_) =>
          _ResolveDialog(strings: strings, isValid: isValid, item: item),
    );
    if (note == null || !mounted) return;
    setState(() => _busyBookingId = item.bookingId);
    final result = await ref
        .read(adminRepositoryProvider)
        .resolveComplaint(
          bookingId: item.bookingId,
          isValid: isValid,
          note: note,
        );
    if (!mounted) return;
    setState(() => _busyBookingId = null);
    final messenger = ScaffoldMessenger.of(context);
    switch (result) {
      case Left(value: final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
      case Right():
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              isValid
                  ? strings.text(
                      en: 'Complaint accepted, the student is being refunded.',
                      vi: 'Đã chấp nhận khiếu nại, học viên đang được hoàn tiền.',
                    )
                  : strings.text(
                      en: 'Complaint rejected.',
                      vi: 'Đã từ chối khiếu nại.',
                    ),
            ),
          ),
        );
        await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final filters = {
      'open': strings.text(en: 'Open', vi: 'Đang mở'),
      'resolved_valid': strings.text(en: 'Accepted', vi: 'Đã chấp nhận'),
      'resolved_rejected': strings.text(en: 'Rejected', vi: 'Đã từ chối'),
    };
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final entry in filters.entries)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: _status == entry.key,
                  onSelected: (_) {
                    setState(() => _status = entry.key);
                    _load();
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            _Message(text: _error!, isError: true)
          else if (_items.isEmpty)
            _Message(
              text: strings.text(
                en: 'No complaints here.',
                vi: 'Không có khiếu nại nào.',
              ),
            )
          else
            for (final item in _items) ...[
              _ComplaintCard(
                item: item,
                strings: strings,
                busy: _busyBookingId == item.bookingId,
                onAccept: () => _resolve(item, isValid: true),
                onReject: () => _resolve(item, isValid: false),
              ),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }
}

class _ComplaintCard extends StatelessWidget {
  final AdminComplaint item;
  final AppStrings strings;
  final bool busy;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  const _ComplaintCard({
    required this.item,
    required this.strings,
    required this.busy,
    required this.onAccept,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.classTitle,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              '${item.classCode} · ${strings.text(en: 'ended', vi: 'kết thúc')} '
              '${_vnDateTime(item.classEndTime, strings)}',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Text(
              '${item.studentName ?? '--'}'
              '${item.studentEmail == null ? '' : ' · ${item.studentEmail}'}',
            ),
            Text(
              '${strings.text(en: 'Tuition', vi: 'Học phí')}: '
              '${classMoneyLabel(item.tuitionAmount)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (item.reason != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(item.reason!),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              '${strings.text(en: 'Opened', vi: 'Gửi lúc')} '
              '${_vnDateTime(item.openedAt, strings)}'
              '${item.openedBy == 'admin' ? strings.text(en: ' · via hotline', vi: ' · ghi nhận qua hotline') : ''}',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            if (item.resolutionNote != null) ...[
              const SizedBox(height: 6),
              Text(
                '${strings.text(en: 'Admin note', vi: 'Ghi chú xử lý')}: ${item.resolutionNote}',
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
            ],
            if (item.isOpen) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: adminComplaintRejectKey,
                      onPressed: busy ? null : onReject,
                      child: Text(strings.text(en: 'Reject', vi: 'Từ chối')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: adminComplaintAcceptKey,
                      onPressed: busy ? null : onAccept,
                      child: Text(
                        strings.text(
                          en: 'Accept & refund',
                          vi: 'Chấp nhận, hoàn tiền',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Xac nhan xu ly khieu nai, kem ghi chu gui cho hoc vien va gia su.
class _ResolveDialog extends StatefulWidget {
  final AppStrings strings;
  final bool isValid;
  final AdminComplaint item;

  const _ResolveDialog({
    required this.strings,
    required this.isValid,
    required this.item,
  });

  @override
  State<_ResolveDialog> createState() => _ResolveDialogState();
}

class _ResolveDialogState extends State<_ResolveDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final note = _controller.text.trim();
    // Tu choi phai co ly do de hoc vien hieu ket qua.
    final ready = widget.isValid || note.isNotEmpty;
    return AlertDialog(
      title: Text(
        widget.isValid
            ? strings.text(en: 'Accept complaint?', vi: 'Chấp nhận khiếu nại?')
            : strings.text(en: 'Reject complaint?', vi: 'Từ chối khiếu nại?'),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.isValid
                ? strings.text(
                    en: '${classMoneyLabel(widget.item.tuitionAmount)} will be refunded to the student. Other students of the class are still paid out to the tutor.',
                    vi: 'Học viên được hoàn ${classMoneyLabel(widget.item.tuitionAmount)}. Học phí của các học viên khác vẫn được chi cho gia sư.',
                  )
                : strings.text(
                    en: 'The tuition goes back to the normal payout.',
                    vi: 'Học phí quay lại chi trả bình thường cho gia sư.',
                  ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            maxLines: 3,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: widget.isValid
                  ? strings.text(
                      en: 'Note (optional)',
                      vi: 'Ghi chú (không bắt buộc)',
                    )
                  : strings.text(
                      en: 'Reason (required)',
                      vi: 'Lý do (bắt buộc)',
                    ),
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(strings.text(en: 'Back', vi: 'Quay lại')),
        ),
        FilledButton(
          key: adminResolveConfirmKey,
          onPressed: ready ? () => Navigator.of(context).pop(note) : null,
          child: Text(strings.text(en: 'Confirm', vi: 'Xác nhận')),
        ),
      ],
    );
  }
}

class AdminPaymentIssuesTab extends ConsumerStatefulWidget {
  const AdminPaymentIssuesTab({super.key});

  @override
  ConsumerState<AdminPaymentIssuesTab> createState() =>
      _AdminPaymentIssuesTabState();
}

class _AdminPaymentIssuesTabState extends ConsumerState<AdminPaymentIssuesTab> {
  List<AdminPaymentIssue> _items = const [];
  bool _loading = true;
  String? _error;
  AdminPaymentIssue? _busy;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await ref.read(adminRepositoryProvider).getPaymentIssues();
    if (!mounted) return;
    setState(() {
      _loading = false;
      switch (result) {
        case Left(value: final failure):
          _error = failure.message;
        case Right(value: final items):
          _items = items;
      }
    });
  }

  Future<void> _retry(AdminPaymentIssue issue) async {
    final strings = ref.read(appStringsProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.text(en: 'Retry transfer?', vi: 'Thử chuyển lại?')),
        content: Text(
          strings.text(
            en: 'A real transfer of ${classMoneyLabel(issue.amount)} will be sent through payOS. Fix the bank details first if the failure was caused by them.',
            vi: 'Hệ thống sẽ gửi lệnh chuyển thật ${classMoneyLabel(issue.amount)} qua payOS. Nếu lỗi do sai tài khoản ngân hàng, hãy nhờ người nhận sửa trước.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.text(en: 'Back', vi: 'Quay lại')),
          ),
          FilledButton(
            key: adminResolveConfirmKey,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.text(en: 'Retry', vi: 'Thử lại')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = issue);
    final result = await ref.read(adminRepositoryProvider).retry(issue);
    if (!mounted) return;
    setState(() => _busy = null);
    final message = switch (result) {
      Left(value: final failure) => failure.message,
      Right(value: final text) => text,
    };
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final cs = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            _Message(text: _error!, isError: true)
          else if (_items.isEmpty)
            _Message(
              text: strings.text(
                en: 'No failed payouts or refunds.',
                vi: 'Không có lệnh chi trả hay hoàn tiền nào bị lỗi.',
              ),
            )
          else
            for (final issue in _items) ...[
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        switch (issue.kind) {
                          AdminPaymentIssue.studentRefund => strings.text(
                            en: 'Student refund',
                            vi: 'Hoàn tiền học viên',
                          ),
                          AdminPaymentIssue.creationFeeRefund => strings.text(
                            en: 'Creation fee refund',
                            vi: 'Hoàn phí tạo lớp',
                          ),
                          _ => strings.text(
                            en: 'Tutor payout',
                            vi: 'Chi trả gia sư',
                          ),
                        },
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: cs.primary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        issue.classTitle,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        issue.classCode,
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${issue.userName ?? '--'} · ${classMoneyLabel(issue.amount)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (issue.reason != null)
                        Text(issue.reason!, style: TextStyle(color: cs.error)),
                      Text(
                        _vnDateTime(issue.failedAt, strings),
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonalIcon(
                          key: adminRetryKey,
                          onPressed: _busy == issue
                              ? null
                              : () => _retry(issue),
                          icon: const Icon(Icons.refresh_rounded),
                          label: Text(strings.text(en: 'Retry', vi: 'Thử lại')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  final bool isError;

  const _Message({required this.text, this.isError = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: isError ? cs.error : cs.onSurfaceVariant),
      ),
    );
  }
}
