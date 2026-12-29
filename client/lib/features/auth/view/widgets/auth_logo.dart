import 'package:flutter/material.dart';

/// Logo EConnect (anh da co san goc bo tron), co theo chieu cao man hinh.
class AuthLogo extends StatelessWidget {
  final double heightFraction;
  final double minHeight;
  final double maxHeight;

  const AuthLogo({
    super.key,
    this.heightFraction = 0.11,
    this.minHeight = 72,
    this.maxHeight = 96,
  });

  @override
  Widget build(BuildContext context) {
    final size = (MediaQuery.of(context).size.height * heightFraction).clamp(
      minHeight,
      maxHeight,
    );
    return Image.asset(
      'assets/images/logo.png',
      height: size,
      width: size,
      semanticLabel: 'EConnect',
    );
  }
}
