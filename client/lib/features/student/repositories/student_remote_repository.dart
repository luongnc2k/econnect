import 'dart:convert';

import 'package:client/core/constants/server_constant.dart';
import 'package:client/core/failure/failure.dart';
import 'package:client/features/student/model/class_browse_query.dart';
import 'package:client/features/student/model/class_session.dart';
import 'package:client/features/student/model/class_session_mapper.dart';
import 'package:client/features/student/model/student_class_booking_status.dart';
import 'package:client/features/student/model/student_complaint_status.dart';
import 'package:client/features/student/model/teacher_preview.dart';
import 'package:client/features/student/model/student_tutor_review_status.dart';
import 'package:fpdart/fpdart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

final studentRemoteRepositoryProvider = Provider<StudentRemoteRepository>(
  (_) => StudentRemoteRepository(),
);

class StudentRemoteRepository {
  Future<Either<AppFailure, List<ClassSession>>> getRegisteredClasses(
    String token, {
    bool past = false,
  }) async {
    try {
      final uri = Uri.parse(
        '${ServerConstant.serverURL}/classes/registered',
      ).replace(queryParameters: past ? {'past': 'true'} : null);

      final response = await http.get(uri, headers: {'x-auth-token': token});

      if (response.statusCode != 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        return Left(
          AppFailure(
            body['detail'] ?? 'Không tải được lịch học',
            response.statusCode,
          ),
        );
      }

      final list = jsonDecode(response.body) as List<dynamic>;
      final classes = list
          .map((e) => ClassSessionMapper.fromMap(e as Map<String, dynamic>))
          .toList();

      return Right(classes);
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }

  Future<Either<AppFailure, List<ClassSession>>> getUpcomingClasses(
    String token, {
    String? topic,
    String? query,
    ClassBrowseQuery? filters,
    int limit = 20,
    int offset = 0,
  }) async {
    try {
      final queryParameters = <String, String>{
        ...?filters?.toQueryParameters(),
        'limit': '$limit',
        'offset': '$offset',
      };
      if (topic != null && topic.isNotEmpty) {
        queryParameters['topic'] = topic;
      }
      if (query != null && query.trim().isNotEmpty) {
        queryParameters['q'] = query.trim();
      }

      final uri = Uri.parse(
        '${ServerConstant.serverURL}/classes/upcoming',
      ).replace(queryParameters: queryParameters);

      final response = await http.get(uri, headers: {'x-auth-token': token});

      if (response.statusCode != 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        return Left(
          AppFailure(body['detail'] ?? 'Lỗi tải dữ liệu', response.statusCode),
        );
      }

      final list = jsonDecode(response.body) as List<dynamic>;
      final classes = list
          .map((e) => ClassSessionMapper.fromMap(e as Map<String, dynamic>))
          .toList();

      return Right(classes);
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }

  Future<Either<AppFailure, ClassSession>> getClassByCode(
    String token,
    String classCode, {
    bool includePast = false,
  }) async {
    try {
      final normalizedCode = classCode.trim().toUpperCase();
      final uri = Uri.parse(
        '${ServerConstant.serverURL}/classes/by-code/$normalizedCode',
      ).replace(queryParameters: includePast ? {'include_past': 'true'} : null);

      final response = await http.get(uri, headers: {'x-auth-token': token});

      if (response.statusCode != 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        return Left(
          AppFailure(
            body['detail'] ?? 'Không tìm thấy lớp học',
            response.statusCode,
          ),
        );
      }

      final map = jsonDecode(response.body) as Map<String, dynamic>;
      return Right(ClassSessionMapper.fromMap(map));
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }

  Future<Either<AppFailure, StudentClassBookingStatus>> getMyBookingStatus({
    required String token,
    required String classId,
  }) async {
    try {
      final uri = Uri.parse(
        '${ServerConstant.serverURL}/classes/$classId/my-booking-status',
      );

      final response = await http.get(uri, headers: {'x-auth-token': token});

      if (response.statusCode != 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        return Left(
          AppFailure(
            body['detail'] ?? 'Không tải được trạng thái đăng ký',
            response.statusCode,
          ),
        );
      }

      final map = jsonDecode(response.body) as Map<String, dynamic>;
      return Right(StudentClassBookingStatus.fromMap(map));
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }

  Future<Either<AppFailure, StudentTutorReviewStatus>> getMyTutorReview({
    required String token,
    required String classId,
  }) async {
    try {
      final uri = Uri.parse(
        '${ServerConstant.serverURL}/classes/$classId/my-tutor-review',
      );

      final response = await http.get(uri, headers: {'x-auth-token': token});

      if (response.statusCode != 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        return Left(
          AppFailure(
            body['detail'] ?? 'Không tải được trạng thái đánh giá buổi học',
            response.statusCode,
          ),
        );
      }

      final map = jsonDecode(response.body) as Map<String, dynamic>;
      return Right(StudentTutorReviewStatus.fromMap(map));
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }

  Future<Either<AppFailure, StudentTutorReviewStatus>> submitTutorReview({
    required String token,
    required String classId,
    required int rating,
    String? comment,
  }) async {
    try {
      final uri = Uri.parse(
        '${ServerConstant.serverURL}/classes/$classId/my-tutor-review',
      );

      final response = await http.put(
        uri,
        headers: {'x-auth-token': token, 'Content-Type': 'application/json'},
        body: jsonEncode({'rating': rating, 'comment': comment}),
      );

      if (response.statusCode != 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        return Left(
          AppFailure(
            body['detail'] ?? 'Không gửi được đánh giá buổi học',
            response.statusCode,
          ),
        );
      }

      final map = jsonDecode(response.body) as Map<String, dynamic>;
      return Right(StudentTutorReviewStatus.fromMap(map));
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }

  Future<Either<AppFailure, List<TeacherPreview>>> getFeaturedTeachers(
    String token, {
    int limit = 5,
  }) async {
    try {
      final uri = Uri.parse(
        '${ServerConstant.serverURL}/profile/featured-teachers',
      ).replace(queryParameters: {'limit': '$limit'});

      final response = await http.get(uri, headers: {'x-auth-token': token});

      if (response.statusCode != 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        return Left(
          AppFailure(
            body['detail'] ?? 'Không tải được danh sách giảng viên nổi bật',
            response.statusCode,
          ),
        );
      }

      final list = jsonDecode(response.body) as List<dynamic>;
      final teachers = list
          .asMap()
          .entries
          .map(
            (entry) => TeacherPreview.fromFeaturedTeacherMap(
              entry.value as Map<String, dynamic>,
              badgeText: 'TOP ${entry.key + 1}',
            ),
          )
          .toList();

      return Right(teachers);
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }

  Future<Either<AppFailure, ClassFilterOptions>> getFilterOptions(
    String token,
  ) async {
    try {
      final uri = Uri.parse(
        '${ServerConstant.serverURL}/classes/filter-options',
      );
      final response = await http.get(uri, headers: {'x-auth-token': token});
      if (response.statusCode != 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        return Left(
          AppFailure(body['detail'] ?? 'Lỗi tải bộ lọc', response.statusCode),
        );
      }
      return Right(
        ClassFilterOptions.fromMap(
          jsonDecode(response.body) as Map<String, dynamic>,
        ),
      );
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }

  /// Bat/tat "Bao toi khi co cho". Tra ve (dang cho, so nguoi dang cho).
  Future<Either<AppFailure, ({bool inWaitlist, int count})>> setWaitlist(
    String token, {
    required String classId,
    required bool join,
  }) async {
    try {
      final uri = Uri.parse(
        '${ServerConstant.serverURL}/classes/$classId/waitlist',
      );
      final headers = {'x-auth-token': token};
      final response = join
          ? await http.post(uri, headers: headers)
          : await http.delete(uri, headers: headers);
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200 && response.statusCode != 201) {
        return Left(
          AppFailure(
            body['detail']?.toString() ?? 'Không cập nhật được danh sách chờ',
            response.statusCode,
          ),
        );
      }
      return Right((
        inWaitlist: body['in_waitlist'] == true,
        count: (body['waitlist_count'] as num?)?.toInt() ?? 0,
      ));
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }

  /// Hoc vien tu huy dang ky (truoc gio hoc it nhat 12 gio), hoan 100% hoc phi.
  Future<Either<AppFailure, StudentClassBookingStatus>> cancelBooking({
    required String token,
    required String bookingId,
  }) async {
    try {
      final uri = Uri.parse(
        '${ServerConstant.serverURL}/payments/bookings/$bookingId/cancel',
      );
      final response = await http.post(uri, headers: {'x-auth-token': token});
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final detail = decoded is Map ? decoded['detail'] : null;
        return Left(
          AppFailure(
            detail is String ? detail : 'Không hủy được đăng ký',
            response.statusCode,
          ),
        );
      }
      return Right(
        StudentClassBookingStatus.fromMap(decoded as Map<String, dynamic>),
      );
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }

  /// Thong tin moi nhat cua mot lop theo id (moi vai tro).
  Future<Either<AppFailure, ClassSession>> getClassById(
    String token,
    String classId,
  ) async {
    try {
      final uri = Uri.parse(
        '${ServerConstant.serverURL}/classes/$classId/view',
      );
      final response = await http.get(uri, headers: {'x-auth-token': token});
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final detail = decoded is Map ? decoded['detail'] : null;
        return Left(
          AppFailure(
            detail is String ? detail : 'Không tìm thấy lớp học',
            response.statusCode,
          ),
        );
      }
      return Right(ClassSessionMapper.fromMap(decoded as Map<String, dynamic>));
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }

  Future<Either<AppFailure, StudentComplaintStatus>> getMyComplaint({
    required String token,
    required String classId,
  }) async {
    try {
      final uri = Uri.parse(
        '${ServerConstant.serverURL}/payments/classes/$classId/my-complaint',
      );
      final response = await http.get(uri, headers: {'x-auth-token': token});
      return _complaintResult(response, 'Không tải được trạng thái khiếu nại');
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }

  Future<Either<AppFailure, StudentComplaintStatus>> submitComplaint({
    required String token,
    required String bookingId,
    required String reason,
  }) async {
    try {
      final uri = Uri.parse(
        '${ServerConstant.serverURL}/payments/bookings/$bookingId/complaints',
      );
      final response = await http.post(
        uri,
        headers: {'x-auth-token': token, 'Content-Type': 'application/json'},
        body: jsonEncode({'reason': reason}),
      );
      return _complaintResult(response, 'Không gửi được khiếu nại');
    } catch (e) {
      return Left(AppFailure(e.toString()));
    }
  }

  Either<AppFailure, StudentComplaintStatus> _complaintResult(
    http.Response response,
    String fallbackMessage,
  ) {
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      final detail = decoded is Map ? decoded['detail'] : null;
      // 422 tra ve danh sach loi validate, khong phai chuoi.
      return Left(
        AppFailure(
          detail is String ? detail : fallbackMessage,
          response.statusCode,
        ),
      );
    }
    return Right(
      StudentComplaintStatus.fromMap(Map<String, dynamic>.from(decoded as Map)),
    );
  }
}
