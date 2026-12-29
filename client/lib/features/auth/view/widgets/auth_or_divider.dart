import 'package:flutter/material.dart';

/// Duong ke "hoac" giua nut chinh va nut dang nhap Google.
class AuthOrDivider extends StatelessWidget {
  final String label;
  const AuthOrDivider({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      children: [
        const Expanded(child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(label, style: TextStyle(fontSize: 13, color: color)),
        ),
        const Expanded(child: Divider()),
      ],
    );
  }
}
