import 'package:client/core/localization/app_language.dart';
import 'package:client/core/providers/current_user_notifier.dart';
import 'package:client/core/router/app_router.dart';
import 'package:client/core/theme/app_pallete.dart';
import 'package:client/core/utils.dart';
import 'package:client/features/search/view/screens/class_search_screen.dart';
import 'package:client/features/search/view/widgets/search_bar_widget.dart';
import 'package:client/features/student/model/class_browse_query.dart';
import 'package:client/features/student/model/class_session.dart';
import 'package:client/features/student/model/class_session_mapper.dart';
import 'package:client/features/student/view/widgets/class_list_items.dart';
import 'package:client/features/student/view/widgets/featured_teacher_list_widget.dart';
import 'package:client/features/student/view/widgets/home_header_widget.dart';
import 'package:client/features/student/view/widgets/section_header_widget.dart';
import 'package:client/features/student/viewmodel/student_home_viewmodel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Trang chu hoc vien: cac hang luot ngang theo ngu canh. Chi hien lop con cho
/// (tru "Lop cua ban hom nay"); danh sach day du o tab Buoi hoc.
class StudentHomeScreen extends ConsumerWidget {
  final VoidCallback? onAvatarTap;
  final VoidCallback? onSearchTap;
  final VoidCallback? onClassesTap;

  const StudentHomeScreen({
    super.key,
    this.onAvatarTap,
    this.onSearchTap,
    this.onClassesTap,
  });

  static const double _sectionSpacing = 20;
  static const int _rowLimit = 10;

  String _greeting(AppStrings strings) {
    final hour = DateTime.now().hour;
    if (hour < 12) return strings.morningGreeting;
    if (hour < 18) return strings.afternoonGreeting;
    return strings.eveningGreeting;
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static bool _isThisWeekend(DateTime d, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final range = const ClassBrowseQuery(
      datePreset: ClassDatePreset.weekend,
    ).dateRange(today);
    final day = DateTime(d.year, d.month, d.day);
    return !day.isBefore(range.from!) && !day.isAfter(range.to!);
  }

  void _openBrowse(WidgetRef ref, ClassBrowseQuery query) {
    ref.read(classBrowseRequestProvider.notifier).request(query);
    onClassesTap?.call();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final state = ref.watch(studentHomeViewModelProvider);
    final strings = ref.watch(appStringsProvider);
    final hPad = responsiveHPad(context);
    final now = ClassSessionMapper.vietnamNow();

    final classes = state.classes;
    final bookable = classes
        .where((c) => !c.isFull && !c.isRegistered)
        .toList();
    // Lay tu lich da dang ky (gom ca lop dang dien ra), khong tu danh sach kham pha.
    final mine = state.myClasses.isNotEmpty
        ? state.myClasses
        : classes.where((c) => c.isRegistered).toList();
    final todayMine = mine
        .where(
          (c) =>
              c.startDateTime != null &&
              _sameDay(c.startDateTime!, now) &&
              (c.endDateTime == null || c.endDateTime!.isAfter(now)),
        )
        .toList();
    final almostFull = bookable.where((c) {
      final left = c.seatsLeft;
      return left != null && left > 0 && left <= 2;
    }).toList();
    final weekend = bookable
        .where(
          (c) =>
              c.startDateTime != null && _isThisWeekend(c.startDateTime!, now),
        )
        .toList();
    final topicCounts = <String, int>{};
    for (final c in classes) {
      final topic = c.topic ?? (c.tags.isNotEmpty ? c.tags.first : null);
      if (topic != null && topic.trim().isNotEmpty) {
        topicCounts[topic] = (topicCounts[topic] ?? 0) + 1;
      }
    }
    void openDetail(ClassSession session) =>
        context.go(AppRoutes.classDetail, extra: session);

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () =>
            ref.read(studentHomeViewModelProvider.notifier).refresh(),
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 0),
                child: HomeHeaderWidget(
                  greeting: _greeting(strings),
                  userName: user?.fullName ?? strings.defaultStudentName,
                  avatarUrl: user?.avatarUrl,
                  onAvatarTap: onAvatarTap,
                  onNotificationTap: () =>
                      context.push(AppRoutes.notifications),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 0),
                child: SearchBarWidget(
                  onTap: onSearchTap,
                  readOnly: true,
                  hintText: strings.searchUsersOrClassCode,
                ),
              ),
            ),
            if (todayMine.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 0),
                  child: _TodayClassBanner(
                    session: todayMine.first,
                    onTap: () => openDetail(todayMine.first),
                  ),
                ),
              ),
            if (state.isLoading)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, _sectionSpacing, 0, 0),
                  child: const _ClassListSkeleton(),
                ),
              )
            else if (state.error != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, _sectionSpacing, hPad, 0),
                  child: _ErrorBanner(
                    message: strings.loadDataError(state.error!),
                  ),
                ),
              )
            else if (bookable.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, _sectionSpacing, hPad, 0),
                  child: _EmptyClasses(message: strings.noUpcomingClasses),
                ),
              )
            else ...[
              _ClassRowSliver(
                title: strings.text(
                  en: 'Coming up near you',
                  vi: 'Sắp diễn ra gần bạn',
                ),
                actionText: strings.seeAll,
                onAction: () => _openBrowse(ref, const ClassBrowseQuery()),
                classes: bookable.take(_rowLimit).toList(),
                onTap: openDetail,
                hPad: hPad,
              ),
              if (almostFull.isNotEmpty)
                _ClassRowSliver(
                  title: strings.text(
                    en: 'Almost full, grab a seat',
                    vi: 'Sắp đủ người, giữ chỗ ngay',
                  ),
                  actionText: strings.seeAll,
                  onAction: () => _openBrowse(
                    ref,
                    const ClassBrowseQuery(
                      sort: ClassSort.almostFull,
                      hideFull: true,
                    ),
                  ),
                  classes: almostFull.take(_rowLimit).toList(),
                  onTap: openDetail,
                  hPad: hPad,
                ),
              if (topicCounts.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      hPad,
                      _sectionSpacing,
                      hPad,
                      0,
                    ),
                    child: _TopicGrid(
                      counts: topicCounts,
                      onTopic: (topic) =>
                          _openBrowse(ref, ClassBrowseQuery(topics: {topic})),
                      onSeeAll: () =>
                          _openBrowse(ref, const ClassBrowseQuery()),
                    ),
                  ),
                ),
              if (weekend.isNotEmpty)
                _ClassRowSliver(
                  title: strings.text(en: 'This weekend', vi: 'Cuối tuần này'),
                  actionText: strings.seeAll,
                  onAction: () => _openBrowse(
                    ref,
                    const ClassBrowseQuery(datePreset: ClassDatePreset.weekend),
                  ),
                  classes: weekend.take(_rowLimit).toList(),
                  onTap: openDetail,
                  hPad: hPad,
                ),
            ],
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, _sectionSpacing, hPad, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionHeaderWidget(
                      title: strings.featuredTeachers,
                      actionText: strings.seeMore,
                      onActionTap: () {},
                    ),
                    const SizedBox(height: 12),
                    FeaturedTeacherListWidget(
                      teachers: state.teachers,
                      onTeacherTap: (teacher) => context.push(
                        AppRoutes.userProfile.replaceFirst(
                          ':userId',
                          teacher.id,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClassRowSliver extends StatelessWidget {
  final String title;
  final String actionText;
  final VoidCallback onAction;
  final List<ClassSession> classes;
  final ValueChanged<ClassSession> onTap;
  final double hPad;

  const _ClassRowSliver({
    required this.title,
    required this.actionText,
    required this.onAction,
    required this.classes,
    required this.onTap,
    required this.hPad,
  });

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(top: StudentHomeScreen._sectionSpacing),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: SectionHeaderWidget(
                title: title,
                actionText: actionText,
                onActionTap: onAction,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 214,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: hPad),
                itemCount: classes.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, index) => ClassFeedCard(
                  session: classes[index],
                  onTap: () => onTap(classes[index]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TodayClassBanner extends StatelessWidget {
  final ClassSession session;
  final VoidCallback onTap;

  const _TodayClassBanner({required this.session, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final start = session.startDateTime;
    // Che do toi: nen navy trung voi nen man hinh, nen nang len mot bac + vien.
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: isDark ? Pallete.navySoft : Pallete.navy,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: isDark
            ? BorderSide(color: Theme.of(context).colorScheme.outlineVariant)
            : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: isDark ? _darkBannerIconBg : Pallete.navySoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.event_available_rounded,
                  color: Pallete.whiteColor,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${strings.text(en: 'Your class today', vi: 'Lớp của bạn hôm nay')}'
                      '${start == null ? '' : ' · ${classTimeLabel(start)}'}',
                      style: const TextStyle(
                        color: Pallete.whiteColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        session.title,
                        session.district ?? session.location,
                      ].where((p) => p.isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFC9D6E8),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: Pallete.whiteColor,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const _darkBannerIconBg = Color(0xFF2A3B55);

class _TopicGrid extends StatelessWidget {
  final Map<String, int> counts;
  final ValueChanged<String> onTopic;
  final VoidCallback onSeeAll;

  const _TopicGrid({
    required this.counts,
    required this.onTopic,
    required this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final cs = Theme.of(context).colorScheme;
    final entries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final shown = entries.take(6).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeaderWidget(
          title: strings.text(en: 'By topic', vi: 'Theo chủ đề'),
          actionText: strings.text(en: 'All topics', vi: 'Tất cả chủ đề'),
          onActionTap: onSeeAll,
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = (constraints.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final entry in shown)
                  SizedBox(
                    width: width,
                    child: Material(
                      color: cs.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: cs.outlineVariant),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => onTopic(entry.key),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.menu_book_outlined,
                                size: 20,
                                color: cs.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  entry.key,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                '${entry.value}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ClassListSkeleton extends StatelessWidget {
  const _ClassListSkeleton();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return SizedBox(
      height: 214,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 3,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, _) => Container(
          width: 220,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;

  const _ErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    );
  }
}

class _EmptyClasses extends StatelessWidget {
  final String message;

  const _EmptyClasses({required this.message});

  @override
  Widget build(BuildContext context) {
    return Text(message);
  }
}
