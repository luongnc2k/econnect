class StudentClassBookingStatus {
  final String classId;
  final bool hasBooking;
  final bool isRegistered;
  final String? bookingId;
  final String? bookingStatus;
  final String? paymentStatus;
  final String? escrowStatus;
  final String? paymentReference;
  final int? tuitionAmount;
  final DateTime? bookedAt;

  /// Hoc vien tu huy duoc (truoc gio hoc it nhat 12 gio, hoan 100%).
  final bool canSelfCancel;
  final DateTime? selfCancelDeadline;
  final String? selfCancelUnavailableReason;

  const StudentClassBookingStatus({
    required this.classId,
    required this.hasBooking,
    required this.isRegistered,
    this.bookingId,
    this.bookingStatus,
    this.paymentStatus,
    this.escrowStatus,
    this.paymentReference,
    this.tuitionAmount,
    this.bookedAt,
    this.canSelfCancel = false,
    this.selfCancelDeadline,
    this.selfCancelUnavailableReason,
  });

  bool get hasPendingRegistration =>
      bookingStatus == 'payment_pending' || paymentStatus == 'pending';

  bool get shouldHidePaymentAction => isRegistered || hasPendingRegistration;

  factory StudentClassBookingStatus.fromMap(Map<String, dynamic> map) {
    return StudentClassBookingStatus(
      classId: map['class_id'] as String? ?? '',
      hasBooking: map['has_booking'] as bool? ?? false,
      isRegistered: map['is_registered'] as bool? ?? false,
      bookingId: map['booking_id'] as String?,
      bookingStatus: map['booking_status'] as String?,
      paymentStatus: map['payment_status'] as String?,
      escrowStatus: map['escrow_status'] as String?,
      paymentReference: map['payment_reference'] as String?,
      tuitionAmount: _toIntOrNull(map['tuition_amount']),
      bookedAt: map['booked_at'] != null
          ? DateTime.tryParse(map['booked_at'].toString())
          : null,
      canSelfCancel: map['can_self_cancel'] == true,
      selfCancelDeadline: map['self_cancel_deadline'] != null
          ? DateTime.tryParse(map['self_cancel_deadline'].toString())
          : null,
      selfCancelUnavailableReason:
          map['self_cancel_unavailable_reason'] as String?,
    );
  }
}

int? _toIntOrNull(dynamic value) {
  if (value == null) {
    return null;
  }
  if (value is num) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value) ?? double.tryParse(value)?.toInt();
  }
  return null;
}
