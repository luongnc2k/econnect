import 'dart:async';
import 'dart:convert';

import 'package:client/core/constants/server_constant.dart';
import 'package:client/core/failure/failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';
import 'package:http/http.dart' as http;

/// Ma 6 so qua email: dat lai mat khau va xac minh email. Tra ve thong bao cua server.
class AccountRecoveryRepository {
  static const _requestTimeout = Duration(seconds: 20);

  Future<Either<AppFailure, String>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await http
          .post(
            Uri.parse('${ServerConstant.serverURL}$path'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(_requestTimeout);
      final decoded = response.body.trim().isEmpty
          ? const <String, dynamic>{}
          : jsonDecode(response.body);
      final map = decoded is Map<String, dynamic>
          ? decoded
          : const <String, dynamic>{};
      if (response.statusCode != 200) {
        final detail = map['detail'];
        return Left(
          AppFailure(
            detail is String ? detail : 'Có lỗi xảy ra, vui lòng thử lại',
            response.statusCode,
          ),
        );
      }
      return Right(map['message']?.toString() ?? '');
    } on TimeoutException {
      return Left(
        AppFailure(ServerConstant.connectionHelpText(action: 'gửi yêu cầu')),
      );
    } catch (e) {
      return Left(AppFailure('Không gửi được yêu cầu. $e'));
    }
  }

  Future<Either<AppFailure, String>> requestPasswordReset(String email) =>
      _post('/auth/password-reset/request', {'email': email});

  Future<Either<AppFailure, String>> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) => _post('/auth/password-reset/confirm', {
    'email': email,
    'code': code,
    'new_password': newPassword,
  });

  Future<Either<AppFailure, String>> requestEmailVerification(String email) =>
      _post('/auth/email-verification/request', {'email': email});

  Future<Either<AppFailure, String>> confirmEmailVerification({
    required String email,
    required String code,
  }) =>
      _post('/auth/email-verification/confirm', {'email': email, 'code': code});
}

final accountRecoveryRepositoryProvider = Provider<AccountRecoveryRepository>(
  (ref) => AccountRecoveryRepository(),
);
