/// Trạng thái khiếu nại của học viên đang đăng nhập cho một lớp
/// (`GET /payments/classes/{id}/my-complaint`).
class StudentComplaintStatus {
  static const none = 'none';
  static const open = 'open';
  static const resolvedValid = 'resolved_valid';
  static const resolvedRejected = 'resolved_rejected';

  final String classId;
  final String? bookingId;
  final String status;
  final bool canComplain;
  final String? reason;
  final DateTime? openedAt;
  final String? openedBy;
  final String? resolutionNote;
  final DateTime? resolvedAt;
  final DateTime? deadline;
  final String? unavailableReason;
  final String hotline;

  const StudentComplaintStatus({
    required this.classId,
    this.bookingId,
    this.status = none,
    this.canComplain = false,
    this.reason,
    this.openedAt,
    this.openedBy,
    this.resolutionNote,
    this.resolvedAt,
    this.deadline,
    this.unavailableReason,
    this.hotline = '',
  });

  bool get isOpen => status == open;
  bool get isResolved => status == resolvedValid || status == resolvedRejected;
  bool get openedByAdmin => openedBy == 'admin';

  /// Thẻ khiếu nại chỉ hiện khi học viên có thể gửi hoặc đã có khiếu nại.
  bool get shouldShowCard => bookingId != null && (canComplain || status != none);

  factory StudentComplaintStatus.fromMap(Map<String, dynamic> map) {
    DateTime? date(String key) {
      final value = map[key];
      return value == null ? null : DateTime.tryParse(value.toString())?.toLocal();
    }

    String? text(String key) {
      final value = map[key]?.toString().trim();
      return value == null || value.isEmpty ? null : value;
    }

    return StudentComplaintStatus(
      classId: map['class_id']?.toString() ?? '',
      bookingId: text('booking_id'),
      status: text('status') ?? none,
      canComplain: map['can_complain'] == true,
      reason: text('reason'),
      openedAt: date('opened_at'),
      openedBy: text('opened_by'),
      resolutionNote: text('resolution_note'),
      resolvedAt: date('resolved_at'),
      deadline: date('deadline'),
      unavailableReason: text('unavailable_reason'),
      hotline: text('hotline') ?? '',
    );
  }
}
