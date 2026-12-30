import 'package:client/core/utils/backend_asset_url.dart';
import 'package:client/features/student/model/class_session.dart';

class ClassSessionMapper {
  static const _vietnamTimeOffset = Duration(hours: 7);

  static ClassSession fromMap(Map<String, dynamic> m) {
    final startTime = parseBackendTime(m['start_time']);
    final endTime = parseBackendTime(m['end_time']);
    final maxSlots = (m['max_participants'] as num).toInt();
    final current = (m['current_participants'] as num).toInt();
    final remaining = maxSlots - current;
    final totalPrice = _toWholeVnd(m['price']);
    final studentPrice = ((totalPrice / maxSlots).round()).toInt();
    final rawTopic = m['topic'];
    final topic = switch (rawTopic) {
      final Map<String, dynamic> topicMap =>
        topicMap['name']?.toString().trim() ?? '',
      _ => rawTopic?.toString().trim() ?? '',
    };
    final teacher = m['teacher'] as Map<String, dynamic>;

    return ClassSession(
      id: m['id'] as String,
      classCode: m['class_code'] as String?,
      title: m['title'] as String,
      location: m['location_name'] as String,
      locationAddress: m['location_address'] as String?,
      locationNotes: m['location_notes'] as String?,
      teacherId: teacher['id'] as String?,
      teacherName: teacher['full_name'] as String,
      teacherAvatarUrl: teacher['avatar_url'] as String?,
      startDateTime: startTime,
      endDateTime: endTime,
      timeText: formatTime(startTime),
      endTimeText: formatTime(endTime),
      priceText: formatPrice(studentPrice),
      totalPriceText: formatPrice(totalPrice),
      imageUrl: normalizeBackendAssetUrl(m['thumbnail_url'] as String?),
      materialUrl: normalizeBackendAssetUrl(m['material_url'] as String?),
      materialFileName: m['material_file_name'] as String?,
      statusText: mapStatus(m['status'] as String),
      countdownText: remaining > 0 ? 'Còn $remaining chỗ' : 'Hết chỗ',
      tags: topic.isEmpty ? const [] : [topic],
      description: m['description'] as String?,
      dateText: formatDate(startTime),
      slotText: '$current/$maxSlots đã đăng ký',
      levelText: mapLevel(m['level'] as String),
      teacherRating: teacher['rating_avg'] != null
          ? double.tryParse(teacher['rating_avg'].toString())
          : null,
      teacherSessionCount: teacher['total_sessions'] as int?,
      teacherReviewCount: teacher['total_reviews'] as int?,
      currentParticipants: current,
      maxParticipants: maxSlots,
      minParticipants: (m['min_participants'] as num?)?.toInt(),
      underfilledCancelAt: m['underfilled_cancel_at'] == null
          ? null
          : parseBackendTime(m['underfilled_cancel_at'] as Object),
      teacherPhone: _nonBlank(m['teacher_phone']),
      tutorConfirmationStatus: m['tutor_confirmation_status'] as String?,
      tuitionAmount: m['tuition_amount'] != null
          ? _toWholeVnd(m['tuition_amount'])
          : studentPrice,
      district:
          (m['location_district'] as String?) ??
          districtFromAddress(m['location_address'] as String?),
      level: m['level'] as String?,
      topic: topic.isEmpty ? null : topic,
      isRegistered: m['is_registered'] == true,
      inWaitlist: m['in_waitlist'] == true,
      waitlistCount: (m['waitlist_count'] as num?)?.toInt() ?? 0,
    );
  }

  static String? _nonBlank(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  static DateTime parseBackendTime(Object value) {
    final utcTime = DateTime.parse(value.toString()).toUtc();
    final vietnamTime = utcTime.add(_vietnamTimeOffset);
    return DateTime(
      vietnamTime.year,
      vietnamTime.month,
      vietnamTime.day,
      vietnamTime.hour,
      vietnamTime.minute,
      vietnamTime.second,
      vietnamTime.millisecond,
      vietnamTime.microsecond,
    );
  }

  /// Gio hien tai theo gio Viet Nam, cung he quy chieu voi
  /// startDateTime/endDateTime (khong phu thuoc mui gio cua may).
  static DateTime vietnamNow() => parseBackendTime(DateTime.now().toUtc());

  static String formatTime(DateTime dt) {
    final diff = _dayDiff(dt);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (diff == 0) return '$hh:$mm Hôm nay';
    if (diff == 1) return '$hh:$mm Ngày mai';
    return '$hh:$mm ${dt.day}/${dt.month}';
  }

  static String formatDate(DateTime dt) {
    final diff = _dayDiff(dt);
    final dayMonth =
        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}';
    if (diff == 0) return 'Hôm nay, $dayMonth';
    if (diff == 1) return 'Ngày mai, $dayMonth';
    return dayMonth;
  }

  /// Dia chi 'so nha, Quan, Thanh pho' -> 'Quan' (giong server).
  static String? districtFromAddress(String? address) {
    final parts = (address ?? '')
        .split(',')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    return parts.length >= 3 ? parts[parts.length - 2] : null;
  }

  static String formatPrice(dynamic price) {
    final str = _toWholeVnd(price).toString();
    final buf = StringBuffer();
    for (int i = 0; i < str.length; i++) {
      if (i > 0 && (str.length - i) % 3 == 0) {
        buf.write('.');
      }
      buf.write(str[i]);
    }
    return '${buf.toString()}đ';
  }

  static int _toWholeVnd(dynamic price) {
    final parsed = num.parse(price.toString());
    return parsed.round();
  }

  static String mapStatus(String status) => switch (status) {
    'scheduled' => 'OPEN',
    'ongoing' => 'LIVE',
    'completed' => 'DONE',
    'cancelled' => 'HUỶ',
    _ => status.toUpperCase(),
  };

  static String mapLevel(String level) => switch (level) {
    'beginner' => 'Beginner',
    'intermediate' => 'Intermediate+',
    'advanced' => 'Advanced',
    _ => level,
  };

  static int _dayDiff(DateTime dt) {
    final now = vietnamNow();
    final today = DateTime(now.year, now.month, now.day);
    final classDay = DateTime(dt.year, dt.month, dt.day);
    return classDay.difference(today).inDays;
  }
}
