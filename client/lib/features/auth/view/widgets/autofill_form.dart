import 'package:flutter/material.dart';

/// Form dang nhap/dang ky: gom cac o vao mot AutofillGroup de trinh quan ly
/// mat khau dien va luu duoc ca email lan mat khau.
class AutofillForm extends StatelessWidget {
  final GlobalKey<FormState> formKey;
  final Widget child;

  const AutofillForm({super.key, required this.formKey, required this.child});

  @override
  Widget build(BuildContext context) {
    return AutofillGroup(
      child: Form(key: formKey, child: child),
    );
  }
}
