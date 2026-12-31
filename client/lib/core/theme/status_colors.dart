import 'package:client/core/theme/app_pallete.dart';
import 'package:flutter/material.dart';

/// Mot cap mau trang thai: [fg] cho icon/nhan, [container] lam nen,
/// [onContainer] cho doan chu dai tren nen do.
@immutable
class StatusTone {
  final Color fg;
  final Color container;
  final Color onContainer;

  const StatusTone({
    required this.fg,
    required this.container,
    required this.onContainer,
  });

  static StatusTone lerp(StatusTone a, StatusTone b, double t) => StatusTone(
    fg: Color.lerp(a.fg, b.fg, t)!,
    container: Color.lerp(a.container, b.container, t)!,
    onContainer: Color.lerp(a.onContainer, b.onContainer, t)!,
  );
}

/// Mau trang thai theo che do sang/toi. Dung `context.status.success`
/// thay cho `Pallete.success` de chu van doc duoc tren nen toi.
/// Moi cap da kiem trong `scripts/check_contrast.py` (>= 4.5:1).
@immutable
class StatusColors extends ThemeExtension<StatusColors> {
  final StatusTone success;
  final StatusTone warning;
  final StatusTone danger;
  final StatusTone info;
  final StatusTone neutral;

  const StatusColors({
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
    required this.neutral,
  });

  static const light = StatusColors(
    success: StatusTone(
      fg: Pallete.success,
      container: Pallete.successSoft,
      onContainer: Color(0xFF1F5129),
    ),
    warning: StatusTone(
      fg: Pallete.warning,
      container: Pallete.warningSoft,
      onContainer: Color(0xFF7A3A06),
    ),
    danger: StatusTone(
      fg: Pallete.danger,
      container: Color(0xFFFDECEC),
      onContainer: Color(0xFF8E1F24),
    ),
    info: StatusTone(
      fg: Pallete.primary,
      container: Pallete.primarySoft,
      onContainer: Color(0xFF153F94),
    ),
    neutral: StatusTone(
      fg: Pallete.navy,
      container: Color(0xFFE8EDF5),
      onContainer: Pallete.navy,
    ),
  );

  static const dark = StatusColors(
    success: StatusTone(
      fg: Color(0xFF7DD78C),
      container: Color(0xFF183A2A),
      onContainer: Color(0xFFB5EDBD),
    ),
    warning: StatusTone(
      fg: Color(0xFFF4B266),
      container: Color(0xFF3D2A12),
      onContainer: Color(0xFFFFDDAF),
    ),
    danger: StatusTone(
      fg: Color(0xFFF2777B),
      container: Color(0xFF4A1C22),
      onContainer: Color(0xFFFFD9DB),
    ),
    info: StatusTone(
      fg: Pallete.darkPrimary,
      container: Pallete.navySoft,
      onContainer: Pallete.darkOnPrimaryContainer,
    ),
    neutral: StatusTone(
      fg: Color(0xFFC9D6E8),
      container: Color(0xFF2A3B55),
      onContainer: Color(0xFFE3EAF4),
    ),
  );

  @override
  StatusColors copyWith({
    StatusTone? success,
    StatusTone? warning,
    StatusTone? danger,
    StatusTone? info,
    StatusTone? neutral,
  }) => StatusColors(
    success: success ?? this.success,
    warning: warning ?? this.warning,
    danger: danger ?? this.danger,
    info: info ?? this.info,
    neutral: neutral ?? this.neutral,
  );

  @override
  StatusColors lerp(StatusColors? other, double t) {
    if (other == null) return this;
    return StatusColors(
      success: StatusTone.lerp(success, other.success, t),
      warning: StatusTone.lerp(warning, other.warning, t),
      danger: StatusTone.lerp(danger, other.danger, t),
      info: StatusTone.lerp(info, other.info, t),
      neutral: StatusTone.lerp(neutral, other.neutral, t),
    );
  }
}

extension StatusColorsContext on BuildContext {
  StatusColors get status {
    final theme = Theme.of(this);
    return theme.extension<StatusColors>() ??
        (theme.brightness == Brightness.dark
            ? StatusColors.dark
            : StatusColors.light);
  }
}
