import 'package:client/core/localization/app_language.dart';
import 'package:client/features/student/model/class_browse_query.dart';
import 'package:client/features/student/view/widgets/class_list_items.dart';
import 'package:flutter/material.dart';

const _priceMaxBound = 500000.0;
const _priceStep = 10000;

/// Bang Bo loc truot tu duoi len. Tra ve dieu kien moi khi bam Ap dung,
/// null khi dong.
Future<ClassBrowseQuery?> showClassFilterSheet(
  BuildContext context, {
  required ClassBrowseQuery initial,
  required ClassFilterOptions options,
}) {
  return showModalBottomSheet<ClassBrowseQuery>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ClassFilterSheet(initial: initial, options: options),
  );
}

class _ClassFilterSheet extends StatefulWidget {
  final ClassBrowseQuery initial;
  final ClassFilterOptions options;

  const _ClassFilterSheet({required this.initial, required this.options});

  @override
  State<_ClassFilterSheet> createState() => _ClassFilterSheetState();
}

class _ClassFilterSheetState extends State<_ClassFilterSheet> {
  late ClassBrowseQuery _draft = widget.initial;

  Set<T> _toggle<T>(Set<T> source, T value) {
    final next = {...source};
    next.contains(value) ? next.remove(value) : next.add(value);
    return next;
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final cs = Theme.of(context).colorScheme;
    final knownTopics = {for (final t in widget.options.topics) t.name};
    final topics = <String, int?>{
      for (final t in widget.options.topics) t.name: t.count,
      for (final t in _draft.topics)
        if (!knownTopics.contains(t)) t: null,
    };
    final districts = {...widget.options.districts, ..._draft.districts};
    final priceRange = RangeValues(
      (_draft.priceMin ?? 0).toDouble(),
      (_draft.priceMax ?? _priceMaxBound).toDouble().clamp(0.0, _priceMaxBound).toDouble(),
    );

    Widget section(String title, Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      strings.text(en: 'Filters', vi: 'Bộ lọc'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (topics.isNotEmpty)
                      section(
                        strings.text(en: 'Topic', vi: 'Chủ đề'),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final entry in topics.entries)
                              FilterChip(
                                label: Text(
                                  entry.value == null
                                      ? entry.key
                                      : '${entry.key} (${entry.value})',
                                ),
                                selected: _draft.topics.contains(entry.key),
                                onSelected: (_) => setState(() {
                                  _draft = _draft.copyWith(
                                    topics: _toggle(_draft.topics, entry.key),
                                  );
                                }),
                              ),
                          ],
                        ),
                      ),
                    section(
                      strings.text(en: 'Level', vi: 'Trình độ'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final level in widget.options.levels)
                            FilterChip(
                              label: Text(classLevelLabel(level, strings)),
                              selected: _draft.levels.contains(level),
                              onSelected: (_) => setState(() {
                                _draft = _draft.copyWith(
                                  levels: _toggle(_draft.levels, level),
                                );
                              }),
                            ),
                        ],
                      ),
                    ),
                    section(
                      strings.text(en: 'Time of day', vi: 'Khung giờ'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final time in ClassTimeOfDay.values)
                            FilterChip(
                              label: Text(
                                '${classTimeOfDayLabel(time, strings)} · ${switch (time) {
                                  ClassTimeOfDay.morning => strings.text(en: 'before 12h', vi: 'trước 12h'),
                                  ClassTimeOfDay.afternoon => '12h–18h',
                                  ClassTimeOfDay.evening => strings.text(en: 'after 18h', vi: 'sau 18h'),
                                }}',
                              ),
                              selected: _draft.times.contains(time),
                              onSelected: (_) => setState(() {
                                _draft = _draft.copyWith(
                                  times: _toggle(_draft.times, time),
                                );
                              }),
                            ),
                        ],
                      ),
                    ),
                    if (districts.isNotEmpty)
                      section(
                        strings.text(en: 'Area', vi: 'Khu vực'),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final district in districts)
                              FilterChip(
                                label: Text(district),
                                selected: _draft.districts.contains(district),
                                onSelected: (_) => setState(() {
                                  _draft = _draft.copyWith(
                                    districts: _toggle(
                                      _draft.districts,
                                      district,
                                    ),
                                  );
                                }),
                              ),
                          ],
                        ),
                      ),
                    section(
                      '${strings.text(en: 'Fee per class', vi: 'Học phí mỗi buổi')}: '
                      '${classMoneyLabel(priceRange.start.round())} – '
                      '${priceRange.end >= _priceMaxBound ? strings.text(en: 'any', vi: 'không giới hạn') : classMoneyLabel(priceRange.end.round())}',
                      RangeSlider(
                        min: 0,
                        max: _priceMaxBound,
                        divisions: _priceMaxBound ~/ _priceStep,
                        values: priceRange,
                        labels: RangeLabels(
                          classMoneyLabel(priceRange.start.round()),
                          classMoneyLabel(priceRange.end.round()),
                        ),
                        onChanged: (values) => setState(() {
                          final min = values.start.round();
                          final max = values.end.round();
                          _draft = _draft.copyWith(
                            priceMin: () => min <= 0 ? null : min,
                            priceMax: () =>
                                max >= _priceMaxBound ? null : max,
                          );
                        }),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        strings.text(
                          en: 'Hide full classes',
                          vi: 'Ẩn lớp đã đủ học viên',
                        ),
                      ),
                      value: _draft.hideFull,
                      onChanged: (value) => setState(() {
                        _draft = _draft.copyWith(hideFull: value);
                      }),
                    ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: cs.outlineVariant)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => setState(() {
                        _draft = _draft.clearFilters();
                      }),
                      child: Text(strings.text(en: 'Clear', vi: 'Xóa lọc')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(context).pop(_draft),
                      child: Text(strings.text(en: 'Apply', vi: 'Áp dụng')),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
