import 'package:client/core/failure/failure.dart';
import 'package:client/core/network/dio_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';

/// Xoa tai khoan (`DELETE /profile/me`). Server an danh thong tin ca nhan va
/// giu lich su giao dich; tu choi khi con lop/hoc phi dang xu ly.
class AccountRepository {
  final Dio dio;

  AccountRepository(this.dio);

  Future<Either<AppFailure, Unit>> deleteMyAccount(String token) async {
    try {
      await dio.delete(
        '/profile/me',
        options: Options(headers: {'x-auth-token': token}),
      );
      return const Right(unit);
    } on DioException catch (e) {
      final data = e.response?.data;
      final detail = data is Map ? data['detail'] : null;
      return Left(
        AppFailure(
          detail is String ? detail : 'Không xóa được tài khoản, thử lại sau.',
          e.response?.statusCode,
        ),
      );
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }
}

final accountRepositoryProvider = Provider<AccountRepository>(
  (ref) => AccountRepository(ref.watch(dioProvider)),
);
