import 'dart:typed_data';

import 'package:client/core/providers/current_user_notifier.dart';
import 'package:client/core/router/app_router.dart';
import 'package:client/features/auth/model/user_model.dart';
import 'package:client/features/profile/model/payout_bank_account_verification_result.dart';
import 'package:client/features/profile/model/teacher_my_profile_model.dart';
import 'package:client/features/profile/repositories/my_profile_repository.dart';
import 'package:client/features/profile/view/widgets/teacher_bank_account_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets(
    'teacher without payout account sees setup prompt and can open bank setup',
    (tester) async {
      final fakeRepo = _FakeMyProfileRepository(
        profile: _sampleTeacherProfile(),
      );
      final router = GoRouter(
        initialLocation: AppRoutes.teacherHome,
        routes: [
          GoRoute(
            path: AppRoutes.teacherHome,
            builder: (context, state) => const TeacherBankAccountGate(
              setupPath: AppRoutes.teacherBankSetup,
              child: Scaffold(body: Center(child: Text('CREATE_CLASS'))),
            ),
          ),
          GoRoute(
            path: AppRoutes.teacherBankSetup,
            builder: (context, state) =>
                const Scaffold(body: Center(child: Text('BANK_SETUP'))),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(_sampleCurrentUser()),
            myProfileRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('CREATE_CLASS'), findsNothing);
      expect(find.byKey(TeacherBankAccountGate.setupButtonKey), findsOneWidget);

      await tester.tap(find.byKey(TeacherBankAccountGate.setupButtonKey));
      await tester.pumpAndSettle();

      expect(find.text('BANK_SETUP'), findsOneWidget);
    },
  );
}

class _FakeMyProfileRepository implements IMyProfileRepository {
  final TeacherMyProfileModel profile;

  _FakeMyProfileRepository({required this.profile});

  @override
  Future<UserModel> getMyProfile() async {
    return profile;
  }

  @override
  Future<UserModel> updateMyProfile(UserModel profile) async {
    return profile;
  }

  @override
  Future<String> uploadMyAvatar({
    required String fileName,
    required Uint8List fileBytes,
    String? filePath,
  }) async {
    return 'https://example.com/avatar.jpg';
  }

  @override
  Future<String> uploadTutorDocument({
    required String fileName,
    required Uint8List fileBytes,
    String? filePath,
  }) async {
    return 'https://example.com/doc.jpg';
  }

  @override
  Future<PayoutBankAccountVerificationResult> verifyPayoutBankAccount({
    required String bankBin,
    required String bankAccountNumber,
  }) async {
    return const PayoutBankAccountVerificationResult(
      provider: 'payos',
      isValid: true,
      message: 'payOS không trả lỗi khi kiểm tra sơ bộ tài khoản nhận tiền này',
      estimateCredit: 0,
    );
  }
}

UserModel _sampleCurrentUser() {
  return UserModel(
    id: 'teacher-1',
    email: 'teacher@example.com',
    fullName: 'Teacher Demo',
    role: 'teacher',
    isActive: true,
    token: 'token-123',
  );
}

TeacherMyProfileModel _sampleTeacherProfile() {
  return TeacherMyProfileModel(
    id: 'teacher-1',
    email: 'teacher@example.com',
    fullName: 'Teacher Demo',
    role: 'teacher',
    isActive: true,
    token: 'token-123',
  );
}
