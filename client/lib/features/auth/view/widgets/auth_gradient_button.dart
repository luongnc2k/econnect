import 'package:flutter/material.dart';

/// Nut chinh cua man hinh auth. Ten giu nguyen cho code cu; giao dien la nut
/// mau chinh (theme) thay cho gradient truoc day.
class AuthGradientButton extends StatelessWidget {
  final String buttonText;
  final VoidCallback onTap;
  const AuthGradientButton({
    super.key,
    required this.buttonText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(onPressed: onTap, child: Text(buttonText)),
    );
  }
}
