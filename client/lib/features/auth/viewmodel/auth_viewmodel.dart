import 'package:client/core/failure/failure.dart';
import 'package:client/core/localization/app_language.dart';
import 'package:client/core/providers/current_user_notifier.dart';
import 'package:client/features/auth/model/user_model.dart';
import 'package:client/features/auth/repositories/auth_local_repository.dart';
import 'package:client/features/auth/repositories/auth_remote_repository.dart';
import 'package:client/features/profile/viewmodel/my_profile_viewmodel.dart';
import 'package:fpdart/fpdart.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'auth_viewmodel.g.dart';

/// Server tra 428 khi dang nhap bang email chua xac minh.
const emailNotVerifiedStatusCode = 428;

/// Loi dang nhap: email chua xac minh, man dang nhap chuyen sang nhap ma.
class EmailNotVerifiedError {
  final String email;
  final String message;

  const EmailNotVerifiedError({required this.email, required this.message});

  @override
  String toString() => message;
}

// Web OAuth client ID cua project econnect-vht, truyen qua --dart-define.
const _googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

@riverpod
class AuthViewModel extends _$AuthViewModel {
  late AuthRemoteRepository _authRemoteRepository;
  late AuthLocalRepository _authLocalRepository;
  late CurrentUserNotifier _currentUserNotifier;

  @override
  AsyncValue<UserModel>? build() {
    _authRemoteRepository = ref.watch(authRemoteRepositoryProvider);
    _authLocalRepository = ref.watch(authLocalRepositoryProvider);
    _currentUserNotifier = ref.watch(currentUserProvider.notifier);
    return null;
  }

  Future<void> initSharedPreferences() async {
    await _authLocalRepository.init();
  }

  Future<void> signUpUser({
    required String name,
    required String email,
    required String password,
    required String role,
    String? bankName,
    String? bankBin,
    String? bankAccountNumber,
    String? bankAccountHolder,
  }) async {
    state = const AsyncValue.loading();
    final res = await _authRemoteRepository.signup(
      name: name,
      email: email,
      password: password,
      role: role,
      bankName: bankName,
      bankBin: bankBin,
      bankAccountNumber: bankAccountNumber,
      bankAccountHolder: bankAccountHolder,
    );

    switch (res) {
      case Left(value: final l):
        state = AsyncValue.error(l.message, StackTrace.current);
      case Right(value: final r):
        state = AsyncValue.data(r);
    }
  }

  Future<void> loginUser({
    required String email,
    required String password,
  }) async {
    state = const AsyncValue.loading();
    final res = await _authRemoteRepository.login(
      email: email,
      password: password,
    );

    switch (res) {
      case Left(value: final l) when l.statusCode == emailNotVerifiedStatusCode:
        state = AsyncValue.error(
          EmailNotVerifiedError(email: email, message: l.message),
          StackTrace.current,
        );
      case Left(value: final l):
        state = AsyncValue.error(l.message, StackTrace.current);
      case Right(value: final r):
        await _loginSuccess(r);
    }
  }

  Future<void> loginWithGoogle({String? role, bool allowSignup = false}) async {
    state = const AsyncValue.loading();
    try {
      final googleSignIn = GoogleSignIn(
        serverClientId: _googleServerClientId.isEmpty
            ? null
            : _googleServerClientId,
        scopes: const ['email', 'profile'],
      );
      await googleSignIn.signOut();
      final account = await googleSignIn.signIn();
      if (account == null) {
        state = null;
        return;
      }
      final auth = await account.authentication;
      final idToken = auth.idToken;
      if (idToken == null || idToken.isEmpty) {
        final strings = ref.read(appStringsProvider);
        state = AsyncValue.error(
          AppFailure(
            strings.text(
              en: 'Could not get Google id_token',
              vi: 'Không lấy được Google id_token',
            ),
          ).message,
          StackTrace.current,
        );
        return;
      }

      final res = await _authRemoteRepository.loginWithGoogle(
        idToken: idToken,
        role: role,
        allowSignup: allowSignup,
      );

      switch (res) {
        case Left(value: final l):
          state = AsyncValue.error(l.message, StackTrace.current);
        case Right(value: final r):
          await _loginSuccess(r);
      }
    } catch (e) {
      final strings = ref.read(appStringsProvider);
      state = AsyncValue.error(
        strings.text(
          en: 'Google sign-in failed: $e',
          vi: 'Đăng nhập Google thất bại: $e',
        ),
        StackTrace.current,
      );
    }
  }

  Future<AsyncValue<UserModel>?> _loginSuccess(UserModel user) async {
    ref.read(myProfileViewModelProvider.notifier).clearProfile();
    _authLocalRepository.setToken(user.token);
    _authLocalRepository.setUser(user);
    _currentUserNotifier.addUser(user);
    await ref.read(myProfileViewModelProvider.notifier).fetchMyProfile();
    return state = AsyncValue.data(user);
  }

  Future<void> getData() async {
    final token = _authLocalRepository.getToken();
    if (token == null) {
      ref.read(myProfileViewModelProvider.notifier).clearProfile();
      state = null;
      return;
    }

    // Khôi phục từ cache NGAY LẬP TỨC trước khi gọi API
    // Tránh trường hợp !ref.mounted sau await khiến user bị reset
    final cached = _authLocalRepository.getUser();
    if (cached != null) {
      _getDataSuccess(cached.copyWith(token: token));
    } else {
      state = const AsyncValue.loading();
    }

    // Validate token với server
    final res = await _authRemoteRepository.getCurrentUserData(token);
    if (!ref.mounted) return;

    switch (res) {
      case Left(value: final l):
        if (l.isAuthError) {
          // Server xác nhận user không tồn tại hoặc token invalid → clear session
          _authLocalRepository.clearSession();
          _currentUserNotifier.addUser(null);
          ref.read(myProfileViewModelProvider.notifier).clearProfile();
          state = null;
        }
      // Network error → giữ nguyên cache nếu đã restore
      case Right(value: final r):
        _getDataSuccess(r);
        await ref.read(myProfileViewModelProvider.notifier).fetchMyProfile();
    }
  }

  AsyncValue<UserModel> _getDataSuccess(UserModel user) {
    _authLocalRepository.setUser(user);
    _currentUserNotifier.addUser(user);
    return state = AsyncValue.data(user);
  }

  void logout() {
    _authLocalRepository.clearSession();
    _currentUserNotifier.addUser(null);
    ref.read(myProfileViewModelProvider.notifier).clearProfile();
    state = null;
  }
}
