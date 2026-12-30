import 'package:client/core/failure/failure.dart';
import 'package:client/core/network/dio_provider.dart';
import 'package:client/core/providers/current_user_notifier.dart';
import 'package:client/features/admin/model/admin_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';

/// API danh cho admin: khieu nai va lenh chi tra/hoan tien that bai.
class AdminRepository {
  final Ref ref;
  final Dio dio;

  AdminRepository(this.ref, this.dio);

  Options get _auth => Options(
    headers: {'x-auth-token': ref.read(currentUserProvider)?.token ?? ''},
  );

  Future<Either<AppFailure, T>> _call<T>(
    Future<Response<dynamic>> Function() request,
    T Function(dynamic data) parse,
    String fallback,
  ) async {
    try {
      final response = await request();
      return Right(parse(response.data));
    } on DioException catch (e) {
      final data = e.response?.data;
      final detail = data is Map ? data['detail'] : null;
      return Left(
        AppFailure(
          detail is String ? detail : fallback,
          e.response?.statusCode,
        ),
      );
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }

  Future<Either<AppFailure, List<AdminComplaint>>> getComplaints({
    String status = 'open',
  }) => _call(
    () => dio.get(
      '/payments/admin/complaints',
      queryParameters: {'status': status, 'limit': 200},
      options: _auth,
    ),
    (data) => (data as List)
        .map((e) => AdminComplaint.fromMap(e as Map<String, dynamic>))
        .toList(),
    'Không tải được danh sách khiếu nại',
  );

  Future<Either<AppFailure, Unit>> resolveComplaint({
    required String bookingId,
    required bool isValid,
    String? note,
  }) => _call(
    () => dio.post(
      '/payments/complaints/resolve',
      data: {'booking_id': bookingId, 'is_valid': isValid, 'note': note},
      options: _auth,
    ),
    (_) => unit,
    'Không xử lý được khiếu nại',
  );

  Future<Either<AppFailure, List<AdminPaymentIssue>>> getPaymentIssues() =>
      _call(
        () => dio.get('/payments/admin/payment-issues', options: _auth),
        (data) => (data as List)
            .map((e) => AdminPaymentIssue.fromMap(e as Map<String, dynamic>))
            .toList(),
        'Không tải được danh sách chi trả lỗi',
      );

  /// Thu lai lenh that bai; tra ve thong bao cua server.
  Future<Either<AppFailure, String>> retry(AdminPaymentIssue issue) {
    final path = switch (issue.kind) {
      AdminPaymentIssue.studentRefund =>
        '/payments/bookings/${issue.bookingId}/retry-refund',
      AdminPaymentIssue.creationFeeRefund =>
        '/payments/classes/${issue.classId}/retry-creation-fee-refund',
      _ => '/payments/classes/${issue.classId}/retry-payout',
    };
    return _call(
      () => dio.post(path, options: _auth),
      (data) => data is Map && data['message'] is String
          ? data['message'] as String
          : 'Đã gửi lại lệnh',
      'Không thử lại được',
    );
  }
}

final adminRepositoryProvider = Provider<AdminRepository>(
  (ref) => AdminRepository(ref, ref.watch(dioProvider)),
);
