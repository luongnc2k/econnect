import 'package:client/core/localization/app_language.dart';
import 'package:client/core/theme/app_pallete.dart';
import 'package:client/features/student/model/class_browse_query.dart';
import 'package:client/features/student/model/class_session.dart';
import 'package:client/features/student/model/class_session_mapper.dart';
import 'package:flutter/material.dart';

/// Thong tin co ban de luot xem lop (khong co anh bia). Chi tiet day du nam o
/// man Chi tiet lop.

String _two(int v) => v.toString().padLeft(2, '0');

String classWeekdayShort(DateTime d, AppStrings strings) {
  const vi = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
  const en = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return (strings.isVietnamese ? vi : en)[d.weekday - 1];
}

String classTimeLabel(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

String classDayTimeLabel(DateTime d, AppStrings strings) =>
    '${classWeekdayShort(d, strings)} ${_two(d.day)}/${_two(d.month)} · '
    '${classTimeLabel(d)}';

String classTopicLevelLabel(ClassSession s, AppStrings strings) {
  final topic = s.topic ?? (s.tags.isNotEmpty ? s.tags.first : '');
  final level = classSessionLevelLabel(s, strings);
  return [topic, level].where((p) => p.trim().isNotEmpty).join(' · ');
}

/// Trinh do cua lop, cung nhan o moi man ("Cơ bản" / "Trung cấp" / "Nâng cao").
String classSessionLevelLabel(ClassSession s, AppStrings strings) {
  final level = s.level;
  return level == null ? (s.levelText ?? '') : classLevelLabel(level, strings);
}

/// Ngay hoc: "Hôm nay, 03/01" / "Thứ Bảy, 03/01" (giong tieu de nhom ngay).
String classSessionDateLabel(ClassSession s, AppStrings strings) {
  final start = s.startDateTime;
  if (start == null) return strings.classDateText(s.dateText) ?? '--';
  return classDayHeader(start, strings);
}

/// Gio bat dau "18:00" (ngay da nam o o Ngay rieng).
String classSessionStartLabel(ClassSession s) {
  final start = s.startDateTime;
  return start == null ? s.displayStartTimeText : classTimeLabel(start);
}

String? classSessionEndLabel(ClassSession s) {
  final end = s.endDateTime;
  return end == null ? s.displayEndTimeText : classTimeLabel(end);
}

/// Mot dong ngay gio cho the lop: "T7 03/01 · 18:00".
String classSessionDayTimeLabel(ClassSession s, AppStrings strings) {
  final start = s.startDateTime;
  return start == null
      ? strings.classTimeText(s.timeText)
      : classDayTimeLabel(start, strings);
}

String classLevelLabel(String level, AppStrings strings) => switch (level) {
  'beginner' => strings.text(en: 'Beginner', vi: 'Cơ bản'),
  'intermediate' => strings.text(en: 'Intermediate', vi: 'Trung cấp'),
  'advanced' => strings.text(en: 'Advanced', vi: 'Nâng cao'),
  _ => level,
};

String classTimeOfDayLabel(ClassTimeOfDay time, AppStrings strings) =>
    switch (time) {
      ClassTimeOfDay.morning => strings.text(en: 'Morning', vi: 'Sáng'),
      ClassTimeOfDay.afternoon => strings.text(en: 'Afternoon', vi: 'Chiều'),
      ClassTimeOfDay.evening => strings.text(en: 'Evening', vi: 'Tối'),
    };

String classSortLabel(ClassSort sort, AppStrings strings) => switch (sort) {
  ClassSort.soonest => strings.text(en: 'Soonest', vi: 'Sớm nhất'),
  ClassSort.priceAsc => strings.text(en: 'Lowest fee', vi: 'Học phí thấp'),
  ClassSort.ratingDesc => strings.text(en: 'Top rated', vi: 'Đánh giá cao'),
  ClassSort.almostFull => strings.text(en: 'Almost full', vi: 'Sắp đủ người'),
};

String classMoneyLabel(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return '${buffer}đ';
}

String classPriceRangeLabel(int? min, int? max, AppStrings strings) {
  if (min != null && max != null) {
    return '${classMoneyLabel(min)} – ${classMoneyLabel(max)}';
  }
  if (min != null)
    return strings.text(en: 'From ', vi: 'Từ ') + classMoneyLabel(min);
  return strings.text(en: 'Up to ', vi: 'Đến ') + classMoneyLabel(max ?? 0);
}

String classDayHeader(DateTime day, AppStrings strings) {
  const vi = [
    'Thứ Hai',
    'Thứ Ba',
    'Thứ Tư',
    'Thứ Năm',
    'Thứ Sáu',
    'Thứ Bảy',
    'Chủ Nhật',
  ];
  const en = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  final now = ClassSessionMapper.vietnamNow();
  final today = DateTime(now.year, now.month, now.day);
  final diff = DateTime(day.year, day.month, day.day).difference(today).inDays;
  final date = '${_two(day.day)}/${_two(day.month)}';
  if (diff == 0) return '${strings.text(en: 'Today', vi: 'Hôm nay')}, $date';
  if (diff == 1)
    return '${strings.text(en: 'Tomorrow', vi: 'Ngày mai')}, $date';
  return '${(strings.isVietnamese ? vi : en)[day.weekday - 1]}, $date';
}

/// Nhan si so: "Da dang ky", "Da du 6/6" hoac "4/8 hoc vien".
class ClassSeatBadge extends StatelessWidget {
  final ClassSession session;

  const ClassSeatBadge({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final current = session.currentParticipants;
    final max = session.maxParticipants;
    late final IconData icon;
    late final String label;
    late final String semantics;
    late final Color fg;
    late final Color bg;
    if (session.isRegistered) {
      icon = Icons.check_rounded;
      label = strings.text(en: 'Registered', vi: 'Đã đăng ký');
      semantics = label;
      fg = Pallete.success;
      bg = Pallete.successSoft;
    } else if (current == null || max == null) {
      return const SizedBox.shrink();
    } else if (session.isFull) {
      icon = Icons.lock_outline_rounded;
      label = strings.text(en: 'Full $current/$max', vi: 'Đã đủ $current/$max');
      semantics = strings.text(
        en: 'Class full, $current of $max students',
        vi: 'Lớp đã đủ, $current trên $max học viên',
      );
      fg = Pallete.navy;
      bg = const Color(0xFFE8EDF5);
    } else if (session.studentsNeededForMinimum > 0) {
      final min = session.minParticipants!;
      icon = Icons.hourglass_top_rounded;
      label = strings.text(
        en: '$current/$max · min $min',
        vi: '$current/$max · cần $min',
      );
      semantics = strings.text(
        en: '$current of $max students, needs at least $min to run',
        vi: '$current trên $max học viên, cần tối thiểu $min để mở lớp',
      );
      fg = Pallete.warning;
      bg = Pallete.warningSoft;
    } else {
      final nearlyFull = (session.seatsLeft ?? 99) <= 2;
      icon = Icons.groups_outlined;
      label = strings.text(
        en: '$current/$max students',
        vi: '$current/$max học viên',
      );
      semantics = strings.text(
        en: '$current of $max students registered',
        vi: '$current trên $max học viên đã đăng ký',
      );
      fg = nearlyFull ? Pallete.warning : Pallete.success;
      bg = nearlyFull ? Pallete.warningSoft : Pallete.successSoft;
    }
    return Semantics(
      label: semantics,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Minh Thu ★ 4,8" — ten giao vien va sao danh gia.
class ClassTeacherRating extends StatelessWidget {
  final ClassSession session;
  final double fontSize;

  const ClassTeacherRating({
    super.key,
    required this.session,
    this.fontSize = 12,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rating = session.teacherRating;
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final ratingText = rating == null ? null : strings.ratingText(rating);
    return Row(
      children: [
        Flexible(
          child: Text(
            session.teacherName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w500,
              color: cs.onSurface,
            ),
          ),
        ),
        if (ratingText != null) ...[
          const SizedBox(width: 6),
          Semantics(
            label: strings.text(
              en: 'Rating $ratingText out of 5',
              vi: 'Đánh giá $ratingText trên 5',
            ),
            excludeSemantics: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.star_rounded,
                  size: fontSize + 2,
                  color: Pallete.star,
                ),
                const SizedBox(width: 2),
                Text(
                  ratingText,
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _MetaLine extends StatelessWidget {
  final IconData icon;
  final String text;

  const _MetaLine({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 14, color: cs.onSurfaceVariant),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// The lon cho hang ngang o Trang chu.
class ClassFeedCard extends StatelessWidget {
  final ClassSession session;
  final VoidCallback? onTap;
  final double width;

  const ClassFeedCard({
    super.key,
    required this.session,
    this.onTap,
    this.width = 220,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    return SizedBox(
      width: width,
      child: Material(
        color: cs.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: cs.outlineVariant),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  classTopicLevelLabel(session, strings).toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: cs.primary,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 40,
                  child: Text(
                    session.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                ClassTeacherRating(session: session, fontSize: 13),
                const SizedBox(height: 6),
                _MetaLine(
                  icon: Icons.schedule_rounded,
                  text: classSessionDayTimeLabel(session, strings),
                ),
                const SizedBox(height: 4),
                _MetaLine(
                  icon: Icons.place_outlined,
                  text: session.district ?? session.location,
                ),
                const SizedBox(height: 8),
                Divider(height: 1, color: cs.outlineVariant),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        session.priceText,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    ClassSeatBadge(session: session),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The gon mot dong cho danh sach (tab Buoi hoc, Lich hoc).
class ClassCompactTile extends StatelessWidget {
  final ClassSession session;
  final VoidCallback? onTap;

  const ClassCompactTile({super.key, required this.session, this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final start = session.startDateTime;
    final dimmed = session.isFull && !session.isRegistered;
    final duration = session.durationMinutes;
    final place = session.district ?? session.location;
    return Material(
      color: dimmed ? cs.surfaceContainerLow : cs.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: cs.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 56,
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: dimmed
                      ? cs.surfaceContainerHighest
                      : cs.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    Text(
                      start == null ? '--:--' : classTimeLabel(start),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: dimmed ? cs.onSurface : cs.onPrimaryContainer,
                      ),
                    ),
                    if (duration != null)
                      Text(
                        strings.text(en: '$duration min', vi: '$duration phút'),
                        style: TextStyle(
                          fontSize: 11,
                          color: dimmed ? cs.onSurface : cs.onPrimaryContainer,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    ClassTeacherRating(session: session),
                    const SizedBox(height: 3),
                    Text(
                      [
                        classTopicLevelLabel(session, strings),
                        place,
                      ].where((p) => p.isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    session.priceText,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ClassSeatBadge(session: session),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
