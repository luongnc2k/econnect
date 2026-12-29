/// Dieu kien tim/loc/sap xep danh sach buoi hoc (tab Buoi hoc).
enum ClassSort { soonest, priceAsc, ratingDesc, almostFull }

enum ClassTimeOfDay { morning, afternoon, evening }

enum ClassDatePreset { all, today, tomorrow, weekend, custom }

class ClassBrowseQuery {
  final String keyword;
  final Set<String> topics;
  final Set<String> levels;
  final Set<ClassTimeOfDay> times;
  final Set<String> districts;
  final int? priceMin;
  final int? priceMax;
  final bool hideFull;
  final ClassSort sort;
  final ClassDatePreset datePreset;
  final DateTime? customDate;

  const ClassBrowseQuery({
    this.keyword = '',
    this.topics = const {},
    this.levels = const {},
    this.times = const {},
    this.districts = const {},
    this.priceMin,
    this.priceMax,
    this.hideFull = false,
    this.sort = ClassSort.soonest,
    this.datePreset = ClassDatePreset.all,
    this.customDate,
  });

  /// So nhom loc dang bat trong bang Bo loc (khong tinh tu khoa, ngay, sap xep).
  int get activeFilterCount =>
      (topics.isNotEmpty ? 1 : 0) +
      (levels.isNotEmpty ? 1 : 0) +
      (times.isNotEmpty ? 1 : 0) +
      (districts.isNotEmpty ? 1 : 0) +
      (priceMin != null || priceMax != null ? 1 : 0) +
      (hideFull ? 1 : 0);

  ClassBrowseQuery copyWith({
    String? keyword,
    Set<String>? topics,
    Set<String>? levels,
    Set<ClassTimeOfDay>? times,
    Set<String>? districts,
    int? Function()? priceMin,
    int? Function()? priceMax,
    bool? hideFull,
    ClassSort? sort,
    ClassDatePreset? datePreset,
    DateTime? Function()? customDate,
  }) {
    return ClassBrowseQuery(
      keyword: keyword ?? this.keyword,
      topics: topics ?? this.topics,
      levels: levels ?? this.levels,
      times: times ?? this.times,
      districts: districts ?? this.districts,
      priceMin: priceMin != null ? priceMin() : this.priceMin,
      priceMax: priceMax != null ? priceMax() : this.priceMax,
      hideFull: hideFull ?? this.hideFull,
      sort: sort ?? this.sort,
      datePreset: datePreset ?? this.datePreset,
      customDate: customDate != null ? customDate() : this.customDate,
    );
  }

  /// Bo cac dieu kien trong bang Bo loc, giu tu khoa, ngay va sap xep.
  ClassBrowseQuery clearFilters() => ClassBrowseQuery(
    keyword: keyword,
    sort: sort,
    datePreset: datePreset,
    customDate: customDate,
  );

  /// Khoang ngay (gio Viet Nam) theo lua chon nhanh.
  ({DateTime? from, DateTime? to}) dateRange(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    switch (datePreset) {
      case ClassDatePreset.all:
        return (from: null, to: null);
      case ClassDatePreset.today:
        return (from: today, to: today);
      case ClassDatePreset.tomorrow:
        final tomorrow = today.add(const Duration(days: 1));
        return (from: tomorrow, to: tomorrow);
      case ClassDatePreset.weekend:
        final daysToSaturday = (DateTime.saturday - today.weekday) % 7;
        final saturday = today.add(Duration(days: daysToSaturday));
        final sunday = today.weekday == DateTime.sunday
            ? today
            : saturday.add(const Duration(days: 1));
        return (
          from: today.weekday == DateTime.sunday ? today : saturday,
          to: sunday,
        );
      case ClassDatePreset.custom:
        final day = customDate;
        if (day == null) return (from: null, to: null);
        final picked = DateTime(day.year, day.month, day.day);
        return (from: picked, to: picked);
    }
  }

  Map<String, String> toQueryParameters({DateTime? now}) {
    final params = <String, String>{};
    final trimmed = keyword.trim();
    if (trimmed.isNotEmpty) params['q'] = trimmed;
    if (topics.isNotEmpty) params['topic'] = topics.join(',');
    if (levels.isNotEmpty) params['level'] = levels.join(',');
    if (times.isNotEmpty) {
      params['time_of_day'] = times.map((t) => t.name).join(',');
    }
    if (districts.isNotEmpty) params['district'] = districts.join(',');
    if (priceMin != null) params['price_min'] = '$priceMin';
    if (priceMax != null) params['price_max'] = '$priceMax';
    if (hideFull) params['hide_full'] = 'true';
    params['sort'] = switch (sort) {
      ClassSort.soonest => 'soonest',
      ClassSort.priceAsc => 'price_asc',
      ClassSort.ratingDesc => 'rating_desc',
      ClassSort.almostFull => 'almost_full',
    };
    final range = dateRange(now ?? DateTime.now());
    if (range.from != null) params['date_from'] = _isoDate(range.from!);
    if (range.to != null) params['date_to'] = _isoDate(range.to!);
    return params;
  }

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

class TopicCount {
  final String name;
  final int count;

  const TopicCount({required this.name, required this.count});
}

class ClassFilterOptions {
  final List<TopicCount> topics;
  final List<String> districts;
  final List<String> levels;

  const ClassFilterOptions({
    this.topics = const [],
    this.districts = const [],
    this.levels = const ['beginner', 'intermediate', 'advanced'],
  });

  factory ClassFilterOptions.fromMap(Map<String, dynamic> map) {
    return ClassFilterOptions(
      topics: [
        for (final item in (map['topics'] as List<dynamic>? ?? const []))
          TopicCount(
            name: (item as Map<String, dynamic>)['name'].toString(),
            count: (item['count'] as num).toInt(),
          ),
      ],
      districts: [
        for (final item in (map['districts'] as List<dynamic>? ?? const []))
          item.toString(),
      ],
      levels: [
        for (final item
            in (map['levels'] as List<dynamic>? ??
                const ['beginner', 'intermediate', 'advanced']))
          item.toString(),
      ],
    );
  }
}
