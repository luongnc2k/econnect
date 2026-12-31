import 'dart:async';

import 'package:client/core/failure/failure.dart';
import 'package:client/core/providers/current_user_notifier.dart';
import 'package:client/features/auth/model/user_model.dart';
import 'package:client/features/notifications/model/app_notification.dart';
import 'package:client/features/notifications/model/notification_live_event.dart';
import 'package:client/features/notifications/model/notifications_page.dart';
import 'package:client/features/notifications/repositories/notifications_live_repository.dart';
import 'package:client/features/notifications/repositories/notifications_local_repository.dart';
import 'package:client/features/notifications/repositories/notifications_remote_repository.dart';
import 'package:client/features/notifications/view/screens/notifications_screen.dart';
import 'package:client/features/notifications/viewmodel/notifications_controller.dart';
import 'package:client/core/localization/app_language.dart';
import 'package:client/core/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

import '../localized_test_utils.dart';

void main() {
  testWidgets(
    'delete all clears notifications, unread count, pagination, and cache',
    (tester) async {
      final fakeRemote = _FakeNotificationsRemoteRepository()
        ..page = NotificationsPage(
          items: [
            _sampleNotification(id: 'notification-1', isRead: false),
            _sampleNotification(id: 'notification-2', isRead: true),
          ],
          nextCursor: 'next-page',
          hasMore: true,
        )
        ..unreadCount = 1;
      final fakeLocal = _FakeNotificationsLocalRepository();
      final fakeLive = _FakeNotificationsLiveRepository();

      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWithValue(_sampleCurrentUser()),
          notificationsRemoteRepositoryProvider.overrideWithValue(fakeRemote),
          notificationsLocalRepositoryProvider.overrideWithValue(fakeLocal),
          notificationsLiveRepositoryProvider.overrideWithValue(fakeLive),
        ],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SizedBox.shrink(),
        ),
      );

      final controller = container.read(
        notificationsControllerProvider.notifier,
      );
      container.read(notificationsControllerProvider);
      await tester.pump();
      await tester.pump();

      expect(
        container.read(notificationsControllerProvider).notifications,
        hasLength(2),
      );
      expect(container.read(notificationsControllerProvider).unreadCount, 1);
      expect(container.read(notificationsControllerProvider).hasMore, isTrue);
      expect(
        container.read(notificationsControllerProvider).nextCursor,
        'next-page',
      );

      final failure = await controller.deleteAllNotifications();

      expect(failure, isNull);
      expect(fakeRemote.deleteAllCalls, 1);
      expect(fakeLocal.clearedUserIds, ['teacher-1']);
      expect(
        container.read(notificationsControllerProvider).notifications,
        isEmpty,
      );
      expect(container.read(notificationsControllerProvider).unreadCount, 0);
      expect(container.read(notificationsControllerProvider).hasMore, isFalse);
      expect(
        container.read(notificationsControllerProvider).nextCursor,
        isNull,
      );
      expect(
        container.read(notificationsControllerProvider).isDeletingAll,
        isFalse,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump();
    },
  );

  testWidgets('delete selected removes only chosen notifications', (
    tester,
  ) async {
    final fakeRemote = _FakeNotificationsRemoteRepository()
      ..page = NotificationsPage(
        items: [
          _sampleNotification(id: 'n-1', isRead: false),
          _sampleNotification(id: 'n-2', isRead: true),
          _sampleNotification(id: 'n-3', isRead: false),
        ],
        nextCursor: null,
        hasMore: false,
      )
      ..unreadCount = 2;
    final container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(_sampleCurrentUser()),
        notificationsRemoteRepositoryProvider.overrideWithValue(fakeRemote),
        notificationsLocalRepositoryProvider.overrideWithValue(
          _FakeNotificationsLocalRepository(),
        ),
        notificationsLiveRepositoryProvider.overrideWithValue(
          _FakeNotificationsLiveRepository(),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SizedBox.shrink(),
      ),
    );
    container.read(notificationsControllerProvider);
    await tester.pump();
    await tester.pump();

    final failure = await container
        .read(notificationsControllerProvider.notifier)
        .deleteNotifications({'n-1', 'n-2'});

    expect(failure, isNull);
    expect(fakeRemote.deletedSelections.single.toSet(), {'n-1', 'n-2'});
    final state = container.read(notificationsControllerProvider);
    expect(state.notifications.map((n) => n.id), ['n-3']);
    expect(state.unreadCount, 1);
    expect(state.isDeletingSelected, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump();
  });

  testWidgets('user can select notifications and delete them, or swipe one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final fakeRemote = _FakeNotificationsRemoteRepository()
      ..page = NotificationsPage(
        items: [
          _sampleNotification(id: 'n-1', isRead: false, type: 'other'),
          _sampleNotification(id: 'n-2', isRead: true, type: 'other'),
          _sampleNotification(id: 'n-3', isRead: true, type: 'other'),
        ],
        nextCursor: null,
        hasMore: false,
      )
      ..unreadCount = 1;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appLocaleProvider.overrideWith(() => _ViLocale()),
          currentUserProvider.overrideWithValue(_sampleCurrentUser()),
          notificationsRemoteRepositoryProvider.overrideWithValue(fakeRemote),
          notificationsLocalRepositoryProvider.overrideWithValue(
            _FakeNotificationsLocalRepository(),
          ),
          notificationsLiveRepositoryProvider.overrideWithValue(
            _FakeNotificationsLiveRepository(),
          ),
        ],
        child: MaterialApp(
          locale: testLocale,
          supportedLocales: testSupportedLocales,
          localizationsDelegates: testLocalizationsDelegates,
          theme: AppTheme.lightThemeMode,
          home: const NotificationsScreen(),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Title n-1'), findsOneWidget);

    // Nhan giu de vao che do chon, chon them mot thong bao roi xoa
    await tester.longPress(find.text('Title n-1'));
    await tester.pump();
    expect(find.text('Đã chọn 1'), findsOneWidget);
    await tester.tap(find.text('Title n-2'));
    await tester.pump();
    expect(find.text('Đã chọn 2'), findsOneWidget);

    await tester.tap(find.byKey(notificationDeleteSelectedKey));
    await tester.pumpAndSettle();
    expect(find.text('Xóa 2 thông báo đã chọn?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Xóa'));
    await tester.pumpAndSettle();

    expect(fakeRemote.deletedSelections.single.toSet(), {'n-1', 'n-2'});
    expect(find.text('Title n-1'), findsNothing);
    expect(find.text('Title n-2'), findsNothing);
    expect(find.text('Đã chọn 2'), findsNothing);
    expect(find.text('Đã xóa 2 thông báo.'), findsOneWidget);

    // Vuot sang trai de xoa mot thong bao
    await tester.drag(find.text('Title n-3'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(fakeRemote.deletedSelections.last, ['n-3']);
    expect(find.text('Title n-3'), findsNothing);
  });

  testWidgets(
    'notifications polling stops after live connect and resumes as fallback after disconnect',
    (tester) async {
      final fakeRemote = _FakeNotificationsRemoteRepository();
      final fakeLocal = _FakeNotificationsLocalRepository();
      final fakeLive = _FakeNotificationsLiveRepository();
      final firstConnection = _TestNotificationsLiveConnection();
      fakeLive.enqueueConnection(firstConnection);
      fakeLive.enqueueFailure();

      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWithValue(_sampleCurrentUser()),
          notificationsRemoteRepositoryProvider.overrideWithValue(fakeRemote),
          notificationsLocalRepositoryProvider.overrideWithValue(fakeLocal),
          notificationsLiveRepositoryProvider.overrideWithValue(fakeLive),
        ],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SizedBox.shrink(),
        ),
      );

      container.read(notificationsControllerProvider);
      await tester.pump();
      await tester.pump();

      expect(fakeRemote.pageCalls, 1);
      expect(fakeRemote.unreadCountCalls, 1);
      expect(fakeLive.connectCalls, 1);
      expect(
        container.read(notificationsControllerProvider).liveConnected,
        isTrue,
      );

      await tester.pump(const Duration(seconds: 46));
      await tester.pump();

      expect(fakeRemote.pageCalls, 1);
      expect(fakeRemote.unreadCountCalls, 1);

      await firstConnection.disconnect();
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();

      expect(
        container.read(notificationsControllerProvider).liveConnected,
        isFalse,
      );
      expect(fakeLive.connectCalls, greaterThanOrEqualTo(2));
      expect(fakeRemote.pageCalls, 1);

      await tester.pump(const Duration(seconds: 46));
      await tester.pump();

      expect(fakeRemote.pageCalls, 2);
      expect(fakeRemote.unreadCountCalls, 2);

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump();
    },
  );
}

class _ViLocale extends AppLocaleNotifier {
  @override
  Locale build() => const Locale('vi');
}

UserModel _sampleCurrentUser() {
  return UserModel(
    id: 'teacher-1',
    email: 'teacher@example.com',
    fullName: 'Tutor Demo',
    role: 'teacher',
    isActive: true,
    token: 'token-123',
  );
}

AppNotification _sampleNotification({
  required String id,
  required bool isRead,
  String type = 'payout_updated',
}) {
  return AppNotification(
    id: id,
    type: type,
    title: 'Title $id',
    body: 'Body $id',
    data: const {},
    isRead: isRead,
    createdAt: DateTime(2026, 1, 1),
  );
}

class _FakeNotificationsRemoteRepository extends NotificationsRemoteRepository {
  int pageCalls = 0;
  int unreadCountCalls = 0;
  int deleteAllCalls = 0;
  final List<List<String>> deletedSelections = [];
  NotificationsPage page = const NotificationsPage(
    items: [],
    nextCursor: null,
    hasMore: false,
  );
  int unreadCount = 0;
  Either<AppFailure, int> deleteAllResult = const Right(0);

  @override
  Future<Either<AppFailure, NotificationsPage>> getNotificationsPage({
    required String token,
    int limit = 20,
    String? cursor,
    String? notificationType,
    bool unreadOnly = false,
  }) async {
    pageCalls += 1;
    return Right(page);
  }

  @override
  Future<Either<AppFailure, int>> getUnreadCount({
    required String token,
  }) async {
    unreadCountCalls += 1;
    return Right(unreadCount);
  }

  @override
  Future<Either<AppFailure, int>> deleteSelected({
    required String token,
    required List<String> ids,
  }) async {
    deletedSelections.add(ids);
    return Right(ids.length);
  }

  @override
  Future<Either<AppFailure, int>> deleteAll({required String token}) async {
    deleteAllCalls += 1;
    return deleteAllResult;
  }
}

class _FakeNotificationsLocalRepository extends NotificationsLocalRepository {
  final List<String> clearedUserIds = [];

  @override
  Future<List<AppNotification>> getCachedNotifications(String userId) async {
    return const [];
  }

  @override
  Future<int?> getCachedUnreadCount(String userId) async {
    return null;
  }

  @override
  Future<void> saveInbox(
    String userId, {
    required List<AppNotification> notifications,
    required int unreadCount,
  }) async {}

  @override
  Future<void> clearInbox(String userId) async {
    clearedUserIds.add(userId);
  }
}

class _FakeNotificationsLiveRepository extends NotificationsLiveRepository {
  final List<Either<AppFailure, NotificationsLiveConnection>> _connectResults =
      [];
  int connectCalls = 0;

  void enqueueConnection(_TestNotificationsLiveConnection connection) {
    _connectResults.add(Right(connection.connection));
  }

  void enqueueFailure([String message = 'Live connect failed']) {
    _connectResults.add(Left(AppFailure(message)));
  }

  @override
  Future<Either<AppFailure, NotificationsLiveConnection>> connect({
    required String token,
  }) async {
    connectCalls += 1;
    if (_connectResults.isEmpty) {
      return Left(AppFailure('Live connect failed'));
    }
    return _connectResults.removeAt(0);
  }
}

class _TestNotificationsLiveConnection {
  final StreamController<NotificationLiveEvent> _controller =
      StreamController<NotificationLiveEvent>.broadcast();

  late final NotificationsLiveConnection connection =
      NotificationsLiveConnection(
        events: _controller.stream,
        close: () async {
          if (!_controller.isClosed) {
            await _controller.close();
          }
        },
      );

  Future<void> disconnect() async {
    if (!_controller.isClosed) {
      await _controller.close();
    }
  }
}
