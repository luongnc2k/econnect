import 'package:client/core/localization/app_language.dart';
import 'package:flutter/material.dart';

class CustomField extends StatefulWidget {
  final String hintText;
  final TextEditingController controller;
  final bool isObscureText;
  final String? requiredMessage;

  /// Nhan hien phia tren o nhap. Bo trong thi chi hien hint.
  final String? label;
  final IconData? prefixIcon;
  final TextInputType? keyboardType;

  /// Goi y cho trinh quan ly mat khau/tu dien (WCAG 1.3.5).
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onFieldSubmitted;
  final TextCapitalization textCapitalization;

  const CustomField({
    super.key,
    required this.hintText,
    required this.controller,
    this.isObscureText = false,
    this.requiredMessage,
    this.label,
    this.prefixIcon,
    this.keyboardType,
    this.autofillHints,
    this.textInputAction,
    this.onFieldSubmitted,
    this.textCapitalization = TextCapitalization.none,
  });

  @override
  State<CustomField> createState() => _CustomFieldState();
}

class _CustomFieldState extends State<CustomField> {
  late bool _obscured = widget.isObscureText;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final field = TextFormField(
      controller: widget.controller,
      keyboardType: widget.keyboardType,
      autofillHints: widget.autofillHints,
      textInputAction: widget.textInputAction,
      onFieldSubmitted: widget.onFieldSubmitted,
      textCapitalization: widget.textCapitalization,
      autocorrect: !widget.isObscureText,
      enableSuggestions: !widget.isObscureText,
      decoration: InputDecoration(
        hintText: widget.hintText,
        prefixIcon: widget.prefixIcon == null
            ? null
            : Icon(widget.prefixIcon, size: 20),
        suffixIcon: widget.isObscureText
            ? IconButton(
                onPressed: () => setState(() => _obscured = !_obscured),
                tooltip: _obscured
                    ? strings.text(en: 'Show password', vi: 'Hiện mật khẩu')
                    : strings.text(en: 'Hide password', vi: 'Ẩn mật khẩu'),
                icon: Icon(
                  _obscured
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 20,
                ),
              )
            : null,
      ),
      obscureText: _obscured,
      validator: (val) {
        if (val!.trim().isEmpty) {
          return widget.requiredMessage ?? "${widget.hintText} is missing!";
        }
        return null;
      },
    );
    if (widget.label == null) return field;
    // Gop nhan voi o nhap de trinh doc man hinh doc "Email, o nhap".
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.label!,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          field,
        ],
      ),
    );
  }
}
