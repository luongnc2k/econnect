import 'package:client/core/localization/app_language.dart';
import 'package:client/core/localization/language_controls.dart';
import 'package:client/core/providers/theme_notifier.dart';
import 'package:client/features/notifications/view/widgets/notification_bell_button.dart';
import 'package:client/features/notifications/viewmodel/notifications_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class HomeHeaderWidget extends ConsumerWidget {
  final String? greeting;
  final String userName;
  final String? avatarUrl;
  final VoidCallback? onNotificationTap;
  final VoidCallback? onAvatarTap;

  const HomeHeaderWidget({
    super.key,
    this.greeting,
    required this.userName,
    this.avatarUrl,
    this.onNotificationTap,
    this.onAvatarTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final unreadCount = ref.watch(unreadNotificationsCountProvider);
    final strings = ref.watch(appStringsProvider);

    return Row(
      children: [
        Semantics(
          button: onAvatarTap != null,
          label: strings.text(en: 'My profile', vi: 'Hồ sơ của tôi'),
          excludeSemantics: true,
          child: InkWell(
            onTap: onAvatarTap,
            customBorder: const CircleBorder(),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: CircleAvatar(
                radius: 22,
                backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                backgroundImage: avatarUrl != null && avatarUrl!.isNotEmpty
                    ? NetworkImage(avatarUrl!)
                    : null,
                child: avatarUrl == null || avatarUrl!.isEmpty
                    ? Icon(
                        Icons.person,
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                        size: 24,
                      )
                    : null,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                greeting ?? strings.morningGreeting,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                userName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: isDark
              ? strings.text(en: 'Light mode', vi: 'Giao diện sáng')
              : strings.text(en: 'Dark mode', vi: 'Giao diện tối'),
          onPressed: () =>
              ref.read(themeModeProvider.notifier).toggle(brightness),
          icon: Icon(
            isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
          ),
        ),
        const LanguageMenuButton(),
        NotificationBellButton(
          unreadCount: unreadCount,
          onPressed: onNotificationTap,
        ),
      ],
    );
  }
}
