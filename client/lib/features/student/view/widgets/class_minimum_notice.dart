import 'package:client/core/localization/app_language.dart';
import 'package:client/core/theme/status_colors.dart';
import 'package:client/features/student/model/class_session.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

const classDetailTeacherPhoneKey = Key('class-detail-teacher-phone');
const classMinimumNoticeKey = Key('class-minimum-notice');

String _twoDigits(int value) => value.toString().padLeft(2, '0');

String formatClockAndDate(DateTime value) =>
    '${_twoDigits(value.hour)}:${_twoDigits(value.minute)} '
    '${_twoDigits(value.day)}/${_twoDigits(value.month)}';

/// Luat si so toi thieu: lop chua du truoc moc tu huy thi bi huy, hoan 100%.
class ClassMinimumNotice extends StatelessWidget {
  final ClassSession session;

  /// Gia su xem lop cua minh: loi nhan theo goc nhin gia su.
  final bool forTutor;

  const ClassMinimumNotice({
    super.key,
    required this.session,
    this.forTutor = false,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final min = session.minParticipants ?? 0;
    final needed = session.studentsNeededForMinimum;
    final deadline = session.underfilledCancelAt;
    final deadlineText = deadline == null ? null : formatClockAndDate(deadline);
    final reached = needed == 0;

    final message = forTutor
        ? (reached
              ? strings.text(
                  en: 'Minimum of $min students reached. The class will go ahead.',
                  vi: 'Đã đủ tối thiểu $min học viên, buổi học sẽ diễn ra.',
                )
              : strings.text(
                  en:
                      'Needs $needed more student(s) to reach the minimum of $min. '
                      '${deadlineText == null ? 'If not reached in time' : 'If not reached by $deadlineText'}, '
                      'the class is cancelled automatically: students get a full refund and your creation fee is refunded if no student remains.',
                  vi:
                      'Còn thiếu $needed học viên để đủ tối thiểu $min. '
                      '${deadlineText == null ? 'Nếu không đủ kịp giờ' : 'Nếu đến $deadlineText chưa đủ'}, '
                      'lớp tự hủy: học viên được hoàn 100%, bạn được hoàn phí tạo lớp nếu không còn học viên nào.',
                ))
        : reached
        ? strings.text(
            en: 'This class has reached its minimum of $min students and will go ahead.',
            vi: 'Lớp đã đủ tối thiểu $min học viên, buổi học sẽ diễn ra.',
          )
        : strings.text(
            en:
                'The class needs at least $min students ($needed more). '
                '${deadlineText == null ? 'If it is not reached in time' : 'If it is not reached by $deadlineText'}, '
                'the class is cancelled automatically and you get a 100% refund.',
            vi:
                'Lớp cần tối thiểu $min học viên (còn thiếu $needed). '
                '${deadlineText == null ? 'Nếu không đủ kịp giờ' : 'Nếu đến $deadlineText chưa đủ'}, '
                'lớp tự hủy và bạn được hoàn 100% học phí.',
          );

    final tone = reached ? context.status.success : context.status.warning;
    return Container(
      key: classMinimumNoticeKey,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tone.container,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            reached ? Icons.check_circle_outline : Icons.hourglass_top_rounded,
            size: 20,
            color: tone.fg,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: tone.onContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// SĐT cua nguoi cung buoi hoc, bam de goi.
class ContactPhoneCard extends StatelessWidget {
  final String title;
  final String name;
  final String phone;

  const ContactPhoneCard({
    super.key,
    required this.title,
    required this.name,
    required this.phone,
  });

  Future<void> _call(BuildContext context) async {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final messenger = ScaffoldMessenger.of(context);
    final launched = await launchUrl(Uri.parse('tel:$phone'));
    if (!launched) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            strings.text(
              en: 'Could not open the phone dialer. Number: $phone',
              vi: 'Không mở được trình gọi điện. Số: $phone',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: const Icon(Icons.phone_in_talk_outlined),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('$name · $phone'),
        trailing: IconButton(
          tooltip: strings.text(en: 'Call', vi: 'Gọi'),
          icon: Icon(Icons.call, color: cs.primary),
          onPressed: () => _call(context),
        ),
        onTap: () => _call(context),
      ),
    );
  }
}
