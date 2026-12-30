import 'package:client/core/failure/failure.dart';
import 'package:client/core/theme/theme.dart';
import 'package:client/features/auth/repositories/account_recovery_repository.dart';
import 'package:client/features/auth/view/screens/forgot_password_screen.dart';
import 'package:client/features/student/model/class_session.dart';
import 'package:client/features/student/model/class_session_mapper.dart';
import 'package:client/features/student/view/widgets/class_minimum_notice.dart';
import 'package:client/features/tutor/model/enrolled_student.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

import 'localized_test_utils.dart';

Map<String, dynamic> _classMap({
  int current = 1,
  int min = 3,
  String? teacherPhone,
}) => {
  'id': 'class-1',
  'class_code': 'CLS-270103-ABCD',
  'title': 'IELTS Speaking',
  'level': 'beginner',
  'location_name': 'Cafe A',
  'start_time': '2027-01-03T11:00:00Z',
  'end_time': '2027-01-03T12:00:00Z',
  'underfilled_cancel_at': '2027-01-03T07:00:00Z',
  'min_participants': min,
  'max_participants': 5,
  'current_participants': current,
  'tutor_confirmation_status': 'waiting_minimum',
  'price': '500000',
  'status': 'scheduled',
  'topic': 'Speaking',
  'teacher_phone': teacherPhone,
  'teacher': {'id': 't-1', 'full_name': 'Minh Thu'},
};

Widget _app(Widget child, {List overrides = const []}) => ProviderScope(
  overrides: [...overrides],
  child: MaterialApp(
    locale: testLocale,
    supportedLocales: testSupportedLocales,
    localizationsDelegates: testLocalizationsDelegates,
    theme: AppTheme.lightThemeMode,
    home: Scaffold(body: child),
  ),
);

class _FakeRecoveryRepository extends AccountRecoveryRepository {
  final calls = <String>[];

  @override
  Future<Either<AppFailure, String>> requestPasswordReset(String email) async {
    calls.add('request:$email');
    return const Right('Đã gửi mã');
  }

  @override
  Future<Either<AppFailure, String>> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    calls.add('confirm:$email:$code');
    return Left(AppFailure('Mã không đúng hoặc đã hết hạn', 400));
  }
}

void main() {
  test('mapper reads minimum, cancel deadline and tutor phone', () {
    final session = ClassSessionMapper.fromMap(
      _classMap(teacherPhone: '0901111222'),
    );
    expect(session.minParticipants, 3);
    expect(session.studentsNeededForMinimum, 2);
    // 07:00Z = 14:00 gio Viet Nam
    expect(session.underfilledCancelAt, DateTime(2027, 1, 3, 14));
    expect(session.teacherPhone, '0901111222');
    expect(session.tutorConfirmationStatus, 'waiting_minimum');
    expect(ClassSessionMapper.fromMap(_classMap()).teacherPhone, isNull);
  });

  testWidgets('minimum notice explains the auto-cancel rule', (tester) async {
    final ClassSession session = ClassSessionMapper.fromMap(_classMap());
    await tester.pumpWidget(_app(ClassMinimumNotice(session: session)));
    expect(
      find.textContaining('Lớp cần tối thiểu 3 học viên (còn thiếu 2)'),
      findsOneWidget,
    );
    expect(find.textContaining('14:00 03/01'), findsOneWidget);
    expect(find.textContaining('hoàn 100%'), findsOneWidget);

    final reached = ClassSessionMapper.fromMap(_classMap(current: 3));
    await tester.pumpWidget(_app(ClassMinimumNotice(session: reached)));
    expect(
      find.textContaining('Lớp đã đủ tối thiểu 3 học viên'),
      findsOneWidget,
    );
  });

  test('enrolled student phone is optional', () {
    final withPhone = EnrolledStudent.fromMap({
      'id': 's-1',
      'full_name': 'Lan',
      'status': 'confirmed',
      'booked_at': '2027-01-01T00:00:00Z',
      'phone': '0903333444',
    });
    final without = EnrolledStudent.fromMap({
      'id': 's-2',
      'full_name': 'Nam',
      'status': 'confirmed',
      'booked_at': '2027-01-01T00:00:00Z',
      'phone': ' ',
    });
    expect(withPhone.phone, '0903333444');
    expect(without.phone, isNull);
  });

  testWidgets('forgot password sends a code then shows the server error', (
    tester,
  ) async {
    final repo = _FakeRecoveryRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [accountRecoveryRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          locale: testLocale,
          supportedLocales: testSupportedLocales,
          localizationsDelegates: testLocalizationsDelegates,
          theme: AppTheme.lightThemeMode,
          home: const ForgotPasswordScreen(initialEmail: 'lan@example.com'),
        ),
      ),
    );

    await tester.tap(find.byKey(forgotPasswordSendKey));
    await tester.pumpAndSettle();
    expect(repo.calls, ['request:lan@example.com']);
    expect(find.byKey(forgotPasswordCodeKey), findsOneWidget);

    await tester.enterText(find.byKey(forgotPasswordCodeKey), '123456');
    await tester.enterText(find.byKey(forgotPasswordNewKey), 'matkhaumoi123');
    await tester.tap(find.byKey(forgotPasswordConfirmKey));
    await tester.pumpAndSettle();
    expect(repo.calls.last, 'confirm:lan@example.com:123456');
    expect(find.text('Mã không đúng hoặc đã hết hạn'), findsOneWidget);
  });
}
