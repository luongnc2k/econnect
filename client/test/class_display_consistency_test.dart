import 'package:client/core/localization/app_language.dart';
import 'package:client/features/student/model/class_session.dart';
import 'package:client/features/student/view/widgets/class_list_items.dart';
import 'package:flutter_test/flutter_test.dart';

const _vi = AppStrings('vi');
const _en = AppStrings('en');

ClassSession _session({
  String status = 'OPEN',
  DateTime? start,
  DateTime? end,
  String? level = 'intermediate',
}) => ClassSession(
  id: 'class-1',
  title: 'IELTS Speaking',
  location: 'Cafe A',
  teacherName: 'Minh Thu',
  timeText: '18:00 Hôm nay',
  endTimeText: '19:30 Hôm nay',
  dateText: 'Hôm nay, 03/01',
  priceText: '100.000đ',
  statusText: status,
  startDateTime: start ?? DateTime(2027, 1, 3, 18),
  endDateTime: end ?? DateTime(2027, 1, 3, 19, 30),
  level: level,
  levelText: 'Intermediate+',
);

void main() {
  group('displayStatusAt', () {
    final session = _session();

    test('open before start, live during class, ended afterwards', () {
      expect(session.displayStatusAt(DateTime(2027, 1, 3, 17, 59)), 'OPEN');
      expect(session.displayStatusAt(DateTime(2027, 1, 3, 18)), 'LIVE');
      expect(session.displayStatusAt(DateTime(2027, 1, 3, 19, 30)), 'ENDED');
      expect(_vi.classStatusLabel('LIVE'), 'Đang diễn ra');
      expect(_vi.classStatusLabel('ENDED'), 'Đã kết thúc');
    });

    test('server statuses other than open are kept', () {
      final late = DateTime(2027, 1, 4);
      expect(_session(status: 'HUỶ').displayStatusAt(late), 'HUỶ');
      expect(_session(status: 'DONE').displayStatusAt(late), 'DONE');
    });
  });

  test('level uses the same label as the class list', () {
    expect(classSessionLevelLabel(_session(), _vi), 'Trung cấp');
    expect(classSessionLevelLabel(_session(), _en), 'Intermediate');
    expect(classSessionLevelLabel(_session(level: null), _vi), 'Intermediate+');
  });

  test('start and end show only the time, date has its own label', () {
    final session = _session();
    expect(classSessionStartLabel(session), '18:00');
    expect(classSessionEndLabel(session), '19:30');
    expect(classSessionDayTimeLabel(session, _vi), 'CN 03/01 · 18:00');
  });

  test('rating uses a decimal comma in Vietnamese', () {
    expect(_vi.ratingText(4.8), '4,8');
    expect(_en.ratingText(4.8), '4.8');
    expect(_vi.ratingText(5), '5,0');
    expect(_vi.sessionsTaughtText(12), '12 buổi dạy');
  });
}
