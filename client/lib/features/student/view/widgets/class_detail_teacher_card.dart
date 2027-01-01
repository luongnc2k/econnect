import 'package:client/core/localization/app_language.dart';
import 'package:client/core/theme/status_colors.dart';
import 'package:flutter/material.dart';

class ClassDetailTeacherCard extends StatelessWidget {
  final String name;
  final String? avatarUrl;
  final double? rating;
  final int? sessionCount;
  final VoidCallback? onTap;

  const ClassDetailTeacherCard({
    super.key,
    required this.name,
    this.avatarUrl,
    this.rating,
    this.sessionCount,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';

    return Material(
      color: cs.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: context.status.success.container,
                backgroundImage: avatarUrl != null && avatarUrl!.isNotEmpty
                    ? NetworkImage(avatarUrl!)
                    : null,
                child: avatarUrl == null || avatarUrl!.isEmpty
                    ? Text(
                        initial,
                        style: TextStyle(
                          color: context.status.success.fg,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        ...List.generate(
                          5,
                          (i) => Icon(
                            Icons.star_rounded,
                            size: 12,
                            color: i < (rating ?? 0).floor()
                                ? const Color(0xFFFCC419)
                                : cs.outlineVariant,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Text(
                          [
                            if (rating != null) strings.ratingText(rating!),
                            if (sessionCount != null)
                              strings.sessionsTaughtText(sessionCount!),
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: cs.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
