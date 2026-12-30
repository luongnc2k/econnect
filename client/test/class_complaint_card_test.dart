import 'package:client/core/localization/app_language.dart';
import 'package:client/core/theme/theme.dart';
import 'package:client/features/student/model/student_complaint_status.dart';
import 'package:client/features/student/view/widgets/class_complaint_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

const _strings = AppStrings('vi');

Map<String, dynamic> _statusMap({
  String status = 'none',
  bool canComplain = true,
  String? openedBy,
  String? note,
}) => {
  'class_id': 'class-1',
  'booking_id': 'booking-1',
  'status': status,
  'can_complain': canComplain,
  'reason': status == 'none' ? null : 'Gia sư đến muộn 40 phút',
  'opened_at': status == 'none' ? null : '2027-01-03T13:40:00Z',
  'opened_by': openedBy,
  'resolution_note': note,
  'resolved_at': note == null ? null : '2027-01-03T15:00:00Z',
  'deadline': '2027-01-03T15:30:00Z',
  'unavailable_reason': canComplain ? null : 'Đã xử lý',
  'hotline': '0335837165',
};

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.lightThemeMode,
  locale: const Locale('vi'),
  supportedLocales: const [Locale('vi'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

Widget _card(
  StudentComplaintStatus status, {
  VoidCallback? onStart,
  VoidCallback? onCall,
}) => ClassComplaintCard(
  status: status,
  strings: _strings,
  submitting: false,
  onStartComplaint: onStart ?? () {},
  onCallHotline: onCall ?? () {},
);

void main() {
  group('StudentComplaintStatus', () {
    test('parses server response', () {
      final status = StudentComplaintStatus.fromMap(
        _statusMap(status: 'open', canComplain: false, openedBy: 'admin'),
      );
      expect(status.bookingId, 'booking-1');
      expect(status.isOpen, isTrue);
      expect(status.openedByAdmin, isTrue);
      expect(status.reason, 'Gia sư đến muộn 40 phút');
      expect(status.deadline, isNotNull);
      expect(status.shouldShowCard, isTrue);
    });

    test('hides card when the student has nothing to complain about', () {
      final notRegistered = StudentComplaintStatus.fromMap({
        'class_id': 'class-1',
        'status': 'none',
        'can_complain': false,
        'hotline': '0335837165',
      });
      expect(notRegistered.shouldShowCard, isFalse);
      final beforeClass = StudentComplaintStatus.fromMap(
        _statusMap(canComplain: false),
      );
      expect(beforeClass.shouldShowCard, isFalse);
    });
  });

  group('ClassComplaintCard', () {
    testWidgets('offers complaint button inside the window', (tester) async {
      var started = 0;
      await tester.pumpWidget(
        _wrap(
          _card(
            StudentComplaintStatus.fromMap(_statusMap()),
            onStart: () => started++,
          ),
        ),
      );
      expect(find.text('Buổi học có vấn đề?'), findsOneWidget);
      await tester.tap(find.byKey(ClassComplaintCard.startButtonKey));
      expect(started, 1);
      expect(find.text('Gọi hotline 0335837165'), findsOneWidget);
    });

    testWidgets('shows open complaint recorded via hotline', (tester) async {
      await tester.pumpWidget(
        _wrap(
          _card(
            StudentComplaintStatus.fromMap(
              _statusMap(status: 'open', canComplain: false, openedBy: 'admin'),
            ),
          ),
        ),
      );
      expect(find.text('Khiếu nại đang được xử lý'), findsOneWidget);
      expect(find.text('Đang xử lý'), findsOneWidget);
      expect(find.text('Gia sư đến muộn 40 phút'), findsOneWidget);
      expect(find.textContaining('ghi nhận qua hotline'), findsOneWidget);
      expect(find.byKey(ClassComplaintCard.startButtonKey), findsNothing);
    });

    testWidgets('shows resolution note when rejected', (tester) async {
      await tester.pumpWidget(
        _wrap(
          _card(
            StudentComplaintStatus.fromMap(
              _statusMap(
                status: 'resolved_rejected',
                canComplain: false,
                note: 'Gia sư có mặt đúng giờ',
              ),
            ),
          ),
        ),
      );
      expect(find.text('Khiếu nại không được chấp nhận'), findsOneWidget);
      expect(find.text('Gia sư có mặt đúng giờ'), findsOneWidget);
      expect(find.byKey(ClassComplaintCard.startButtonKey), findsNothing);
    });

    testWidgets('resolved valid explains the refund', (tester) async {
      await tester.pumpWidget(
        _wrap(
          _card(
            StudentComplaintStatus.fromMap(
              _statusMap(status: 'resolved_valid', canComplain: false),
            ),
          ),
        ),
      );
      expect(find.text('Khiếu nại được chấp nhận'), findsOneWidget);
      expect(find.textContaining('hoàn về tài khoản ngân hàng'), findsOneWidget);
    });
  });

  testWidgets('complaint sheet needs a reason and confirmation', (tester) async {
    String? result = 'untouched';
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showComplaintSheet(context, _strings);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    FilledButton submit() =>
        tester.widget<FilledButton>(find.byKey(complaintSubmitKey));
    expect(submit().onPressed, isNull);

    await tester.enterText(find.byKey(complaintReasonFieldKey), '  Lớp không diễn ra  ');
    await tester.pump();
    expect(submit().onPressed, isNull);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(submit().onPressed, isNotNull);

    await tester.tap(find.byKey(complaintSubmitKey));
    await tester.pumpAndSettle();
    expect(result, 'Lớp không diễn ra');
  });
}
