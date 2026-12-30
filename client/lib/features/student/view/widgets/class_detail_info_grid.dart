import 'package:client/core/localization/app_language.dart';
import 'package:client/features/student/model/class_session.dart';
import 'package:client/features/student/view/widgets/class_list_items.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ClassDetailInfoGrid extends StatelessWidget {
  final ClassSession session;

  const ClassDetailInfoGrid({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final hasLocationAddress =
        session.locationAddress != null &&
        session.locationAddress!.trim().isNotEmpty;
    final endLabel = classSessionEndLabel(session);
    final levelLabel = classSessionLevelLabel(session, strings);

    final items = [
      if (session.classCode != null)
        _InfoItem(
          icon: Icons.qr_code_2_rounded,
          label: strings.text(en: 'Class code', vi: 'Mã lớp'),
          value: session.classCode!,
          copyable: true,
        ),
      _InfoItem(
        icon: Icons.location_on_outlined,
        label: strings.text(en: 'Location', vi: 'Địa điểm'),
        value: session.location,
        supportingText: hasLocationAddress ? session.locationAddress! : null,
        valueMaxLines: 2,
        supportingTextMaxLines: 2,
      ),
      _InfoItem(
        icon: Icons.access_time_rounded,
        label: strings.text(en: 'Start', vi: 'Bắt đầu'),
        value: classSessionStartLabel(session),
      ),
      if (endLabel != null)
        _InfoItem(
          icon: Icons.timer_outlined,
          label: strings.text(en: 'End', vi: 'Kết thúc'),
          value: endLabel,
        ),
      if (session.startDateTime != null || session.dateText != null)
        _InfoItem(
          icon: Icons.calendar_today_outlined,
          label: strings.text(en: 'Date', vi: 'Ngày'),
          value: classSessionDateLabel(session, strings),
        ),
      if (session.slotText != null)
        _InfoItem(
          icon: Icons.people_outline_rounded,
          label: strings.text(en: 'Slots', vi: 'Số lượng'),
          value: strings.classSlotText(session.slotText) ?? session.slotText!,
        ),
      if (session.minParticipants != null)
        _InfoItem(
          icon: Icons.how_to_reg_outlined,
          label: strings.text(en: 'Minimum to run', vi: 'Tối thiểu để mở lớp'),
          value: strings.text(
            en: '${session.minParticipants} students',
            vi: '${session.minParticipants} học viên',
          ),
        ),
      if (levelLabel.isNotEmpty)
        _InfoItem(
          icon: Icons.bar_chart_rounded,
          label: strings.text(en: 'Level', vi: 'Trình độ'),
          value: levelLabel,
        ),
      _InfoItem(
        icon: Icons.payments_outlined,
        label: strings.text(en: 'Fee', vi: 'Phí'),
        value: session.priceText,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 480 ? 3 : 2;
        final ratio = cols == 3 ? 2.25 : 1.9;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: ratio,
          ),
          itemCount: items.length,
          itemBuilder: (context, i) => _InfoCell(item: items[i]),
        );
      },
    );
  }
}

class _InfoItem {
  final IconData icon;
  final String label;
  final String value;
  final String? supportingText;
  final int valueMaxLines;
  final int supportingTextMaxLines;
  final bool copyable;

  const _InfoItem({
    required this.icon,
    required this.label,
    required this.value,
    this.supportingText,
    this.valueMaxLines = 2,
    this.supportingTextMaxLines = 1,
    this.copyable = false,
  });
}

class _InfoCell extends StatelessWidget {
  final _InfoItem item;

  const _InfoCell({required this.item});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final child = Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(item.icon, size: 12, color: cs.onSurfaceVariant),
              const SizedBox(width: 3),
              Expanded(
                child: Text(
                  item.label,
                  style: TextStyle(
                    fontSize: 10,
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (item.copyable)
                Icon(Icons.content_copy_rounded, size: 12, color: cs.primary),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            item.value,
            maxLines: item.valueMaxLines,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
              height: 1.2,
            ),
          ),
          if (item.supportingText != null) ...[
            const SizedBox(height: 2),
            Text(
              item.supportingText!,
              maxLines: item.supportingTextMaxLines,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w500,
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
    );

    if (!item.copyable) {
      return child;
    }

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () async {
        await Clipboard.setData(ClipboardData(text: item.value));
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              strings.text(
                en: 'Copied class code ${item.value}',
                vi: 'Đã copy mã lớp ${item.value}',
              ),
            ),
          ),
        );
      },
      child: child,
    );
  }
}
