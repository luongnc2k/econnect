import 'package:client/core/localization/app_language.dart';
import 'package:flutter/material.dart';

class SearchBarWidget extends StatelessWidget {
  /// Chieu cao toi thieu; o gian ra khi nguoi dung phong to chu.
  static const double height = 48;

  final TextEditingController? controller;
  final String? hintText;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTap;
  final VoidCallback? onFilterTap;
  final bool readOnly;

  const SearchBarWidget({
    super.key,
    this.controller,
    this.hintText,
    this.onChanged,
    this.onTap,
    this.onFilterTap,
    this.readOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final effectiveHintText =
        hintText ??
        strings.text(
          en: 'Search classes, tutors...',
          vi: 'Tìm kiếm lớp học, giảng viên...',
        );

    final cs = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: height),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Icon(Icons.search, size: 20, color: cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              onTap: onTap,
              readOnly: readOnly,
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: 15, color: cs.onSurface),
              decoration: InputDecoration(
                hintText: effectiveHintText,
                hintStyle: TextStyle(fontSize: 15, color: cs.onSurfaceVariant),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          if (onFilterTap != null) ...[
            Container(width: 1, height: 20, color: cs.outlineVariant),
            IconButton(
              tooltip: strings.text(en: 'Filters', vi: 'Bộ lọc'),
              onPressed: onFilterTap,
              icon: const Icon(Icons.tune_rounded),
              color: cs.onSurfaceVariant,
            ),
          ] else
            const SizedBox(width: 12),
        ],
      ),
    );
  }
}
