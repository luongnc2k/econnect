import 'package:client/core/theme/theme.dart';
import 'package:client/features/auth/view/widgets/custom_field.dart';
import 'package:client/features/schedule/view/widgets/schedule_calendar.dart';
import 'package:client/features/student/model/class_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'localized_test_utils.dart';

Widget _app(Widget child, {ThemeMode mode = ThemeMode.light}) => MaterialApp(
  locale: testLocale,
  supportedLocales: testSupportedLocales,
  localizationsDelegates: testLocalizationsDelegates,
  theme: AppTheme.lightThemeMode,
  darkTheme: AppTheme.darkThemeMode,
  themeMode: mode,
  home: Scaffold(
    body: Padding(padding: const EdgeInsets.all(16), child: child),
  ),
);

ScheduleCalendar _calendar() => ScheduleCalendar(
  classes: [
    ClassSession(
      title: 'May class',
      location: 'Room A',
      teacherName: 'Tutor A',
      timeText: '18:00',
      priceText: '50000 VND',
      startDateTime: DateTime(2026, 5, 6, 18),
    ),
  ],
  selectedDate: DateTime(2026, 5, 4),
  mode: ScheduleCalendarViewMode.week,
  onDateSelected: (_) {},
  onModeChanged: (_) {},
);

void main() {
  testWidgets('password field supports autofill and show/hide toggle', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        CustomField(
          label: 'Mật khẩu',
          hintText: 'Tối thiểu 8 ký tự',
          controller: controller,
          isObscureText: true,
          autofillHints: const [AutofillHints.password],
          textInputAction: TextInputAction.done,
        ),
      ),
    );

    TextField field() => tester.widget<TextField>(find.byType(TextField));
    expect(field().autofillHints, [AutofillHints.password]);
    expect(field().textInputAction, TextInputAction.done);
    expect(field().obscureText, isTrue);

    await tester.tap(find.byTooltip('Hiện mật khẩu'));
    await tester.pump();
    expect(field().obscureText, isFalse);
    expect(find.byTooltip('Ẩn mật khẩu'), findsOneWidget);
  });

  testWidgets('calendar days have spoken labels and no error color', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(_calendar()));

    expect(find.bySemanticsLabel(RegExp(r'^T4, 6/5, 1 lớp$')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'^T2, 4/5, không có lớp$')),
      findsOneWidget,
    );
    final cs = AppTheme.lightThemeMode.colorScheme;
    final colors = tester
        .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
        .map((c) => (c.decoration as BoxDecoration?)?.color)
        .toSet();
    expect(colors, isNot(contains(cs.error)));
    expect(colors, isNot(contains(cs.errorContainer)));
    handle.dispose();
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('calendar meets tap target and contrast guidelines ($mode)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_app(_calendar(), mode: mode));

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  }

  testWidgets('calendar does not overflow at 200% text size', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(390, 844),
          textScaler: TextScaler.linear(2),
        ),
        child: _app(_calendar()),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
