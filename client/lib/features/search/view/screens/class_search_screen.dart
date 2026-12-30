import 'dart:async';

import 'package:client/core/localization/app_language.dart';
import 'package:client/core/providers/current_user_notifier.dart';
import 'package:client/core/router/app_router.dart';
import 'package:client/features/search/view/widgets/class_filter_sheet.dart';
import 'package:client/features/search/view/widgets/search_bar_widget.dart';
import 'package:client/features/student/model/class_browse_query.dart';
import 'package:client/features/student/model/class_session.dart';
import 'package:client/features/student/repositories/student_remote_repository.dart';
import 'package:client/features/student/view/widgets/class_list_items.dart';
import 'package:client/features/student/viewmodel/class_data_version.dart';
import 'package:client/testing/manual_test_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart' show Left, Right;
import 'package:go_router/go_router.dart';

/// Yeu cau mo tab Buoi hoc voi bo loc dat san (vd. bam mot chu de o Trang chu).
class ClassBrowseRequestNotifier extends Notifier<ClassBrowseQuery?> {
  @override
  ClassBrowseQuery? build() => null;

  void request(ClassBrowseQuery query) => state = query;

  void consume() => state = null;
}

final classBrowseRequestProvider =
    NotifierProvider<ClassBrowseRequestNotifier, ClassBrowseQuery?>(
      ClassBrowseRequestNotifier.new,
    );

/// Tab Buoi hoc: tim, loc theo ngay/chu de/trinh do/khung gio/khu vuc/hoc phi,
/// sap xep, nhom theo ngay va tai them khi cuon.
class ClassSearchScreen extends ConsumerStatefulWidget {
  const ClassSearchScreen({super.key});

  @override
  ConsumerState<ClassSearchScreen> createState() => _ClassSearchScreenState();
}

class _ClassSearchScreenState extends ConsumerState<ClassSearchScreen> {
  static const _searchDebounceDuration = Duration(milliseconds: 350);
  static const _pageSize = 20;

  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _searchDebounce;
  ClassBrowseQuery _query = const ClassBrowseQuery();
  ClassFilterOptions _options = const ClassFilterOptions();
  List<ClassSession> _classes = const [];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = false;
  String? _error;
  int _activeRequestId = 0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    Future.microtask(() {
      if (!mounted) return;
      final pending = ref.read(classBrowseRequestProvider);
      if (pending != null) {
        ref.read(classBrowseRequestProvider.notifier).consume();
        _query = pending;
      }
      unawaited(_reload());
      unawaited(_loadFilterOptions());
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  String get _token => ref.read(currentUserProvider)?.token ?? '';

  Future<void> _loadFilterOptions() async {
    final result = await ref
        .read(studentRemoteRepositoryProvider)
        .getFilterOptions(_token);
    if (!mounted) return;
    if (result case Right(value: final options)) {
      setState(() => _options = options);
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _isLoading || _isLoadingMore) return;
    if (!_hasMore) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 300) {
      unawaited(_loadMore());
    }
  }

  void _scheduleKeyword(String keyword) {
    _searchDebounce?.cancel();
    final requestId = ++_activeRequestId;
    _searchDebounce = Timer(_searchDebounceDuration, () {
      if (!mounted) return;
      _query = _query.copyWith(keyword: keyword);
      unawaited(_reload(requestId: requestId));
    });
  }

  void _updateQuery(ClassBrowseQuery next) {
    _searchDebounce?.cancel();
    setState(() => _query = next);
    unawaited(_reload());
  }

  Future<void> _reload({int? requestId}) async {
    if (!mounted) return;
    final effectiveRequestId = requestId ?? ++_activeRequestId;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final keyword = _query.keyword.trim();
    final repository = ref.read(studentRemoteRepositoryProvider);

    if (_looksLikeClassCode(keyword)) {
      final result = await repository.getClassByCode(_token, keyword);
      if (!mounted || effectiveRequestId != _activeRequestId) return;
      switch (result) {
        case Left(value: final failure):
          final fallback = _mockFallback(keyword, byCode: true);
          setState(() {
            _classes = fallback;
            _error = fallback.isEmpty ? failure.message : null;
            _hasMore = false;
            _isLoading = false;
          });
        case Right(value: final found):
          setState(() {
            _classes = [found];
            _hasMore = false;
            _isLoading = false;
          });
      }
      return;
    }

    final result = await repository.getUpcomingClasses(
      _token,
      query: keyword,
      filters: _query.copyWith(keyword: ''),
      limit: _pageSize,
    );
    if (!mounted || effectiveRequestId != _activeRequestId) return;
    switch (result) {
      case Left(value: final failure):
        final fallback = _mockFallback(keyword);
        setState(() {
          _classes = fallback;
          _error = fallback.isEmpty ? failure.message : null;
          _hasMore = false;
          _isLoading = false;
        });
      case Right(value: final classes):
        setState(() {
          _classes = classes;
          _hasMore = classes.length >= _pageSize;
          _isLoading = false;
        });
    }
  }

  Future<void> _loadMore() async {
    final requestId = _activeRequestId;
    setState(() => _isLoadingMore = true);
    final result = await ref
        .read(studentRemoteRepositoryProvider)
        .getUpcomingClasses(
          _token,
          query: _query.keyword.trim(),
          filters: _query.copyWith(keyword: ''),
          limit: _pageSize,
          offset: _classes.length,
        );
    if (!mounted || requestId != _activeRequestId) return;
    setState(() {
      _isLoadingMore = false;
      if (result case Right(value: final more)) {
        final known = {for (final c in _classes) c.id};
        _classes = [..._classes, ...more.where((c) => !known.contains(c.id))];
        _hasMore = more.length >= _pageSize;
      } else {
        _hasMore = false;
      }
    });
  }

  List<ClassSession> _mockFallback(String keyword, {bool byCode = false}) {
    if (!ManualTestMocks.enabled) return const [];
    final normalized = keyword.toLowerCase();
    return ManualTestMocks.mockClasses.where((item) {
      if (byCode) return (item.classCode ?? '').toLowerCase() == normalized;
      if (normalized.isEmpty) return true;
      return item.title.toLowerCase().contains(normalized) ||
          (item.classCode ?? '').toLowerCase().contains(normalized) ||
          item.tags.any((tag) => tag.toLowerCase().contains(normalized));
    }).toList();
  }

  Future<void> _openFilters() async {
    final next = await showClassFilterSheet(
      context,
      initial: _query,
      options: _options,
    );
    if (next != null && mounted) _updateQuery(next);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _query.customDate ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 180)),
    );
    if (picked != null && mounted) {
      _updateQuery(
        _query.copyWith(
          datePreset: ClassDatePreset.custom,
          customDate: () => picked,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(classDataVersionProvider, (_, _) => unawaited(_reload()));
    final strings = ref.watch(appStringsProvider);
    final cs = Theme.of(context).colorScheme;

    ref.listen<ClassBrowseQuery?>(classBrowseRequestProvider, (_, next) {
      if (next == null) return;
      ref.read(classBrowseRequestProvider.notifier).consume();
      _controller.text = next.keyword;
      _updateQuery(next);
    });

    final filterCount = _query.activeFilterCount;
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            color: cs.surface,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SearchBarWidget(
                        controller: _controller,
                        hintText: strings.text(
                          en: 'Search by class code or class name',
                          vi: 'Tìm theo mã lớp hoặc tên lớp',
                        ),
                        onChanged: _scheduleKeyword,
                      ),
                    ),
                    const SizedBox(width: 10),
                    _FilterButton(count: filterCount, onTap: _openFilters),
                  ],
                ),
                const SizedBox(height: 10),
                _DatePresetBar(
                  query: _query,
                  onPreset: (preset) => preset == ClassDatePreset.custom
                      ? _pickDate()
                      : _updateQuery(_query.copyWith(datePreset: preset)),
                ),
                const SizedBox(height: 8),
                _ActiveFilterRow(query: _query, onChanged: _updateQuery),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Text(_error!, style: TextStyle(color: cs.error)),
            ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _reload,
                    child: _classes.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              const SizedBox(height: 80),
                              Center(
                                child: Text(
                                  strings.text(
                                    en: 'No classes found',
                                    vi: 'Không tìm thấy lớp học',
                                  ),
                                ),
                              ),
                              if (filterCount > 0)
                                Center(
                                  child: TextButton(
                                    onPressed: () =>
                                        _updateQuery(_query.clearFilters()),
                                    child: Text(
                                      strings.text(
                                        en: 'Clear filters',
                                        vi: 'Xóa bộ lọc',
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          )
                        : _GroupedClassList(
                            controller: _scrollController,
                            classes: _classes,
                            hasMore: _hasMore,
                            isLoadingMore: _isLoadingMore,
                            onTap: (session) => context.push(
                              AppRoutes.classDetail,
                              extra: session,
                            ),
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  bool _looksLikeClassCode(String value) {
    final normalized = value.trim().toUpperCase();
    return normalized.startsWith('CLS-') && normalized.length >= 8;
  }
}

class _FilterButton extends StatelessWidget {
  final int count;
  final VoidCallback onTap;

  const _FilterButton({required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final cs = Theme.of(context).colorScheme;
    return Badge(
      isLabelVisible: count > 0,
      label: Text('$count'),
      backgroundColor: cs.primary,
      textColor: cs.onPrimary,
      child: IconButton.filled(
        tooltip: count > 0
            ? strings.text(
                en: 'Filters, $count applied',
                vi: 'Bộ lọc, $count đang áp dụng',
              )
            : strings.text(en: 'Filters', vi: 'Bộ lọc'),
        style: IconButton.styleFrom(
          backgroundColor: cs.tertiary,
          foregroundColor: cs.onTertiary,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onPressed: onTap,
        icon: const Icon(Icons.tune_rounded),
      ),
    );
  }
}

class _DatePresetBar extends StatelessWidget {
  final ClassBrowseQuery query;
  final ValueChanged<ClassDatePreset> onPreset;

  const _DatePresetBar({required this.query, required this.onPreset});

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final custom = query.customDate;
    final items = <(ClassDatePreset, String)>[
      (ClassDatePreset.all, strings.text(en: 'All dates', vi: 'Tất cả ngày')),
      (ClassDatePreset.today, strings.text(en: 'Today', vi: 'Hôm nay')),
      (ClassDatePreset.tomorrow, strings.text(en: 'Tomorrow', vi: 'Ngày mai')),
      (ClassDatePreset.weekend, strings.text(en: 'Weekend', vi: 'Cuối tuần')),
      (
        ClassDatePreset.custom,
        query.datePreset == ClassDatePreset.custom && custom != null
            ? '${custom.day.toString().padLeft(2, '0')}/${custom.month.toString().padLeft(2, '0')}'
            : strings.text(en: 'Pick a date', vi: 'Chọn ngày'),
      ),
    ];
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final (preset, label) = items[index];
          return ChoiceChip(
            label: Text(label),
            selected: query.datePreset == preset,
            showCheckmark: false,
            onSelected: (_) => onPreset(preset),
          );
        },
      ),
    );
  }
}

class _ActiveFilterRow extends StatelessWidget {
  final ClassBrowseQuery query;
  final ValueChanged<ClassBrowseQuery> onChanged;

  const _ActiveFilterRow({required this.query, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final chips = <Widget>[];
    void add(String label, ClassBrowseQuery Function() remove) {
      chips.add(
        InputChip(
          label: Text(label),
          onDeleted: () => onChanged(remove()),
          deleteButtonTooltipMessage: strings.text(
            en: 'Remove $label',
            vi: 'Bỏ lọc $label',
          ),
        ),
      );
    }

    for (final topic in query.topics) {
      add(
        topic,
        () => query.copyWith(topics: {...query.topics}..remove(topic)),
      );
    }
    for (final level in query.levels) {
      add(
        classLevelLabel(level, strings),
        () => query.copyWith(levels: {...query.levels}..remove(level)),
      );
    }
    for (final time in query.times) {
      add(
        classTimeOfDayLabel(time, strings),
        () => query.copyWith(times: {...query.times}..remove(time)),
      );
    }
    for (final district in query.districts) {
      add(
        district,
        () => query.copyWith(districts: {...query.districts}..remove(district)),
      );
    }
    if (query.priceMin != null || query.priceMax != null) {
      add(
        classPriceRangeLabel(query.priceMin, query.priceMax, strings),
        () => query.copyWith(priceMin: () => null, priceMax: () => null),
      );
    }
    if (query.hideFull) {
      add(
        strings.text(en: 'Has seats', vi: 'Còn chỗ'),
        () => query.copyWith(hideFull: false),
      );
    }

    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: chips.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, index) => chips[index],
            ),
          ),
        ),
        PopupMenuButton<ClassSort>(
          tooltip: strings.text(en: 'Sort', vi: 'Sắp xếp'),
          initialValue: query.sort,
          onSelected: (sort) => onChanged(query.copyWith(sort: sort)),
          itemBuilder: (_) => [
            for (final sort in ClassSort.values)
              PopupMenuItem(
                value: sort,
                child: Text(classSortLabel(sort, strings)),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  classSortLabel(query.sort, strings),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Icon(Icons.expand_more_rounded, size: 18),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _GroupedClassList extends StatelessWidget {
  final ScrollController controller;
  final List<ClassSession> classes;
  final bool hasMore;
  final bool isLoadingMore;
  final ValueChanged<ClassSession> onTap;

  const _GroupedClassList({
    required this.controller,
    required this.classes,
    required this.hasMore,
    required this.isLoadingMore,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final cs = Theme.of(context).colorScheme;
    final entries = <Object>[];
    DateTime? currentDay;
    var headerAdded = false;
    for (final session in classes) {
      final start = session.startDateTime;
      final day = start == null
          ? null
          : DateTime(start.year, start.month, start.day);
      if (day != null && day != currentDay) {
        currentDay = day;
        final count = classes.where((c) {
          final s = c.startDateTime;
          return s != null && DateTime(s.year, s.month, s.day) == day;
        }).length;
        entries.add((day, count));
        headerAdded = true;
      }
      entries.add(session);
    }

    return ListView.builder(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: entries.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: EdgeInsets.only(top: 8, bottom: headerAdded ? 0 : 8),
            child: Text(
              strings.text(
                en: '${classes.length}${hasMore ? '+' : ''} classes',
                vi: '${classes.length}${hasMore ? '+' : ''} lớp phù hợp',
              ),
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
            ),
          );
        }
        if (index == entries.length + 1) {
          return isLoadingMore
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                )
              : const SizedBox.shrink();
        }
        final entry = entries[index - 1];
        if (entry is (DateTime, int)) {
          final (day, count) = entry;
          return Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 8),
            child: Semantics(
              header: true,
              child: Text(
                '${classDayHeader(day, strings)} · ${strings.text(en: '$count classes', vi: '$count lớp')}'
                    .toUpperCase(),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
          );
        }
        final session = entry as ClassSession;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ClassCompactTile(
            session: session,
            onTap: () => onTap(session),
          ),
        );
      },
    );
  }
}
