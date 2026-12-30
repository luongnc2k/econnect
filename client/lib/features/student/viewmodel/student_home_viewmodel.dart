import 'package:client/core/providers/current_user_notifier.dart';
import 'package:client/features/student/model/class_session.dart';
import 'package:client/features/student/model/student_home_state.dart';
import 'package:client/features/student/repositories/student_remote_repository.dart';
import 'package:client/features/student/viewmodel/class_data_version.dart';
import 'package:client/testing/manual_test_mocks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart' show Left, Right;

const _allClassesCategory = 'Tất cả';

/// So lop toi da trang chu tai mot lan.
const homeClassLimit = 60;

final studentHomeViewModelProvider =
    NotifierProvider<StudentHomeViewModel, StudentHomeState>(
      StudentHomeViewModel.new,
    );

class StudentHomeViewModel extends Notifier<StudentHomeState> {
  @override
  StudentHomeState build() {
    final user = ref.watch(currentUserProvider);
    ref.listen(classDataVersionProvider, (_, _) => refresh());
    final initialClasses = ManualTestMocks.enabled
        ? ManualTestMocks.mockClasses
        : const <ClassSession>[];
    if (user != null) {
      Future.microtask(() => _loadHomeData(user.token));
    }
    return StudentHomeState(
      classes: initialClasses,
      teachers: ManualTestMocks.enabled
          ? ManualTestMocks.mockTeachers
          : const [],
      categories: _buildCategories(initialClasses),
      selectedCategory: _allClassesCategory,
      isLoading: user != null,
    );
  }

  Future<void> _loadHomeData(String token) async {
    await Future.wait([
      _loadClasses(token),
      _loadFeaturedTeachers(token),
      _loadMyClasses(token),
    ]);
  }

  Future<void> _loadMyClasses(String token) async {
    final result = await ref
        .read(studentRemoteRepositoryProvider)
        .getRegisteredClasses(token);
    if (result case Right(value: final classes)) {
      state = state.copyWith(myClasses: classes, error: state.error);
    }
  }

  Future<void> _loadClasses(
    String token, {
    String? topic,
    List<String>? preservedCategories,
  }) async {
    state = state.copyWith(isLoading: true, error: null);
    final repo = ref.read(studentRemoteRepositoryProvider);
    // Trang chu tu chia hang (sap dien ra, sap du, cuoi tuan, theo chu de)
    // tu mot lan goi, nen lay nhieu lop hon mot trang.
    final result = await repo.getUpcomingClasses(
      token,
      topic: topic,
      limit: homeClassLimit,
    );
    switch (result) {
      case Left(value: final failure):
        if (ManualTestMocks.enabled) {
          final mockClasses = ManualTestMocks.mockClasses;
          state = state.copyWith(
            isLoading: false,
            classes: mockClasses,
            categories: preservedCategories ?? _buildCategories(mockClasses),
            error: null,
            teachers: ManualTestMocks.mockTeachers,
          );
          return;
        }
        state = state.copyWith(isLoading: false, error: failure.message);
      case Right(value: final classes):
        final resolvedClasses = classes.isEmpty && ManualTestMocks.enabled
            ? ManualTestMocks.mockClasses
            : classes;
        final categories =
            preservedCategories ?? _buildCategories(resolvedClasses);
        final selectedCategory = categories.contains(state.selectedCategory)
            ? state.selectedCategory
            : _allClassesCategory;
        state = state.copyWith(
          isLoading: false,
          classes: resolvedClasses,
          categories: categories,
          selectedCategory: selectedCategory,
        );
    }
  }

  Future<void> _loadFeaturedTeachers(String token) async {
    final repo = ref.read(studentRemoteRepositoryProvider);
    final result = await repo.getFeaturedTeachers(token, limit: 5);
    switch (result) {
      case Left():
        if (ManualTestMocks.enabled) {
          state = state.copyWith(teachers: ManualTestMocks.mockTeachers);
        }
      case Right(value: final teachers):
        state = state.copyWith(
          teachers: teachers.isEmpty && ManualTestMocks.enabled
              ? ManualTestMocks.mockTeachers
              : teachers,
        );
    }
  }

  Future<void> refresh() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    await _loadHomeData(user.token);
  }

  void selectCategory(String category) {
    state = state.copyWith(selectedCategory: category);
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final topic = category == _allClassesCategory ? null : category;
    _loadClasses(
      user.token,
      topic: topic,
      preservedCategories: topic == null ? null : state.categories,
    );
  }

  List<String> _buildCategories(List<ClassSession> classes) {
    final uniqueTopics = <String>{};
    for (final session in classes) {
      for (final tag in session.tags) {
        final trimmed = tag.trim();
        if (trimmed.isNotEmpty) {
          uniqueTopics.add(trimmed);
        }
      }
    }
    return [_allClassesCategory, ...uniqueTopics];
  }
}
