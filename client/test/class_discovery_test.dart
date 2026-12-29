import 'package:client/core/theme/theme.dart';
import 'package:client/features/student/model/class_browse_query.dart';
import 'package:client/features/student/model/class_session.dart';
import 'package:client/features/student/model/class_session_mapper.dart';
import 'package:client/features/student/view/widgets/class_list_items.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _classMap({
  int current = 4,
  int max = 8,
  bool registered = false,
  bool inWaitlist = false,
}) => {
  'id': 'class-1',
  'class_code': 'CLS-270103-ABCD',
  'title': 'Small talk',
  'level': 'beginner',
  'location_name': 'Cafe A',
  'location_address': '56 Dịch Vọng Hậu, Cầu Giấy, Hà Nội',
  'start_time': '2027-01-03T12:00:00Z',
  'end_time': '2027-01-03T13:30:00Z',
  'min_participants': 2,
  'max_participants': max,
  'current_participants': current,
  'price': '${150000 * max}',
  'tuition_amount': '150000',
  'status': 'scheduled',
  'topic': 'Giao tiếp',
  'is_registered': registered,
  'in_waitlist': inWaitlist,
  'waitlist_count': inWaitlist ? 3 : 0,
  'teacher': {
    'id': 'teacher-1',
    'full_name': 'Minh Thư',
    'rating_avg': '4.8',
    'total_sessions': 10,
  },
};

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.lightThemeMode,
  locale: const Locale('vi'),
  supportedLocales: const [Locale('vi'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: Scaffold(body: Center(child: child)),
);

void main() {
  group('ClassBrowseQuery', () {
    test('builds server query parameters for every filter', () {
      final query = const ClassBrowseQuery(
        keyword: ' talk ',
        topics: {'IELTS', 'Giao tiếp'},
        levels: {'beginner'},
        times: {ClassTimeOfDay.evening},
        districts: {'Cầu Giấy'},
        priceMin: 100000,
        priceMax: 200000,
        hideFull: true,
        sort: ClassSort.priceAsc,
        datePreset: ClassDatePreset.tomorrow,
      );

      final params = query.toQueryParameters(now: DateTime(2027, 1, 1, 9));

      expect(params['q'], 'talk');
      expect(params['topic']!.split(','), containsAll(['IELTS', 'Giao tiếp']));
      expect(params['level'], 'beginner');
      expect(params['time_of_day'], 'evening');
      expect(params['district'], 'Cầu Giấy');
      expect(params['price_min'], '100000');
      expect(params['price_max'], '200000');
      expect(params['hide_full'], 'true');
      expect(params['sort'], 'price_asc');
      expect(params['date_from'], '2027-01-02');
      expect(params['date_to'], '2027-01-02');
      expect(query.activeFilterCount, 6);
      expect(query.clearFilters().activeFilterCount, 0);
      expect(query.clearFilters().keyword, ' talk ');
    });

    test('weekend preset covers the coming Saturday and Sunday', () {
      const query = ClassBrowseQuery(datePreset: ClassDatePreset.weekend);
      // Thu Sau 01/01/2027
      final fromFriday = query.dateRange(DateTime(2027, 1, 1));
      expect(fromFriday.from, DateTime(2027, 1, 2));
      expect(fromFriday.to, DateTime(2027, 1, 3));
      // Chu Nhat chi con hom nay
      final fromSunday = query.dateRange(DateTime(2027, 1, 3));
      expect(fromSunday.from, DateTime(2027, 1, 3));
      expect(fromSunday.to, DateTime(2027, 1, 3));
      // Tat ca ngay: khong gioi han
      expect(const ClassBrowseQuery().toQueryParameters().containsKey('date_from'), isFalse);
    });
  });

  group('ClassSessionMapper new fields', () {
    test('maps seats, district, tuition, registration and waitlist', () {
      final session = ClassSessionMapper.fromMap(_classMap(current: 6, max: 6, inWaitlist: true));

      expect(session.isFull, isTrue);
      expect(session.seatsLeft, 0);
      expect(session.tuitionAmount, 150000);
      expect(session.priceText, '150.000đ');
      expect(session.district, 'Cầu Giấy');
      expect(session.topic, 'Giao tiếp');
      expect(session.inWaitlist, isTrue);
      expect(session.waitlistCount, 3);
      expect(session.durationMinutes, 90);
      expect(session.teacherRating, 4.8);
    });

    test('falls back to address parsing when server omits district', () {
      final map = _classMap()..remove('location_district');
      expect(ClassSessionMapper.fromMap(map).district, 'Cầu Giấy');
      expect(ClassSessionMapper.districtFromAddress('Zoom'), isNull);
    });
  });

  group('Class list items', () {
    testWidgets('seat badge shows registered over max', (tester) async {
      await tester.pumpWidget(_wrap(ClassSeatBadge(session: ClassSessionMapper.fromMap(_classMap()))));
      expect(find.text('4/8 học viên'), findsOneWidget);
    });

    testWidgets('seat badge shows full and registered states', (tester) async {
      await tester.pumpWidget(
        _wrap(ClassSeatBadge(session: ClassSessionMapper.fromMap(_classMap(current: 6, max: 6)))),
      );
      expect(find.text('Đã đủ 6/6'), findsOneWidget);

      await tester.pumpWidget(
        _wrap(ClassSeatBadge(session: ClassSessionMapper.fromMap(_classMap(current: 6, max: 6, registered: true)))),
      );
      expect(find.text('Đã đăng ký'), findsOneWidget);
      expect(find.text('Đã đủ 6/6'), findsNothing);
    });

    testWidgets('feed card shows basic info with teacher rating and no image', (tester) async {
      final session = ClassSessionMapper.fromMap(_classMap());
      await tester.pumpWidget(_wrap(ClassFeedCard(session: session)));

      expect(find.text('Small talk'), findsOneWidget);
      expect(find.text('Minh Thư'), findsOneWidget);
      expect(find.text('4,8'), findsOneWidget);
      expect(find.text('Cầu Giấy'), findsOneWidget);
      expect(find.text('150.000đ'), findsOneWidget);
      expect(find.text('4/8 học viên'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('compact tile renders without overflow', (tester) async {
      final session = ClassSessionMapper.fromMap(_classMap(current: 6, max: 6));
      await tester.pumpWidget(
        _wrap(SizedBox(width: 360, child: ClassCompactTile(session: session))),
      );
      expect(find.text('Small talk'), findsOneWidget);
      expect(find.text('90 phút'), findsOneWidget);
      expect(find.text('Đã đủ 6/6'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('legacy sessions without counts are not treated as full', () {
      const session = ClassSession(
        title: 'Legacy',
        location: 'Cafe',
        teacherName: 'T',
        timeText: '18:00',
        priceText: '1đ',
      );
      expect(session.isFull, isFalse);
      expect(session.seatsLeft, isNull);
    });
  });
}
