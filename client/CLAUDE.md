# client/ — Flutter app

## Commands

```bash
cd client
flutter pub get
flutter pub run build_runner build --delete-conflicting-outputs   # after changing @riverpod providers
dart analyze                                                      # lint (flutter_lints), run in CI
flutter test
flutter test test/login_screen_test.dart
```

Run-time config is passed via `--dart-define`:
- `SERVER_URL`: backend base URL. If omitted, `lib/core/constants/server_constant.dart` defaults to `10.0.2.2:8000` on the Android emulator, infers it from the browser origin on web, else `127.0.0.1:8000`. **Required for release builds.** Production: `https://econnect-server-327836936974.asia-southeast1.run.app`.
- `GOOGLE_SERVER_CLIENT_ID`: Web OAuth client ID for Google Sign-In (`serverClientId`).
- `FCM_*`: Firebase push config. `scripts/run-dev.sh` reads them from `.env.fcm` (copy from `.env.fcm.example`).
- `ENABLE_MANUAL_TEST_MOCKS=true`: enables mocks in `lib/testing/manual_test_mocks.dart`.

Release builds come from `.github/workflows/build-app.yml` (Run workflow on GitHub): Windows zip, Android APK + AAB signed with the upload key from GitHub secrets, unsigned iOS. App ID / bundle ID: `vn.econnect.app`. `android/key.properties` (gitignored) enables release signing locally; without it Gradle signs with the debug key.

## Layout

Feature-first under `lib/`:
- `core/`: theme, router (`router/app_router.dart`), network (`network/dio_provider.dart`), providers (`current_user_notifier.dart`), localization, shared widgets, constants.
- `features/<feature>/{model,repositories,viewmodel,view}` for `admin` (khiếu nại, chi trả lỗi), `auth`, `home`, `notifications`, `payments`, `profile`, `schedule`, `search`, `student`, `tutor`. Most have a `README.md` describing the flow; read it first.
- Tests are flat in `test/` and named after the screen or unit (`<thing>_test.dart`). Widget tests wrap in helpers from `test/localized_test_utils.dart`.

Large screens (grep before reading): `profile/view/screens/edit_my_profile_screen.dart`, `tutor/view/screens/create_class_screen.dart`, `student/view/screens/class_detail_screen.dart`, `notifications/view/screens/notifications_screen.dart`.

## Architecture notes

- **State:** Riverpod, mostly `@riverpod` code-gen (`*.g.dart` files are committed; never edit them by hand). `pubspec.lock` is gitignored, so Riverpod packages are pinned exactly (3.2.1 / annotation 4.0.2 / generator 4.0.3) to match the committed generated code, and CI pins Flutter 3.44.9. Upgrading Riverpod (3.3+ changed `runBuild` to return `WhenComplete`) requires re-running build_runner.
- **HTTP:** shared `Dio` from `core/network/dio_provider.dart`; the auth repository uses `package:http` directly. Repositories return `Either<AppFailure, T>` (`fpdart`), which viewmodels unwrap.
- **Auth:** token in `SharedPreferences` under `x-auth-token`, sent as the `x-auth-token` header. `main.dart` restores the session through `GET /auth/`. Global user is `CurrentUserNotifier`. Google sign-in uses `POST /auth/google` (not supported on Windows).
- **Routing:** `go_router`, all routes in `core/router/app_router.dart`. See `docs/routing.md` before adding screens.
- **Notifications:** REST inbox (cursor pagination) + WebSocket (`/notifications/ws?token=...`, platform transports via conditional imports `*_io.dart` / `*_web.dart` / `*_stub.dart`) + FCM push (not on Windows).
- **Design:** light theme by default. Brand tokens (navy `#13233A`, primary `#1E5EDB`, green `#6CC04A`, status colors) live in `core/theme/app_pallete.dart`; component styles in `core/theme/theme.dart`. Prefer `Theme.of(context).colorScheme` over hard-coded colors. Follows the system light/dark setting by default (user override saved in SharedPreferences `theme_mode`). Accessibility target is WCAG 2.2 AA: run `python scripts/check_contrast.py` (also in CI) after changing colors, and give icon-only buttons a `tooltip`. Font Be Vietnam Pro is bundled in `assets/fonts/`. Logo and app icons are rendered from one drawing (navy rounded square, white e, ring, one blue and two green nodes).
- **Localization:** custom `core/localization/app_language.dart`; strings are written inline as `strings.text(en: ..., vi: ...)`.
