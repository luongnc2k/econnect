class EnrolledStudent {
  final String id;
  final String fullName;
  final String? avatarUrl;
  final String status; // pending | confirmed | completed | no_show
  final DateTime bookedAt;

  /// Chi co trong cua so lien lac (tu khi dang ky den 2 gio sau buoi hoc).
  final String? phone;

  const EnrolledStudent({
    required this.id,
    required this.fullName,
    this.avatarUrl,
    required this.status,
    required this.bookedAt,
    this.phone,
  });

  factory EnrolledStudent.fromMap(Map<String, dynamic> m) => EnrolledStudent(
    id: m['id'] as String,
    fullName: m['full_name'] as String,
    avatarUrl: m['avatar_url'] as String?,
    status: m['status'] as String,
    bookedAt: DateTime.parse(m['booked_at'] as String),
    phone: (m['phone'] as String?)?.trim().isEmpty ?? true
        ? null
        : (m['phone'] as String).trim(),
  );

  String get statusLabel {
    switch (status) {
      case 'confirmed':
        return 'Đã xác nhận';
      case 'completed':
        return 'Hoàn thành';
      case 'no_show':
        return 'Vắng mặt';
      default:
        return 'Chờ xác nhận';
    }
  }
}
