import 'package:client/core/failure/failure.dart';
import 'package:client/core/providers/current_user_notifier.dart';
import 'package:client/core/router/app_router.dart';
import 'package:client/core/theme/theme.dart';
import 'package:client/features/admin/model/admin_models.dart';
import 'package:client/features/admin/repositories/admin_repository.dart';
import 'package:client/features/admin/view/screens/admin_home_screen.dart';
import 'package:client/features/auth/model/user_model.dart';
import 'package:client/features/profile/repositories/account_repository.dart';
import 'package:client/features/profile/view/widgets/account_settings_section.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

import 'localized_test_utils.dart';

class _FakeAdminRepository extends AdminRepository {
  _FakeAdminRepository(Ref ref) : super(ref, Dio());

  List<AdminComplaint> complaints = [
    AdminComplaint(
      bookingId: 'booking-1',
      classId: 'class-1',
      classCode: 'CLS-270103-ABCD',
      classTitle: 'IELTS Speaking',
      studentName: 'Học viên A',
      tuitionAmount: 100000,
      status: 'open',
      reason: 'Gia sư đến muộn 40 phút',
      openedAt: DateTime.utc(2027, 1, 3, 12),
      classEndTime: DateTime.utc(2027, 1, 3, 11),
    ),
  ];
  final resolved = <(String, bool, String?)>[];

  @override
  Future<Either<AppFailure, List<AdminComplaint>>> getComplaints({
    String status = 'open',
  }) async => Right(complaints.where((c) => c.status == status).toList());

  @override
  Future<Either<AppFailure, Unit>> resolveComplaint({
    required String bookingId,
    required bool isValid,
    String? note,
  }) async {
    resolved.add((bookingId, isValid, note));
    complaints = [];
    return const Right(unit);
  }

  @override
  Future<Either<AppFailure, List<AdminPaymentIssue>>>
  getPaymentIssues() async => const Right([]);
}

class _FakeAccountRepository extends AccountRepository {
  _FakeAccountRepository() : super(Dio());

  int calls = 0;

  @override
  Future<Either<AppFailure, Unit>> deleteMyAccount(String token) async {
    calls += 1;
    return Left(AppFailure('Bạn còn lớp đã đăng ký chưa hoàn tất', 400));
  }
}

Widget _app(Widget child, List overrides) => ProviderScope(
  overrides: [...overrides],
  child: MaterialApp(
    locale: testLocale,
    supportedLocales: testSupportedLocales,
    localizationsDelegates: testLocalizationsDelegates,
    theme: AppTheme.lightThemeMode,
    home: child,
  ),
);

void main() {
  test('admin lands on the admin area', () {
    expect(AppRoutes.homeForRole('admin'), AppRoutes.adminHome);
    expect(AppRoutes.homeForRole('teacher'), AppRoutes.teacherHome);
    expect(AppRoutes.homeForRole('student'), AppRoutes.studentHome);
  });

  testWidgets('admin rejects a complaint only with a reason', (tester) async {
    late _FakeAdminRepository repo;
    await tester.pumpWidget(
      _app(const AdminHomeScreen(), [
        adminRepositoryProvider.overrideWith(
          (ref) => repo = _FakeAdminRepository(ref),
        ),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.text('IELTS Speaking'), findsOneWidget);
    expect(find.text('Gia sư đến muộn 40 phút'), findsOneWidget);

    await tester.tap(find.byKey(adminComplaintRejectKey));
    await tester.pumpAndSettle();
    FilledButton confirm() =>
        tester.widget<FilledButton>(find.byKey(adminResolveConfirmKey));
    expect(confirm().onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Gia sư có mặt đúng giờ');
    await tester.pump();
    await tester.tap(find.byKey(adminResolveConfirmKey));
    await tester.pumpAndSettle();

    expect(repo.resolved.single, (
      'booking-1',
      false,
      'Gia sư có mặt đúng giờ',
    ));
    expect(find.text('IELTS Speaking'), findsNothing);
  });

  testWidgets(
    'account deletion needs the confirm word and shows server reason',
    (tester) async {
      final repo = _FakeAccountRepository();
      await tester.pumpWidget(
        _app(const Scaffold(body: AccountSettingsSection()), [
          accountRepositoryProvider.overrideWithValue(repo),
          currentUserProvider.overrideWithValue(
            UserModel(
              id: 'user-1',
              email: 'demo@example.com',
              fullName: 'Demo User',
              role: 'student',
              isActive: true,
              token: 'token-123',
            ),
          ),
        ]),
      );

      await tester.tap(find.byKey(deleteAccountButtonKey));
      await tester.pumpAndSettle();
      FilledButton confirm() =>
          tester.widget<FilledButton>(find.byKey(deleteAccountConfirmKey));
      expect(confirm().onPressed, isNull);
      await tester.enterText(find.byKey(deleteAccountConfirmFieldKey), 'xoa');
      await tester.pump();
      expect(confirm().onPressed, isNotNull);
      await tester.tap(find.byKey(deleteAccountConfirmKey));
      await tester.pumpAndSettle();

      expect(repo.calls, 1);
      expect(find.text('Bạn còn lớp đã đăng ký chưa hoàn tất'), findsOneWidget);
    },
  );
}
