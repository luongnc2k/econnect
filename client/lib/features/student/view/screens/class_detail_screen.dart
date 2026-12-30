import 'dart:async';

import 'package:client/core/failure/failure.dart';
import 'package:client/core/localization/app_language.dart';
import 'package:client/core/providers/current_user_notifier.dart';
import 'package:client/core/router/app_router.dart';
import 'package:client/core/theme/app_pallete.dart';
import 'package:client/core/utils.dart';
import 'package:client/core/widgets/learning_material_card.dart';
import 'package:client/core/widgets/app_tag_chip.dart';
import 'package:client/core/widgets/status_badge.dart';
import 'package:client/features/payments/model/payment_transaction_status.dart';
import 'package:client/features/payments/repositories/payments_remote_repository.dart';
import 'package:client/features/profile/model/student_my_profile_model.dart';
import 'package:client/features/profile/viewmodel/my_profile_viewmodel.dart';
import 'package:client/features/search/view/screens/class_search_screen.dart';
import 'package:client/features/student/model/class_browse_query.dart';
import 'package:client/features/student/model/class_session.dart';
import 'package:client/features/student/model/class_session_mapper.dart';
import 'package:client/features/student/model/student_class_booking_status.dart';
import 'package:client/features/student/model/student_complaint_status.dart';
import 'package:client/features/student/model/student_tutor_review_status.dart';
import 'package:client/features/student/repositories/student_remote_repository.dart';
import 'package:client/features/student/view/widgets/class_complaint_card.dart';
import 'package:client/features/student/view/widgets/class_detail_enrolled_avatars.dart';
import 'package:client/features/student/view/widgets/class_detail_info_grid.dart';
import 'package:client/features/student/view/widgets/class_minimum_notice.dart';
import 'package:client/features/student/view/widgets/class_detail_teacher_card.dart';
import 'package:client/features/student/view/widgets/class_list_items.dart';
import 'package:client/features/student/viewmodel/class_data_version.dart';
import 'package:fpdart/fpdart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

class ClassDetailScreen extends ConsumerStatefulWidget {
  final ClassSession session;

  const ClassDetailScreen({super.key, required this.session});

  @override
  ConsumerState<ClassDetailScreen> createState() => _ClassDetailScreenState();
}

class _ClassDetailScreenState extends ConsumerState<ClassDetailScreen>
    with WidgetsBindingObserver {
  static const int _maxPollAttempts = 60;
  static const int _maxConsecutivePollErrors = 3;
  static const String _fallbackHotline = '0335837165';

  bool _submitting = false;
  bool _polling = false;
  PaymentTransactionStatus? _transaction;
  StudentClassBookingStatus? _bookingStatus;
  StudentTutorReviewStatus? _reviewStatus;
  StudentComplaintStatus? _complaintStatus;
  bool _submittingComplaint = false;
  Timer? _pollTimer;
  int _pollAttempts = 0;
  int _consecutivePollErrors = 0;
  bool _loadingBookingStatus = false;
  bool _loadingReviewStatus = false;
  bool _savingReview = false;
  bool _checkingBankSetup = false;
  bool _pollRequestInFlight = false;
  bool _awaitingExternalPaymentReturn = false;
  bool _paymentAppWasBackgrounded = false;
  bool _resumeStatusCheckInFlight = false;
  int _selectedReviewRating = 0;
  bool? _inWaitlist;
  int? _waitlistCount;
  bool _togglingWaitlist = false;
  bool _cancellingBooking = false;
  ClassSession? _latestSession;
  final _reviewCommentController = TextEditingController();

  ClassSession get _session => _latestSession ?? widget.session;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadLatestSession());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_loadStudentBankSetupStatus());
      }
    });
    _loadBookingStatus();
    _loadTutorReviewStatus();
    _loadComplaintStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _pollTimer = null;
    _reviewCommentController.dispose();
    super.dispose();
  }

  Future<void> _loadLatestSession() async {
    final user = ref.read(currentUserProvider);
    final classId = widget.session.id?.trim();
    final classCode = widget.session.classCode?.trim();
    if (user == null) {
      return;
    }
    final repository = ref.read(studentRemoteRepositoryProvider);
    // Tai theo id (duy nhat); ma lop chi dung cho du lieu cu khong co id.
    final Either<AppFailure, ClassSession> result;
    if (classId != null && classId.isNotEmpty) {
      result = await repository.getClassById(user.token, classId);
    } else if (classCode != null && classCode.isNotEmpty) {
      result = await repository.getClassByCode(
        user.token,
        classCode,
        includePast: true,
      );
    } else {
      return;
    }
    if (!mounted) {
      return;
    }

    if (result case Right(value: final latest)) {
      setState(
        () => _latestSession = latest.withLearningMaterialFallback(_session),
      );
    }
  }

  Future<void> _loadStudentBankSetupStatus() async {
    final user = ref.read(currentUserProvider);
    if (user?.role != 'student') {
      return;
    }

    final state = ref.read(myProfileViewModelProvider);
    final profile = state.profile;
    final hasCurrentProfile = profile != null && profile.id == user!.id;
    if (hasCurrentProfile || state.isLoading) {
      return;
    }

    await ref.read(myProfileViewModelProvider.notifier).fetchMyProfile();
  }

  Future<bool> _ensureStudentBankAccountReady() async {
    final user = ref.read(currentUserProvider);
    if (user?.role != 'student') {
      return true;
    }

    var profile = ref.read(myProfileViewModelProvider).profile;
    if (profile == null || profile.id != user!.id) {
      setState(() => _checkingBankSetup = true);
      await ref.read(myProfileViewModelProvider.notifier).fetchMyProfile();
      if (!mounted) {
        return false;
      }
      setState(() => _checkingBankSetup = false);
      profile = ref.read(myProfileViewModelProvider).profile;
    }

    if (profile is StudentMyProfileModel && profile.hasBankAccount) {
      return true;
    }

    final strings = ref.read(appStringsProvider);
    _showMessage(
      strings.text(
        en: 'Please add a bank account before registering for this class.',
        vi: 'Vui lòng bổ sung tài khoản ngân hàng trước khi đăng ký lớp.',
      ),
    );
    if (mounted) {
      context.push(AppRoutes.studentBankSetup);
    }
    return false;
  }

  void _openStudentBankSetup() {
    context.push(AppRoutes.studentBankSetup);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_awaitingExternalPaymentReturn) {
      return;
    }

    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
        _paymentAppWasBackgrounded = true;
        break;
      case AppLifecycleState.resumed:
        if (_paymentAppWasBackgrounded && !_resumeStatusCheckInFlight) {
          _paymentAppWasBackgrounded = false;
          unawaited(_handleExternalPaymentReturn());
        }
        break;
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        break;
    }
  }

  Future<void> _loadBookingStatus() async {
    final user = ref.read(currentUserProvider);
    final classId = _session.id;
    if (user == null || classId == null || classId.isEmpty) {
      return;
    }

    setState(() => _loadingBookingStatus = true);
    final result = await ref
        .read(studentRemoteRepositoryProvider)
        .getMyBookingStatus(token: user.token, classId: classId);

    if (!mounted) {
      return;
    }

    setState(() {
      _loadingBookingStatus = false;
      if (result is Right<AppFailure, StudentClassBookingStatus>) {
        _bookingStatus = result.value;
      }
    });
  }

  Future<void> _startPayment() async {
    if (_submitting || _polling || _checkingBankSetup) {
      return;
    }
    final user = ref.read(currentUserProvider);
    final classId = _session.id;
    if (user == null || classId == null || classId.isEmpty) {
      final strings = ref.read(appStringsProvider);
      _showMessage(
        strings.text(
          en: 'Could not find class information for payment.',
          vi: 'Không tìm thấy thông tin lớp học để thanh toán.',
        ),
      );
      return;
    }

    if (!await _ensureStudentBankAccountReady()) {
      return;
    }

    setState(() => _submitting = true);
    final result = await ref
        .read(paymentsRemoteRepositoryProvider)
        .createJoinPayment(token: user.token, classId: classId);

    if (!mounted) return;
    setState(() => _submitting = false);

    PaymentTransactionStatus? payment;
    if (result is Left<AppFailure, PaymentTransactionStatus>) {
      _showMessage(result.value.message);
    } else if (result is Right<AppFailure, PaymentTransactionStatus>) {
      payment = result.value;
    }
    if (payment == null || !mounted) {
      return;
    }

    setState(() => _transaction = payment);
    final redirectUrl = payment.redirectUrl;
    if (redirectUrl == null || redirectUrl.isEmpty) {
      final strings = ref.read(appStringsProvider);
      _showMessage(
        strings.text(
          en: 'The system did not return a payment URL.',
          vi: 'Không nhận được URL thanh toán từ hệ thống.',
        ),
      );
      return;
    }

    await _launchPaymentWindow(
      redirectUrl: redirectUrl,
      transactionRef: payment.transactionRef,
    );
  }

  Future<void> _launchPaymentWindow({
    required String redirectUrl,
    required String transactionRef,
  }) async {
    _beginPolling(transactionRef);
    final launched = await launchUrl(
      Uri.parse(redirectUrl),
      mode: LaunchMode.externalApplication,
    );
    if (!mounted) {
      return;
    }

    if (!launched) {
      _stopPolling();
      _awaitingExternalPaymentReturn = false;
      final strings = ref.read(appStringsProvider);
      _showMessage(
        strings.text(
          en: 'Could not open the payment gateway. You can try reopening the transaction later.',
          vi: 'Không mở được cổng thanh toán. Bạn có thể thử mở lại giao dịch sau.',
        ),
      );
      return;
    }

    _awaitingExternalPaymentReturn = true;
    _paymentAppWasBackgrounded = false;
  }

  Future<void> _resumePendingPayment() async {
    final transaction = _transaction;
    final redirectUrl = transaction?.redirectUrl;
    if (transaction == null || redirectUrl == null || redirectUrl.isEmpty) {
      final strings = ref.read(appStringsProvider);
      _showMessage(
        strings.text(
          en: 'Could not find a payment link to reopen.',
          vi: 'Không tìm thấy link thanh toán để mở lại.',
        ),
      );
      return;
    }

    await _launchPaymentWindow(
      redirectUrl: redirectUrl,
      transactionRef: transaction.transactionRef,
    );
  }

  Future<void> _resumePendingBookingPayment() async {
    if (_submitting || _polling || _checkingBankSetup) {
      return;
    }

    final user = ref.read(currentUserProvider);
    final transactionRef = _bookingStatus?.paymentReference?.trim();
    if (user == null || transactionRef == null || transactionRef.isEmpty) {
      final strings = ref.read(appStringsProvider);
      _showMessage(
        strings.text(
          en: 'Could not find a payment link to reopen.',
          vi: 'Không tìm thấy link thanh toán để mở lại.',
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    final result = await _fetchTransactionStatus(
      token: user.token,
      transactionRef: transactionRef,
    );
    if (!mounted) {
      return;
    }
    setState(() => _submitting = false);

    if (result is Left<AppFailure, PaymentTransactionStatus>) {
      _showMessage(result.value.message);
      return;
    }

    if (result is! Right<AppFailure, PaymentTransactionStatus>) {
      return;
    }

    final status = result.value;
    final wasRegistered =
        _transaction != null && _transactionShowsRegistered(_transaction!);
    _handleTransactionStatusUpdate(status);
    if (_transactionShowsRegistered(status)) {
      if (wasRegistered) {
        unawaited(_loadBookingStatus());
        unawaited(_loadTutorReviewStatus());
        unawaited(_loadComplaintStatus());
      }
      return;
    }

    final redirectUrl = status.redirectUrl;
    if (!_transactionShowsPending(status) ||
        redirectUrl == null ||
        redirectUrl.isEmpty) {
      final strings = ref.read(appStringsProvider);
      _showMessage(
        status.message ??
            strings.text(
              en: 'Could not find a payment link to reopen.',
              vi: 'Không tìm thấy link thanh toán để mở lại.',
            ),
      );
      return;
    }

    await _launchPaymentWindow(
      redirectUrl: redirectUrl,
      transactionRef: status.transactionRef,
    );
  }

  void _beginPolling(String transactionRef) {
    _pollTimer?.cancel();
    _pollRequestInFlight = false;
    setState(() {
      _polling = true;
      _pollAttempts = 0;
      _consecutivePollErrors = 0;
    });
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (!mounted) {
        return;
      }

      if (_pollRequestInFlight) {
        return;
      }

      final user = ref.read(currentUserProvider);
      if (user == null) {
        _stopPolling();
        return;
      }

      _pollAttempts += 1;
      if (_pollAttempts > _maxPollAttempts) {
        _stopPolling();
        final strings = ref.read(appStringsProvider);
        _showMessage(
          strings.text(
            en: 'Timed out while waiting for the payment result. Please refresh the status later.',
            vi: 'Đã hết thời gian đợi kết quả thanh toán. Bạn hãy thử tải lại trạng thái sau.',
          ),
        );
        return;
      }

      _pollRequestInFlight = true;
      try {
        final result = await _fetchTransactionStatus(
          token: user.token,
          transactionRef: transactionRef,
        );
        if (!mounted) return;

        if (result is Right<AppFailure, PaymentTransactionStatus>) {
          final status = result.value;
          _handleTransactionStatusUpdate(status);
          _consecutivePollErrors = 0;
        } else if (result is Left<AppFailure, PaymentTransactionStatus>) {
          _consecutivePollErrors += 1;
          if (_consecutivePollErrors >= _maxConsecutivePollErrors) {
            _stopPolling();
            _showMessage(result.value.message);
          }
        }
      } finally {
        if (mounted) {
          _pollRequestInFlight = false;
        }
      }
    });
  }

  Future<void> _loadTutorReviewStatus() async {
    final user = ref.read(currentUserProvider);
    final classId = _session.id;
    if (user == null || classId == null || classId.isEmpty) {
      return;
    }

    setState(() => _loadingReviewStatus = true);
    final result = await ref
        .read(studentRemoteRepositoryProvider)
        .getMyTutorReview(token: user.token, classId: classId);

    if (!mounted) {
      return;
    }

    setState(() {
      _loadingReviewStatus = false;
      if (result is Right<AppFailure, StudentTutorReviewStatus>) {
        _reviewStatus = result.value;
        _selectedReviewRating = result.value.review?.rating ?? 0;
        final comment = result.value.review?.comment ?? '';
        _reviewCommentController.value = TextEditingValue(
          text: comment,
          selection: TextSelection.collapsed(offset: comment.length),
        );
      }
    });
  }

  Future<void> _loadComplaintStatus() async {
    final user = ref.read(currentUserProvider);
    final classId = _session.id;
    if (user == null ||
        user.role != 'student' ||
        classId == null ||
        classId.isEmpty) {
      return;
    }
    final result = await ref
        .read(studentRemoteRepositoryProvider)
        .getMyComplaint(token: user.token, classId: classId);
    if (!mounted) {
      return;
    }
    if (result is Right<AppFailure, StudentComplaintStatus>) {
      setState(() => _complaintStatus = result.value);
    }
  }

  Future<void> _startComplaint() async {
    final user = ref.read(currentUserProvider);
    final bookingId = _complaintStatus?.bookingId;
    if (user == null || bookingId == null || _submittingComplaint) {
      return;
    }
    final strings = ref.read(appStringsProvider);
    final reason = await showComplaintSheet(context, strings);
    if (!mounted || reason == null || reason.isEmpty) {
      return;
    }
    setState(() => _submittingComplaint = true);
    final result = await ref
        .read(studentRemoteRepositoryProvider)
        .submitComplaint(
          token: user.token,
          bookingId: bookingId,
          reason: reason,
        );
    if (!mounted) {
      return;
    }
    setState(() => _submittingComplaint = false);
    switch (result) {
      case Right(value: final status):
        setState(() => _complaintStatus = status);
        _showMessage(
          strings.text(
            en: 'Complaint sent. EConnect will notify you of the result.',
            vi: 'Đã gửi khiếu nại. EConnect sẽ báo kết quả cho bạn.',
          ),
        );
      case Left(value: final failure):
        _showMessage(failure.message);
        // Trạng thái có thể đã đổi (hết hạn, đã khiếu nại trên thiết bị khác).
        unawaited(_loadComplaintStatus());
    }
  }

  Future<void> _handleExternalPaymentReturn() async {
    final transactionRef = _transaction?.transactionRef;
    final user = ref.read(currentUserProvider);
    if (transactionRef == null || transactionRef.isEmpty || user == null) {
      _awaitingExternalPaymentReturn = false;
      return;
    }

    _resumeStatusCheckInFlight = true;
    try {
      final result = await _fetchTransactionStatus(
        token: user.token,
        transactionRef: transactionRef,
      );
      if (!mounted) {
        return;
      }

      if (result is Right<AppFailure, PaymentTransactionStatus>) {
        final status = result.value;
        _handleTransactionStatusUpdate(status);
        if (!status.isTerminal) {
          _stopPolling();
          final strings = ref.read(appStringsProvider);
          _showMessage(
            strings.text(
              en: 'You closed the payment window. The app will stop waiting; tap "Continue payment" to reopen the QR code.',
              vi: 'Bạn đã đóng cửa sổ thanh toán. App sẽ dừng chờ thanh toán; bạn có thể bấm "Tiếp tục thanh toán" để mở lại QR.',
            ),
          );
        }
      } else {
        _stopPolling();
        final strings = ref.read(appStringsProvider);
        _showMessage(
          strings.text(
            en: 'You closed the payment window. The app will stop waiting; tap "Continue payment" to reopen the QR code.',
            vi: 'Bạn đã đóng cửa sổ thanh toán. App sẽ dừng chờ thanh toán; bạn có thể bấm "Tiếp tục thanh toán" để mở lại QR.',
          ),
        );
      }
    } finally {
      if (mounted) {
        _awaitingExternalPaymentReturn = false;
        _resumeStatusCheckInFlight = false;
      }
    }
  }

  Future<Either<AppFailure, PaymentTransactionStatus>> _fetchTransactionStatus({
    required String token,
    required String transactionRef,
  }) {
    return ref
        .read(paymentsRemoteRepositoryProvider)
        .getTransactionStatus(token: token, transactionRef: transactionRef);
  }

  void _handleTransactionStatusUpdate(PaymentTransactionStatus status) {
    if (!mounted) {
      return;
    }

    final wasRegistered =
        _transaction != null && _transactionShowsRegistered(_transaction!);
    setState(() {
      _transaction = status;
    });

    if (status.isTerminal) {
      _awaitingExternalPaymentReturn = false;
      _stopPolling();
    }
    if (!wasRegistered && _transactionShowsRegistered(status)) {
      _onRegistrationConfirmed();
    }
  }

  /// Vua dang ky thanh cong: tai lai si so/trang thai cua lop va bao cac danh
  /// sach lop tai lai de hien giong man nay.
  void _onRegistrationConfirmed() {
    unawaited(_loadLatestSession());
    unawaited(_loadBookingStatus());
    unawaited(_loadTutorReviewStatus());
    unawaited(_loadComplaintStatus());
    ref.read(classDataVersionProvider.notifier).bump();
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _pollRequestInFlight = false;
    if (mounted) {
      setState(() => _polling = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  bool _transactionShowsRegistered(PaymentTransactionStatus transaction) {
    return transaction.isSuccessLike &&
        {'confirmed', 'completed'}.contains(transaction.bookingStatus);
  }

  bool _transactionShowsPending(PaymentTransactionStatus transaction) {
    return !transaction.isTerminal &&
        (transaction.bookingStatus == 'payment_pending' ||
            transaction.status == 'pending' ||
            transaction.status == 'processing');
  }

  bool get _canResumePendingTransaction {
    final transaction = _transaction;
    final redirectUrl = transaction?.redirectUrl;
    return transaction != null &&
        _transactionShowsPending(transaction) &&
        !_polling &&
        redirectUrl != null &&
        redirectUrl.isNotEmpty;
  }

  bool get _hasPendingBookingPaymentReference {
    final bookingStatus = _bookingStatus;
    final paymentReference = bookingStatus?.paymentReference?.trim();
    return bookingStatus?.hasPendingRegistration == true &&
        paymentReference != null &&
        paymentReference.isNotEmpty;
  }

  bool get _shouldHidePaymentAction {
    final transaction = _transaction;
    if (transaction != null) {
      if (_transactionShowsRegistered(transaction)) {
        return true;
      }
      if (_transactionShowsPending(transaction)) {
        return !_canResumePendingTransaction;
      }
    }

    final bookingStatus = _bookingStatus;
    if (bookingStatus == null) {
      return false;
    }
    if (bookingStatus.isRegistered) {
      return true;
    }
    if (bookingStatus.hasPendingRegistration) {
      return !_hasPendingBookingPaymentReference;
    }
    return false;
  }

  _StudentRegistrationCardData? _resolveStatusCardData() {
    final strings = ref.read(appStringsProvider);
    final transaction = _transaction;
    if (transaction != null) {
      final isRegistered = _transactionShowsRegistered(transaction);
      final isPending = _transactionShowsPending(transaction);
      final badgeLabels = <String>[
        transaction.status.toUpperCase(),
        if ((transaction.bookingStatus ?? '').isNotEmpty)
          'BOOKING ${transaction.bookingStatus!.toUpperCase()}',
        if ((transaction.escrowStatus ?? '').isNotEmpty)
          'ESCROW ${transaction.escrowStatus!.toUpperCase()}',
      ];

      return _StudentRegistrationCardData(
        title: isRegistered
            ? strings.text(
                en: 'Registration successful',
                vi: 'Đăng ký thành công',
              )
            : transaction.isRefundedBecauseClassFull
            ? strings.text(
                en: 'This class just filled up',
                vi: 'Lớp vừa đủ học viên',
              )
            : strings.text(en: 'Payment status', vi: 'Trạng thái thanh toán'),
        message: transaction.isRefundedBecauseClassFull
            ? strings.text(
                en: 'The class filled up while you were paying. Your payment is being refunded in full.',
                vi: 'Lớp đã đủ học viên trong lúc bạn thanh toán. Tiền đang được hoàn đầy đủ về tài khoản của bạn.',
              )
            : isRegistered
            ? strings.text(
                en: 'You have registered for this class successfully',
                vi: 'Bạn đã đăng ký buổi học thành công',
              )
            : transaction.message ??
                  strings.text(
                    en: 'Updating transaction result.',
                    vi: 'Đang cập nhật kết quả giao dịch.',
                  ),
        amount: transaction.amount,
        reference: transaction.transactionRef,
        badgeLabels: badgeLabels,
        kind: isRegistered
            ? _StudentRegistrationCardKind.success
            : isPending
            ? _StudentRegistrationCardKind.pending
            : transaction.status == 'failed'
            ? _StudentRegistrationCardKind.error
            : _StudentRegistrationCardKind.neutral,
      );
    }

    final bookingStatus = _bookingStatus;
    if (bookingStatus == null || !bookingStatus.hasBooking) {
      return null;
    }

    final badgeLabels = <String>[
      if ((bookingStatus.bookingStatus ?? '').isNotEmpty)
        'BOOKING ${bookingStatus.bookingStatus!.toUpperCase()}',
      if ((bookingStatus.paymentStatus ?? '').isNotEmpty)
        'PAYMENT ${bookingStatus.paymentStatus!.toUpperCase()}',
      if ((bookingStatus.escrowStatus ?? '').isNotEmpty)
        'ESCROW ${bookingStatus.escrowStatus!.toUpperCase()}',
    ];

    final isRegistered = bookingStatus.isRegistered;
    final isPending = bookingStatus.hasPendingRegistration;
    final isRefunded = bookingStatus.bookingStatus == 'refunded';
    final message = isRefunded
        ? strings.text(
            en: 'This registration was cancelled and the tuition is refunded to your bank account.',
            vi: 'Đăng ký này đã hủy, học phí được hoàn về tài khoản ngân hàng của bạn.',
          )
        : isRegistered
        ? strings.text(
            en: 'You have registered for this class successfully',
            vi: 'Bạn đã đăng ký buổi học thành công',
          )
        : isPending
        ? strings.text(
            en: 'You have a pending registration transaction for this class. Please wait for the system to update the status.',
            vi: 'Bạn đang có giao dịch đăng ký cho buổi học này. Vui lòng chờ hệ thống cập nhật trạng thái.',
          )
        : strings.text(
            en: 'The system recorded your previous transaction for this class.',
            vi: 'Hệ thống đã ghi nhận giao dịch trước đó của bạn cho buổi học này.',
          );

    return _StudentRegistrationCardData(
      title: isRegistered
          ? strings.text(
              en: 'Registration successful',
              vi: 'Đăng ký thành công',
            )
          : strings.text(en: 'Registration status', vi: 'Trạng thái đăng ký'),
      message: message,
      amount: bookingStatus.tuitionAmount,
      reference: bookingStatus.paymentReference,
      badgeLabels: badgeLabels,
      kind: isRegistered
          ? _StudentRegistrationCardKind.success
          : isPending
          ? _StudentRegistrationCardKind.pending
          : _StudentRegistrationCardKind.neutral,
    );
  }

  int get _reviewCommentWordCount => _countWords(_reviewCommentController.text);

  String get _reviewHotline {
    final hotline = _reviewStatus?.hotline.trim() ?? '';
    return hotline.isEmpty ? _fallbackHotline : hotline;
  }

  String? get _reviewValidationMessage {
    if ((_reviewStatus?.canReview ?? false) == false) {
      return _reviewStatus?.reason;
    }
    if (_reviewCommentWordCount > 100) {
      final strings = ref.read(appStringsProvider);
      return strings.text(
        en: 'Your review must not exceed 100 words.',
        vi: 'Nhận xét không được vượt quá 100 từ.',
      );
    }
    return null;
  }

  Future<void> _submitTutorReview() async {
    final user = ref.read(currentUserProvider);
    final classId = _session.id;
    final reviewStatus = _reviewStatus;
    if (user == null || classId == null || classId.isEmpty) {
      final strings = ref.read(appStringsProvider);
      _showMessage(
        strings.text(
          en: 'Could not find the class to submit a review.',
          vi: 'Không tìm thấy buổi học để gửi đánh giá.',
        ),
      );
      return;
    }
    if (reviewStatus == null) {
      final strings = ref.read(appStringsProvider);
      _showMessage(
        strings.text(
          en: 'Could not load the class review status.',
          vi: 'Không tải được trạng thái đánh giá buổi học.',
        ),
      );
      return;
    }
    if (reviewStatus.alreadyReviewed) {
      final strings = ref.read(appStringsProvider);
      _showMessage(
        reviewStatus.reason ??
            strings.text(
              en: 'You have already submitted a review for this class.',
              vi: 'Bạn đã gửi đánh giá cho buổi học này.',
            ),
      );
      return;
    }
    if (!reviewStatus.canReview) {
      final strings = ref.read(appStringsProvider);
      _showMessage(
        reviewStatus.reason ??
            strings.text(
              en: 'You cannot submit a review right now.',
              vi: 'Bạn chưa thể gửi đánh giá vào lúc này.',
            ),
      );
      return;
    }
    if (_reviewCommentWordCount > 100) {
      final strings = ref.read(appStringsProvider);
      _showMessage(
        strings.text(
          en: 'Your review must not exceed 100 words.',
          vi: 'Nhận xét không được vượt quá 100 từ.',
        ),
      );
      return;
    }

    setState(() => _savingReview = true);
    final result = await ref
        .read(studentRemoteRepositoryProvider)
        .submitTutorReview(
          token: user.token,
          classId: classId,
          rating: _selectedReviewRating,
          comment: _reviewCommentController.text.trim(),
        );

    if (!mounted) {
      return;
    }

    setState(() => _savingReview = false);
    if (result is Right<AppFailure, StudentTutorReviewStatus>) {
      setState(() {
        _reviewStatus = result.value;
        _selectedReviewRating =
            result.value.review?.rating ?? _selectedReviewRating;
      });
      final strings = ref.read(appStringsProvider);
      _showMessage(
        strings.text(
          en: 'Class review submitted successfully.',
          vi: 'Đã gửi đánh giá buổi học thành công.',
        ),
      );
      return;
    }

    if (result is Left<AppFailure, StudentTutorReviewStatus>) {
      _showMessage(result.value.message);
    }
  }

  Future<void> _callReviewHotline() async {
    final launched = await launchUrl(Uri.parse('tel:$_reviewHotline'));
    if (!launched && mounted) {
      final strings = ref.read(appStringsProvider);
      _showMessage(
        strings.text(
          en: 'Could not open the phone dialer. EConnect hotline: $_reviewHotline',
          vi: 'Không mở được trình gọi điện. Hotline EConnect: $_reviewHotline',
        ),
      );
    }
  }

  int _countWords(String value) {
    final normalized = value.trim();
    if (normalized.isEmpty) {
      return 0;
    }
    return normalized
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .length;
  }

  Future<void> _confirmSelfCancel() async {
    final bookingId = _bookingStatus?.bookingId;
    final token = ref.read(currentUserProvider)?.token;
    if (bookingId == null || token == null || _cancellingBooking) return;
    final strings = ref.read(appStringsProvider);
    final amount = _bookingStatus?.tuitionAmount;
    final amountText = amount == null ? null : classMoneyLabel(amount);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          strings.text(en: 'Cancel registration?', vi: 'Hủy đăng ký buổi học?'),
        ),
        content: Text(
          strings.text(
            en:
                'Your seat will be released and ${amountText ?? 'the tuition'} '
                'will be refunded in full to your bank account.',
            vi:
                'Chỗ của bạn sẽ được nhường cho người khác và '
                '${amountText ?? 'học phí'} được hoàn 100% về tài khoản ngân hàng của bạn.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.text(en: 'Keep my seat', vi: 'Giữ chỗ')),
          ),
          FilledButton(
            key: selfCancelConfirmKey,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              strings.text(en: 'Cancel registration', vi: 'Hủy đăng ký'),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _cancellingBooking = true);
    final result = await ref
        .read(studentRemoteRepositoryProvider)
        .cancelBooking(token: token, bookingId: bookingId);
    if (!mounted) return;
    setState(() => _cancellingBooking = false);
    switch (result) {
      case Left(value: final failure):
        showSnackBar(context, failure.message);
        unawaited(_loadBookingStatus());
      case Right(value: final status):
        setState(() {
          _bookingStatus = status;
          _transaction = null;
        });
        unawaited(_loadLatestSession());
        unawaited(_loadComplaintStatus());
        ref.read(classDataVersionProvider.notifier).bump();
        showSnackBar(
          context,
          strings.text(
            en: 'Registration cancelled. Your tuition is being refunded.',
            vi: 'Đã hủy đăng ký. Học phí đang được hoàn về tài khoản ngân hàng của bạn.',
          ),
        );
    }
  }

  Future<void> _toggleWaitlist() async {
    final classId = _session.id;
    final token = ref.read(currentUserProvider)?.token;
    if (classId == null || token == null || _togglingWaitlist) return;
    final strings = ref.read(appStringsProvider);
    final join = !(_inWaitlist ?? _session.inWaitlist);
    setState(() => _togglingWaitlist = true);
    final result = await ref
        .read(studentRemoteRepositoryProvider)
        .setWaitlist(token, classId: classId, join: join);
    if (!mounted) return;
    setState(() => _togglingWaitlist = false);
    switch (result) {
      case Left(value: final failure):
        showSnackBar(context, failure.message);
      case Right(value: final status):
        setState(() {
          _inWaitlist = status.inWaitlist;
          _waitlistCount = status.count;
        });
        ref.read(classDataVersionProvider.notifier).bump();
        showSnackBar(
          context,
          status.inWaitlist
              ? strings.text(
                  en: 'We will notify you when a seat opens up.',
                  vi: 'Bạn sẽ nhận thông báo khi lớp có chỗ trống.',
                )
              : strings.text(
                  en: 'Seat alert turned off.',
                  vi: 'Đã tắt thông báo khi có chỗ.',
                ),
        );
    }
  }

  void _browseSimilarClasses() {
    final session = _session;
    final topic =
        session.topic ?? (session.tags.isNotEmpty ? session.tags.first : null);
    ref
        .read(classBrowseRequestProvider.notifier)
        .request(
          ClassBrowseQuery(
            topics: topic == null ? const {} : {topic},
            hideFull: true,
          ),
        );
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.studentHome);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hPad = responsiveHPad(context);
    final session = _session;
    final currentUser = ref.watch(currentUserProvider);
    final profileState = ref.watch(myProfileViewModelProvider);
    final strings = ref.watch(appStringsProvider);
    final profile = profileState.profile;
    final isStudent = currentUser?.role == 'student';
    final statusCardData = _resolveStatusCardData();
    final shouldShowPaymentAction =
        !_loadingBookingStatus && !_shouldHidePaymentAction;
    final transaction = _transaction;
    final isRegisteredHere =
        _bookingStatus?.isRegistered == true || session.isRegistered;
    final classFullForViewer =
        isStudent &&
        session.isFull &&
        !isRegisteredHere &&
        !_loadingBookingStatus &&
        !(transaction != null && _transactionShowsPending(transaction));
    final studentBankAccountMissing =
        shouldShowPaymentAction &&
        isStudent &&
        profile is StudentMyProfileModel &&
        !profile.hasBankAccount;
    final loadingStudentBankAccount =
        shouldShowPaymentAction &&
        isStudent &&
        (profile == null || profile.id != currentUser?.id) &&
        (profileState.isLoading || _checkingBankSetup);
    final canResumePayment =
        _canResumePendingTransaction || _hasPendingBookingPaymentReference;
    final paymentActionLabel = canResumePayment
        ? strings.text(en: 'Continue payment', vi: 'Tiếp tục thanh toán')
        : strings.text(en: 'Register and pay', vi: 'Đăng ký và thanh toán');

    return Scaffold(
      bottomNavigationBar: _loadingBookingStatus && statusCardData == null
          ? SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 12),
                child: const _BookingStatusLoadingCard(),
              ),
            )
          : loadingStudentBankAccount
          ? SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 12),
                child: const _StudentBankSetupCheckingCard(),
              ),
            )
          : classFullForViewer
          ? SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 12),
                child: _ClassFullActionCard(
                  current: session.currentParticipants ?? 0,
                  max: session.maxParticipants ?? 0,
                  inWaitlist: _inWaitlist ?? session.inWaitlist,
                  waitlistCount: _waitlistCount ?? session.waitlistCount,
                  busy: _togglingWaitlist,
                  topic:
                      session.topic ??
                      (session.tags.isNotEmpty ? session.tags.first : null),
                  onToggleWaitlist: _toggleWaitlist,
                  onBrowseSimilar: _browseSimilarClasses,
                ),
              ),
            )
          : studentBankAccountMissing
          ? SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 12),
                child: _StudentBankSetupRequiredCard(
                  onSubmit: _openStudentBankSetup,
                ),
              ),
            )
          : shouldShowPaymentAction
          ? SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PaymentActionCard(
                      onSubmit: _submitting
                          ? null
                          : _canResumePendingTransaction
                          ? _resumePendingPayment
                          : _hasPendingBookingPaymentReference
                          ? _resumePendingBookingPayment
                          : _startPayment,
                      submitting: _submitting,
                      polling: _polling,
                      transaction: _transaction,
                      sessionPriceText: session.priceText,
                      submitLabel: paymentActionLabel,
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(hPad - 8, 8, hPad, 0),
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.chevron_left, color: cs.primary),
                  label: Text(
                    'Quay lại',
                    style: TextStyle(color: cs.primary, fontSize: 16),
                  ),
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 0),
                child: _HeroCard(
                  imageUrl: session.imageUrl,
                  statusText: strings.classStatusLabel(session.displayStatus),
                ),
              ),
              const SizedBox(height: 14),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: hPad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (session.tags.isNotEmpty) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: session.tags
                            .map(
                              (t) => AppTagChip(
                                label: t,
                                fontSize: 12,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Text(
                      session.title,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: cs.onSurface,
                            height: 1.2,
                          ),
                    ),
                    if (session.description != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        session.description!,
                        style: TextStyle(
                          fontSize: 14,
                          color: cs.onSurfaceVariant,
                          height: 1.55,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    ClassDetailInfoGrid(session: session),
                    if (session.displayStatus == 'OPEN' &&
                        session.minParticipants != null) ...[
                      const SizedBox(height: 12),
                      ClassMinimumNotice(session: session),
                    ],
                    if (session.teacherPhone != null) ...[
                      const SizedBox(height: 12),
                      ContactPhoneCard(
                        key: classDetailTeacherPhoneKey,
                        title: strings.text(
                          en: 'Contact the tutor',
                          vi: 'Liên hệ gia sư',
                        ),
                        name: session.teacherName,
                        phone: session.teacherPhone!,
                      ),
                    ],
                    if (session.hasLearningMaterial) ...[
                      const SizedBox(height: 12),
                      LearningMaterialCard(
                        materialUrl: session.materialUrl!,
                        fileName: session.materialFileName,
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (statusCardData != null)
                      _StudentRegistrationStatusCard(data: statusCardData),
                    if (isStudent &&
                        _bookingStatus?.isRegistered == true &&
                        (transaction == null ||
                            _transactionShowsRegistered(transaction))) ...[
                      const SizedBox(height: 10),
                      _SelfCancelSection(
                        status: _bookingStatus!,
                        busy: _cancellingBooking,
                        onCancel: _confirmSelfCancel,
                      ),
                    ],
                    const SizedBox(height: 18),
                    Text(
                      'Giảng viên',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ClassDetailTeacherCard(
                      name: session.teacherName,
                      avatarUrl: session.teacherAvatarUrl,
                      rating: session.teacherRating,
                      sessionCount: session.teacherSessionCount,
                      onTap: session.teacherId == null
                          ? null
                          : () => context.push(
                              AppRoutes.userProfile.replaceFirst(
                                ':userId',
                                session.teacherId!,
                              ),
                            ),
                    ),
                    const SizedBox(height: 18),
                    if (_loadingReviewStatus || _reviewStatus != null)
                      _TutorReviewSection(
                        loading: _loadingReviewStatus,
                        saving: _savingReview,
                        status: _reviewStatus,
                        selectedRating: _selectedReviewRating,
                        wordCount: _reviewCommentWordCount,
                        validationMessage: _reviewValidationMessage,
                        commentController: _reviewCommentController,
                        onSelectRating: (rating) {
                          setState(() => _selectedReviewRating = rating);
                        },
                        onCommentChanged: (_) => setState(() {}),
                        onSubmit: _submitTutorReview,
                        onCallHotline: _callReviewHotline,
                      ),
                    if (_complaintStatus?.shouldShowCard ?? false) ...[
                      const SizedBox(height: 18),
                      ClassComplaintCard(
                        status: _complaintStatus!,
                        strings: strings,
                        submitting: _submittingComplaint,
                        onStartComplaint: _startComplaint,
                        onCallHotline: _callReviewHotline,
                      ),
                    ],
                    if (session.enrolledInitials.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Text(
                        strings.text(
                          en: 'Registered students (${session.slotText?.split(' ').first ?? ''})',
                          vi: 'Học viên đã đăng ký (${session.slotText?.split(' ').first ?? ''})',
                        ),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: cs.onSurface,
                            ),
                      ),
                      const SizedBox(height: 10),
                      ClassDetailEnrolledAvatars(
                        students: session.enrolledStudents,
                        initials: session.enrolledInitials,
                        extra: session.extraEnrolled ?? 0,
                        onAvatarTap: (student) => context.push(
                          AppRoutes.userProfile.replaceFirst(
                            ':userId',
                            student.id,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaymentActionCard extends StatelessWidget {
  final VoidCallback? onSubmit;
  final bool submitting;
  final bool polling;
  final PaymentTransactionStatus? transaction;
  final String sessionPriceText;
  final String submitLabel;

  const _PaymentActionCard({
    required this.onSubmit,
    required this.submitting,
    required this.polling,
    required this.transaction,
    required this.sessionPriceText,
    required this.submitLabel,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings.text(en: 'Tuition payment', vi: 'Thanh toán học phí'),
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            strings.text(
              en: 'Payment opens with payOS in the browser. The app will automatically check the transaction status.',
              vi: 'Thanh toán sẽ được mở bằng payOS trong browser, app sẽ tự động kiểm tra trạng thái giao dịch.',
            ),
            style: TextStyle(color: cs.onSurfaceVariant, height: 1.4),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(Icons.account_balance_wallet_rounded, color: cs.primary),
                const SizedBox(width: 8),
                Text(
                  strings.text(
                    en: 'Payment gateway: payOS',
                    vi: 'Cổng thanh toán: payOS',
                  ),
                  style: TextStyle(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.text(
                    en: 'Current tuition: $sessionPriceText',
                    vi: 'Học phí hiện tại: $sessionPriceText',
                  ),
                  style: TextStyle(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (polling)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: submitting || polling ? null : onSubmit,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              submitting
                  ? strings.text(
                      en: 'Creating transaction...',
                      vi: 'Đang tạo giao dịch...',
                    )
                  : submitLabel,
            ),
          ),
          if (transaction != null) ...[
            const SizedBox(height: 10),
            Text(
              strings.text(
                en: 'Transaction code: ${transaction!.transactionRef}',
                vi: 'Mã giao dịch: ${transaction!.transactionRef}',
              ),
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

class _StudentBankSetupCheckingCard extends StatelessWidget {
  const _StudentBankSetupCheckingCard();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              strings.text(
                en: 'Checking your bank account...',
                vi: 'Đang kiểm tra tài khoản ngân hàng của bạn...',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StudentBankSetupRequiredCard extends StatelessWidget {
  final VoidCallback? onSubmit;

  const _StudentBankSetupRequiredCard({required this.onSubmit});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.account_balance_rounded, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  strings.text(
                    en: 'Bank account required',
                    vi: 'Cần tài khoản ngân hàng',
                  ),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            strings.text(
              en: 'Please save a bank account before registering so the system can refund you when needed.',
              vi: 'Vui lòng lưu tài khoản ngân hàng trước khi đăng ký lớp để hệ thống có thể hoàn tiền khi cần.',
            ),
            style: TextStyle(color: cs.onSurfaceVariant, height: 1.4),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: onSubmit,
            icon: const Icon(Icons.edit_rounded),
            label: Text(
              strings.text(
                en: 'Update bank account',
                vi: 'Cập nhật tài khoản ngân hàng',
              ),
            ),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BookingStatusLoadingCard extends StatelessWidget {
  const _BookingStatusLoadingCard();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              strings.text(
                en: 'Checking your registration status...',
                vi: 'Đang kiểm tra trạng thái đăng ký của bạn...',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StudentRegistrationStatusCard extends StatelessWidget {
  final _StudentRegistrationCardData data;

  const _StudentRegistrationStatusCard({required this.data});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final tone = switch (data.kind) {
      _StudentRegistrationCardKind.success => cs.secondaryContainer,
      _StudentRegistrationCardKind.pending => cs.primaryContainer,
      _StudentRegistrationCardKind.error => cs.errorContainer,
      _StudentRegistrationCardKind.neutral => cs.surfaceContainerHighest,
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tone,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            data.title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          if (data.badgeLabels.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: data.badgeLabels
                  .map((label) => StatusBadge(label: label))
                  .toList(),
            ),
          ],
          const SizedBox(height: 8),
          Text(data.message),
          if (data.amount != null) ...[
            const SizedBox(height: 6),
            Text(
              strings.text(
                en: 'Amount: ${data.amount} VND',
                vi: 'Số tiền: ${data.amount} VND',
              ),
            ),
          ],
          if ((data.reference ?? '').isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              strings.text(
                en: 'Transaction code: ${data.reference}',
                vi: 'Mã giao dịch: ${data.reference}',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

const selfCancelButtonKey = Key('class-self-cancel');
const selfCancelConfirmKey = Key('class-self-cancel-confirm');

/// Nut tu huy dang ky (truoc gio hoc 12 gio) hoac ly do khong huy duoc.
class _SelfCancelSection extends StatelessWidget {
  final StudentClassBookingStatus status;
  final bool busy;
  final VoidCallback onCancel;

  const _SelfCancelSection({
    required this.status,
    required this.busy,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    if (!status.canSelfCancel) {
      final reason = status.selfCancelUnavailableReason;
      if (reason == null) return const SizedBox.shrink();
      return Text(
        reason,
        style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
      );
    }
    final deadline = status.selfCancelDeadline;
    String? deadlineText;
    if (deadline != null) {
      final vn = ClassSessionMapper.parseBackendTime(deadline.toUtc());
      deadlineText = '${classTimeLabel(vn)} ${classDayHeader(vn, strings)}';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (deadlineText != null)
          Text(
            strings.text(
              en: 'Cancel before $deadlineText for a full refund.',
              vi: 'Hủy trước $deadlineText để được hoàn 100% học phí.',
            ),
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
          ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          key: selfCancelButtonKey,
          onPressed: busy ? null : onCancel,
          icon: busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.event_busy_outlined),
          label: Text(
            strings.text(en: 'Cancel registration', vi: 'Hủy đăng ký'),
          ),
          style: OutlinedButton.styleFrom(foregroundColor: cs.error),
        ),
      ],
    );
  }
}

enum _StudentRegistrationCardKind { success, pending, error, neutral }

class _StudentRegistrationCardData {
  final String title;
  final String message;
  final int? amount;
  final String? reference;
  final List<String> badgeLabels;
  final _StudentRegistrationCardKind kind;

  const _StudentRegistrationCardData({
    required this.title,
    required this.message,
    required this.amount,
    required this.reference,
    required this.badgeLabels,
    required this.kind,
  });
}

class _TutorReviewSection extends StatelessWidget {
  final bool loading;
  final bool saving;
  final StudentTutorReviewStatus? status;
  final int selectedRating;
  final int wordCount;
  final String? validationMessage;
  final TextEditingController commentController;
  final ValueChanged<int> onSelectRating;
  final ValueChanged<String> onCommentChanged;
  final VoidCallback onSubmit;
  final VoidCallback onCallHotline;

  const _TutorReviewSection({
    required this.loading,
    required this.saving,
    required this.status,
    required this.selectedRating,
    required this.wordCount,
    required this.validationMessage,
    required this.commentController,
    required this.onSelectRating,
    required this.onCommentChanged,
    required this.onSubmit,
    required this.onCallHotline,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final reviewStatus = status;
    final submittedReview = reviewStatus?.review;
    final hasSubmittedReview =
        reviewStatus?.alreadyReviewed == true && submittedReview != null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings.text(en: 'Class review', vi: 'Đánh giá buổi học'),
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            strings.text(
              en: 'After the class ends, you can rate from 0 to 5 stars and leave a short review for the tutor.',
              vi: 'Sau khi buổi học kết thúc, bạn có thể chấm từ 0 đến 5 sao và để lại nhận xét ngắn cho gia sư.',
            ),
            style: TextStyle(color: cs.onSurfaceVariant, height: 1.4),
          ),
          if (loading && reviewStatus == null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    strings.text(
                      en: 'Loading review status...',
                      vi: 'Đang tải trạng thái đánh giá...',
                    ),
                  ),
                ),
              ],
            ),
          ] else if (reviewStatus != null) ...[
            const SizedBox(height: 14),
            if (reviewStatus.canReview) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton(
                    key: const Key('tutorReviewStar-0'),
                    onPressed: () => onSelectRating(0),
                    child: Text(strings.text(en: '0 stars', vi: '0 sao')),
                  ),
                  ...List.generate(5, (index) {
                    final rating = index + 1;
                    return IconButton(
                      key: Key('tutorReviewStar-$rating'),
                      onPressed: () => onSelectRating(rating),
                      icon: Icon(
                        rating <= selectedRating
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        color: const Color(0xFFFCC419),
                      ),
                      tooltip: strings.text(
                        en: '$rating stars',
                        vi: '$rating sao',
                      ),
                    );
                  }),
                ],
              ),
              Text(
                strings.text(
                  en: 'Current rating: $selectedRating/5 stars',
                  vi: 'Mức đánh giá hiện tại: $selectedRating/5 sao',
                ),
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('tutorReviewCommentField'),
                controller: commentController,
                minLines: 3,
                maxLines: 4,
                enabled: !saving,
                onChanged: onCommentChanged,
                decoration: InputDecoration(
                  labelText: strings.text(
                    en: 'Your review',
                    vi: 'Nhận xét của bạn',
                  ),
                  hintText: strings.text(
                    en: 'Enter a short review, up to 100 words.',
                    vi: 'Nhập nhận xét ngắn, tối đa 100 từ.',
                  ),
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      validationMessage ??
                          strings.text(
                            en: 'A review is optional, but it helps the tutor improve teaching quality.',
                            vi: 'Nhận xét không bắt buộc, nhưng sẽ giúp gia sư cải thiện chất lượng dạy.',
                          ),
                      style: TextStyle(
                        fontSize: 12,
                        color: validationMessage == null
                            ? cs.onSurfaceVariant
                            : cs.error,
                        height: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    strings.text(
                      en: '$wordCount/100 words',
                      vi: '$wordCount/100 từ',
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: wordCount > 100 ? cs.error : cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('tutorReviewSubmitButton'),
                onPressed: !saving ? onSubmit : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        strings.text(en: 'Submit review', vi: 'Gửi đánh giá'),
                      ),
              ),
            ] else if (hasSubmittedReview) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        ...List.generate(5, (index) {
                          final filled = index < submittedReview.rating;
                          return Icon(
                            filled
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            color: const Color(0xFFFCC419),
                          );
                        }),
                        const SizedBox(width: 10),
                        Text(
                          strings.text(
                            en: '${submittedReview.rating}/5 stars',
                            vi: '${submittedReview.rating}/5 sao',
                          ),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface,
                          ),
                        ),
                      ],
                    ),
                    if ((submittedReview.comment ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        strings.text(en: 'Your review', vi: 'Nhận xét của bạn'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        submittedReview.comment!.trim(),
                        style: TextStyle(
                          fontSize: 14,
                          color: cs.onSurface,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if ((reviewStatus.reason ?? '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                reviewStatus.reason!,
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
          ],
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Row(
              children: [
                Icon(Icons.support_agent_rounded, color: cs.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    strings.text(
                      en: 'If you need to make a direct complaint to admin, call EConnect hotline ${reviewStatus?.hotline ?? '0335837165'}.',
                      vi: 'Nếu cần khiếu nại trực tiếp với admin, vui lòng gọi hotline EConnect ${reviewStatus?.hotline ?? '0335837165'}.',
                    ),
                    style: TextStyle(
                      fontSize: 13,
                      color: cs.onSurface,
                      height: 1.4,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton(
                  onPressed: onCallHotline,
                  child: Text(strings.text(en: 'Call', vi: 'Gọi')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  final String? imageUrl;
  final String statusText;

  const _HeroCard({this.imageUrl, required this.statusText});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            imageUrl != null && imageUrl!.isNotEmpty
                ? Image.network(
                    imageUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const _GradientPlaceholder(),
                  )
                : const _GradientPlaceholder(),
            Positioned(
              top: 12,
              left: 12,
              child: StatusBadge(label: statusText),
            ),
          ],
        ),
      ),
    );
  }
}

class _GradientPlaceholder extends StatelessWidget {
  const _GradientPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(color: Pallete.navy),
      child: const Center(
        child: Icon(Icons.menu_book_rounded, size: 56, color: Colors.white54),
      ),
    );
  }
}

class _ClassFullActionCard extends StatelessWidget {
  final int current;
  final int max;
  final bool inWaitlist;
  final int waitlistCount;
  final bool busy;
  final String? topic;
  final VoidCallback onToggleWaitlist;
  final VoidCallback onBrowseSimilar;

  const _ClassFullActionCard({
    required this.current,
    required this.max,
    required this.inWaitlist,
    required this.waitlistCount,
    required this.busy,
    required this.topic,
    required this.onToggleWaitlist,
    required this.onBrowseSimilar,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final cs = Theme.of(context).colorScheme;
    final waiting = waitlistCount > 0
        ? strings.text(
            en: ' · $waitlistCount waiting for a seat',
            vi: ' · $waitlistCount người đang chờ chỗ trống',
          )
        : '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 18,
              color: cs.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                strings.text(
                      en: 'Class full ($current/$max students)',
                      vi: 'Lớp đã đủ $current/$max học viên',
                    ) +
                    waiting,
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 52,
          child: inWaitlist
              ? OutlinedButton.icon(
                  onPressed: busy ? null : onToggleWaitlist,
                  icon: const Icon(Icons.notifications_active_outlined),
                  label: Text(
                    strings.text(
                      en: 'Seat alert on · Turn off',
                      vi: 'Đã bật báo chỗ trống · Tắt',
                    ),
                  ),
                )
              : ElevatedButton.icon(
                  onPressed: busy ? null : onToggleWaitlist,
                  icon: const Icon(Icons.notifications_none_rounded),
                  label: Text(
                    strings.text(
                      en: 'Notify me when a seat opens',
                      vi: 'Báo tôi khi có chỗ',
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 48,
          child: OutlinedButton(
            onPressed: onBrowseSimilar,
            child: Text(
              topic == null
                  ? strings.text(
                      en: 'See other classes with seats',
                      vi: 'Xem lớp khác còn chỗ',
                    )
                  : strings.text(
                      en: 'See other $topic classes with seats',
                      vi: 'Xem lớp $topic khác còn chỗ',
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
