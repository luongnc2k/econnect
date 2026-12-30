import 'package:client/features/student/model/class_session_mapper.dart';
import 'package:client/features/student/model/enrolled_student_preview.dart';

class ClassSession {
  final String? id;
  final String? classCode;
  final String title;
  final String location;
  final String? locationAddress;
  final String? locationNotes;
  final String? teacherId;
  final String teacherName;
  final String? teacherAvatarUrl;
  final String timeText;
  final String? endTimeText;
  final String priceText;
  final String? totalPriceText;
  final String? imageUrl;
  final String? materialUrl;
  final String? materialFileName;
  final String statusText;
  final String? countdownText;
  final List<String> tags;

  final DateTime? startDateTime;
  final DateTime? endDateTime;

  final String? description;
  final String? dateText;
  final String? slotText;
  final String? levelText;
  final double? teacherRating;
  final int? teacherSessionCount;
  final int? teacherReviewCount;
  final List<EnrolledStudentPreview> enrolledStudents;
  final List<String> enrolledInitials;
  final int? extraEnrolled;

  /// Si so dang ky va toi da (null voi du lieu cu/mock).
  final int? currentParticipants;
  final int? maxParticipants;

  /// Si so toi thieu de lop dien ra; chua du truoc [underfilledCancelAt] thi lop tu huy.
  final int? minParticipants;
  final DateTime? underfilledCancelAt;

  /// SĐT gia su, chi co khi hoc vien da dang ky (trong cua so lien lac).
  final String? teacherPhone;

  /// waiting_minimum | pending | confirmed
  final String? tutorConfirmationStatus;
  final int? tuitionAmount;
  final String? district;
  final String? level;
  final String? topic;
  final bool isRegistered;
  final bool inWaitlist;
  final int waitlistCount;

  const ClassSession({
    this.id,
    this.classCode,
    required this.title,
    required this.location,
    this.locationAddress,
    this.locationNotes,
    this.teacherId,
    required this.teacherName,
    this.teacherAvatarUrl,
    required this.timeText,
    this.endTimeText,
    required this.priceText,
    this.totalPriceText,
    this.imageUrl,
    this.materialUrl,
    this.materialFileName,
    this.statusText = 'OPEN',
    this.countdownText,
    this.tags = const [],
    this.startDateTime,
    this.endDateTime,
    this.description,
    this.dateText,
    this.slotText,
    this.levelText,
    this.teacherRating,
    this.teacherSessionCount,
    this.teacherReviewCount,
    this.enrolledStudents = const [],
    this.enrolledInitials = const [],
    this.extraEnrolled,
    this.currentParticipants,
    this.maxParticipants,
    this.minParticipants,
    this.underfilledCancelAt,
    this.teacherPhone,
    this.tutorConfirmationStatus,
    this.tuitionAmount,
    this.district,
    this.level,
    this.topic,
    this.isRegistered = false,
    this.inWaitlist = false,
    this.waitlistCount = 0,
  });

  bool get isFull {
    final current = currentParticipants;
    final max = maxParticipants;
    return current != null && max != null && max > 0 && current >= max;
  }

  /// So hoc vien con thieu de du toi thieu (0 khi da du hoac thieu du lieu).
  int get studentsNeededForMinimum {
    final current = currentParticipants;
    final min = minParticipants;
    if (current == null || min == null) return 0;
    return (min - current).clamp(0, min);
  }

  int? get seatsLeft {
    final current = currentParticipants;
    final max = maxParticipants;
    if (current == null || max == null) return null;
    return (max - current).clamp(0, max);
  }

  /// Trang thai de hien thi. Server giu `scheduled` (OPEN) suot buoi hoc va
  /// den khi job chi tra chay, nen suy ra theo gio: dang hoc -> LIVE, da qua
  /// gio ket thuc -> ENDED.
  String displayStatusAt(DateTime now) {
    if (statusText != 'OPEN') return statusText;
    final start = startDateTime;
    final end = endDateTime;
    if (end != null && !now.isBefore(end)) return 'ENDED';
    if (start != null && !now.isBefore(start)) return 'LIVE';
    return statusText;
  }

  String get displayStatus => displayStatusAt(ClassSessionMapper.vietnamNow());

  /// Thoi luong buoi hoc (phut), null neu thieu gio ket thuc.
  int? get durationMinutes {
    final start = startDateTime;
    final end = endDateTime;
    if (start == null || end == null) return null;
    return end.difference(start).inMinutes;
  }

  String get displayStartTimeText {
    final separatorIndex = timeText.indexOf(' - ');
    if (separatorIndex == -1) {
      return timeText;
    }
    return timeText.substring(0, separatorIndex).trim();
  }

  String? get displayEndTimeText {
    final explicitEnd = endTimeText?.trim();
    if (explicitEnd != null && explicitEnd.isNotEmpty) {
      return explicitEnd;
    }

    final separatorIndex = timeText.indexOf(' - ');
    if (separatorIndex == -1) {
      return null;
    }

    final trailing = timeText.substring(separatorIndex + 3).trim();
    return trailing.isEmpty ? null : trailing;
  }

  bool get hasLearningMaterial {
    final url = materialUrl?.trim();
    return url != null && url.isNotEmpty;
  }

  ClassSession withLearningMaterialFallback(ClassSession fallback) {
    if (hasLearningMaterial || !fallback.hasLearningMaterial) {
      return this;
    }

    return ClassSession(
      id: id,
      classCode: classCode,
      title: title,
      location: location,
      locationAddress: locationAddress,
      locationNotes: locationNotes,
      teacherId: teacherId,
      teacherName: teacherName,
      teacherAvatarUrl: teacherAvatarUrl,
      timeText: timeText,
      endTimeText: endTimeText,
      priceText: priceText,
      totalPriceText: totalPriceText,
      imageUrl: imageUrl,
      materialUrl: fallback.materialUrl,
      materialFileName: materialFileName ?? fallback.materialFileName,
      statusText: statusText,
      countdownText: countdownText,
      tags: tags,
      startDateTime: startDateTime,
      endDateTime: endDateTime,
      description: description,
      dateText: dateText,
      slotText: slotText,
      levelText: levelText,
      teacherRating: teacherRating,
      teacherSessionCount: teacherSessionCount,
      teacherReviewCount: teacherReviewCount,
      enrolledStudents: enrolledStudents,
      enrolledInitials: enrolledInitials,
      extraEnrolled: extraEnrolled,
      currentParticipants: currentParticipants,
      maxParticipants: maxParticipants,
      minParticipants: minParticipants,
      underfilledCancelAt: underfilledCancelAt,
      teacherPhone: teacherPhone,
      tutorConfirmationStatus: tutorConfirmationStatus,
      tuitionAmount: tuitionAmount,
      district: district,
      level: level,
      topic: topic,
      isRegistered: isRegistered,
      inWaitlist: inWaitlist,
      waitlistCount: waitlistCount,
    );
  }

  ClassSession withWaitlist({required bool inWaitlist, required int count}) {
    return ClassSession(
      id: id,
      classCode: classCode,
      title: title,
      location: location,
      locationAddress: locationAddress,
      locationNotes: locationNotes,
      teacherId: teacherId,
      teacherName: teacherName,
      teacherAvatarUrl: teacherAvatarUrl,
      timeText: timeText,
      endTimeText: endTimeText,
      priceText: priceText,
      totalPriceText: totalPriceText,
      imageUrl: imageUrl,
      materialUrl: materialUrl,
      materialFileName: materialFileName,
      statusText: statusText,
      countdownText: countdownText,
      tags: tags,
      startDateTime: startDateTime,
      endDateTime: endDateTime,
      description: description,
      dateText: dateText,
      slotText: slotText,
      levelText: levelText,
      teacherRating: teacherRating,
      teacherSessionCount: teacherSessionCount,
      teacherReviewCount: teacherReviewCount,
      enrolledStudents: enrolledStudents,
      enrolledInitials: enrolledInitials,
      extraEnrolled: extraEnrolled,
      currentParticipants: currentParticipants,
      maxParticipants: maxParticipants,
      minParticipants: minParticipants,
      underfilledCancelAt: underfilledCancelAt,
      teacherPhone: teacherPhone,
      tutorConfirmationStatus: tutorConfirmationStatus,
      tuitionAmount: tuitionAmount,
      district: district,
      level: level,
      topic: topic,
      isRegistered: isRegistered,
      inWaitlist: inWaitlist,
      waitlistCount: count,
    );
  }
}
