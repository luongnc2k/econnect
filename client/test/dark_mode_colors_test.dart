import 'package:client/core/theme/status_colors.dart';
import 'package:client/core/theme/theme.dart';
import 'package:client/features/student/model/class_session_mapper.dart';
import 'package:client/features/student/view/widgets/class_minimum_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'localized_test_utils.dart';

void main() {
  test('theme exposes status colors for each brightness', () {
    expect(
      AppTheme.lightThemeMode.extension<StatusColors>(),
      StatusColors.light,
    );
    expect(AppTheme.darkThemeMode.extension<StatusColors>(), StatusColors.dark);
  });

  testWidgets('minimum notice text uses the dark status tone in dark mode', (
    tester,
  ) async {
    final session = ClassSessionMapper.fromMap({
      'id': 'class-1',
      'class_code': 'CLS-270103-ABCD',
      'title': 'IELTS Speaking',
      'level': 'beginner',
      'location_name': 'Cafe A',
      'topic': 'Speaking',
      'start_time': '2027-01-03T11:00:00Z',
      'end_time': '2027-01-03T12:00:00Z',
      'underfilled_cancel_at': '2027-01-03T07:00:00Z',
      'min_participants': 3,
      'max_participants': 5,
      'current_participants': 1,
      'price': '500000',
      'status': 'scheduled',
      'teacher': {'id': 't-1', 'full_name': 'Minh Thu'},
    });
    await tester.pumpWidget(
      MaterialApp(
        locale: testLocale,
        supportedLocales: testSupportedLocales,
        localizationsDelegates: testLocalizationsDelegates,
        theme: AppTheme.lightThemeMode,
        darkTheme: AppTheme.darkThemeMode,
        themeMode: ThemeMode.dark,
        home: Scaffold(body: ClassMinimumNotice(session: session)),
      ),
    );

    final text = tester.widget<Text>(
      find.textContaining('Lớp cần tối thiểu 3 học viên'),
    );
    expect(text.style?.color, StatusColors.dark.warning.onContainer);
    final box = tester.widget<Container>(find.byKey(classMinimumNoticeKey));
    expect(
      (box.decoration as BoxDecoration).color,
      StatusColors.dark.warning.container,
    );
  });
}
