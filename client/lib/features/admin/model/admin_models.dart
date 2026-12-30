int _toInt(Object? value) {
  if (value is num) return value.round();
  return num.tryParse(value?.toString() ?? '')?.round() ?? 0;
}

DateTime? _toDate(Object? value) =>
    value == null ? null : DateTime.tryParse(value.toString());

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

/// Mot khieu nai (`GET /payments/admin/complaints`).
class AdminComplaint {
  final String bookingId;
  final String classId;
  final String classCode;
  final String classTitle;
  final String? studentName;
  final String? studentEmail;
  final int tuitionAmount;
  final String status;
  final String? reason;
  final DateTime? openedAt;
  final String? openedBy;
  final String? resolutionNote;
  final DateTime? resolvedAt;
  final DateTime? classEndTime;

  const AdminComplaint({
    required this.bookingId,
    required this.classId,
    required this.classCode,
    required this.classTitle,
    required this.tuitionAmount,
    required this.status,
    this.studentName,
    this.studentEmail,
    this.reason,
    this.openedAt,
    this.openedBy,
    this.resolutionNote,
    this.resolvedAt,
    this.classEndTime,
  });

  bool get isOpen => status == 'open';

  factory AdminComplaint.fromMap(Map<String, dynamic> map) => AdminComplaint(
    bookingId: map['booking_id']?.toString() ?? '',
    classId: map['class_id']?.toString() ?? '',
    classCode: map['class_code']?.toString() ?? '',
    classTitle: map['class_title']?.toString() ?? '',
    studentName: _text(map['student_name']),
    studentEmail: _text(map['student_email']),
    tuitionAmount: _toInt(map['tuition_amount']),
    status: map['status']?.toString() ?? 'open',
    reason: _text(map['reason']),
    openedAt: _toDate(map['opened_at']),
    openedBy: _text(map['opened_by']),
    resolutionNote: _text(map['resolution_note']),
    resolvedAt: _toDate(map['resolved_at']),
    classEndTime: _toDate(map['class_end_time']),
  );
}

/// Lenh chi tra/hoan tien that bai (`GET /payments/admin/payment-issues`).
class AdminPaymentIssue {
  static const tutorPayout = 'tutor_payout';
  static const studentRefund = 'student_refund';
  static const creationFeeRefund = 'creation_fee_refund';

  final String kind;
  final String classId;
  final String classCode;
  final String classTitle;
  final String? bookingId;
  final String? userName;
  final int amount;
  final String? reason;
  final DateTime? failedAt;

  const AdminPaymentIssue({
    required this.kind,
    required this.classId,
    required this.classCode,
    required this.classTitle,
    required this.amount,
    this.bookingId,
    this.userName,
    this.reason,
    this.failedAt,
  });

  factory AdminPaymentIssue.fromMap(Map<String, dynamic> map) =>
      AdminPaymentIssue(
        kind: map['kind']?.toString() ?? '',
        classId: map['class_id']?.toString() ?? '',
        classCode: map['class_code']?.toString() ?? '',
        classTitle: map['class_title']?.toString() ?? '',
        bookingId: _text(map['booking_id']),
        userName: _text(map['user_name']),
        amount: _toInt(map['amount']),
        reason: _text(map['reason']),
        failedAt: _toDate(map['failed_at']),
      );
}
