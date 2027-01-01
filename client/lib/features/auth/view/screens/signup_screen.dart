// ignore_for_file: avoid_print

import 'package:client/core/constants/legal_links.dart';
import 'package:client/core/localization/app_language.dart';
import 'package:client/core/localization/language_controls.dart';
import 'package:client/core/router/app_router.dart';
import 'package:client/core/utils.dart';
import 'package:client/features/auth/view/widgets/auth_gradient_button.dart';
import 'package:client/features/auth/view/widgets/auth_logo.dart';
import 'package:client/features/auth/view/widgets/auth_or_divider.dart';
import 'package:client/features/auth/view/widgets/autofill_form.dart';
import 'package:client/features/auth/view/widgets/auth_scroll_body.dart';
import 'package:client/features/auth/view/widgets/custom_field.dart';
import 'package:client/features/auth/view/widgets/google_sign_in_button.dart';
import 'package:client/features/auth/viewmodel/auth_viewmodel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  final nameController = TextEditingController();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final formKey = GlobalKey<FormState>();
  String selectedRole = 'student';
  bool acceptedTerms = false;

  @override
  void dispose() {
    nameController.dispose();
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = ref.watch(
      authViewModelProvider.select((val) => val?.isLoading == true),
    );
    final strings = ref.watch(appStringsProvider);

    ref.listen(authViewModelProvider, (_, next) {
      next?.when(
        data: (data) {
          if (!mounted) return;
          // When Google sign-up returns a token, the router redirects itself.
          if (data.token.isNotEmpty) return;
          showSnackBar(context, strings.accountCreated);
          if (!data.emailVerified) {
            context.go(AppRoutes.verifyEmailFor(data.email));
            return;
          }
          context.go(AppRoutes.login);
        },
        error: (error, st) {
          if (!mounted) return;
          showSnackBar(context, error.toString());
        },
        loading: () {},
      );
    });

    return Scaffold(
      body: AuthScrollBody(
        isLoading: isLoading,
        child: AutofillForm(
          formKey: formKey,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Align(
                alignment: Alignment.centerRight,
                child: LanguageSelector(),
              ),
              const SizedBox(height: 12),
              const AuthLogo(
                heightFraction: 0.09,
                minHeight: 64,
                maxHeight: 80,
              ),

              const SizedBox(height: 20),

              Text(
                strings.signupTitle,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),

              const SizedBox(height: 6),

              Text(
                strings.signupSubtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),

              const SizedBox(height: 24),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _RoleCard(
                      label: strings.studentRole,
                      description: strings.text(
                        en: 'Find and join classes',
                        vi: 'Tìm và tham gia lớp',
                      ),
                      icon: Icons.menu_book_outlined,
                      selected: selectedRole == 'student',
                      onTap: () => setState(() => selectedRole = 'student'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _RoleCard(
                      label: strings.teacherRole,
                      description: strings.text(
                        en: 'Open classes and teach',
                        vi: 'Mở lớp và giảng dạy',
                      ),
                      icon: Icons.groups_outlined,
                      selected: selectedRole == 'teacher',
                      onTap: () => setState(() => selectedRole = 'teacher'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              CustomField(
                label: strings.name,
                hintText: 'Nguyễn Văn A',
                autofillHints: const [AutofillHints.name],
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.words,
                controller: nameController,
                requiredMessage: strings.requiredField(strings.name),
              ),
              const SizedBox(height: 14),
              CustomField(
                label: strings.email,
                hintText: 'ban@email.com',
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.next,
                controller: emailController,
                requiredMessage: strings.requiredField(strings.email),
              ),
              const SizedBox(height: 14),
              CustomField(
                label: strings.password,
                hintText: strings.text(
                  en: 'At least 8 characters',
                  vi: 'Tối thiểu 8 ký tự',
                ),
                controller: passwordController,
                isObscureText: true,
                autofillHints: const [AutofillHints.newPassword],
                textInputAction: TextInputAction.done,
                requiredMessage: strings.requiredField(strings.password),
              ),
              const SizedBox(height: 16),
              _TermsConsent(
                accepted: acceptedTerms,
                onChanged: (value) => setState(() => acceptedTerms = value),
              ),
              const SizedBox(height: 16),
              AuthGradientButton(
                buttonText: strings.signUp,
                onTap: () async {
                  if (!acceptedTerms) {
                    showSnackBar(context, _termsRequiredMessage(strings));
                    return;
                  }
                  if (formKey.currentState!.validate()) {
                    TextInput.finishAutofillContext();
                    await ref
                        .read(authViewModelProvider.notifier)
                        .signUpUser(
                          name: nameController.text.trim(),
                          email: emailController.text.trim(),
                          password: passwordController.text,
                          role: selectedRole,
                        );
                  } else {
                    showSnackBar(context, strings.missingFields);
                  }
                },
              ),
              if (GoogleSignInButton.isSupported) ...[
                const SizedBox(height: 14),
                AuthOrDivider(
                  label: strings.text(en: 'or', vi: 'hoặc'),
                ),
                const SizedBox(height: 14),
                GoogleSignInButton(
                  label: strings.googleSignUp,
                  onTap: () async {
                    if (!acceptedTerms) {
                      showSnackBar(context, _termsRequiredMessage(strings));
                      return;
                    }
                    await ref
                        .read(authViewModelProvider.notifier)
                        .loginWithGoogle(role: selectedRole, allowSignup: true);
                  },
                ),
              ],
              const SizedBox(height: 24),
              TextButton(
                onPressed: () => context.go(AppRoutes.login),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                child: Text.rich(
                  TextSpan(
                    text: strings.alreadyHaveAccount,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w400,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    children: [
                      TextSpan(
                        text: strings.signIn,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  final String label;
  final String description;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _RoleCard({
    required this.label,
    required this.description,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? scheme.primaryContainer : scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outline,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: selected
                        ? scheme.primary
                        : scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color: selected ? scheme.onPrimary : scheme.secondary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _termsRequiredMessage(AppStrings strings) => strings.text(
  en: 'Please agree to the Terms of use and Privacy policy.',
  vi: 'Vui lòng đồng ý với Điều khoản sử dụng và Chính sách bảo mật.',
);

const signupTermsCheckboxKey = Key('signup-terms-checkbox');

/// Dong y Dieu khoan su dung va Chinh sach bao mat truoc khi tao tai khoan.
class _TermsConsent extends StatelessWidget {
  final bool accepted;
  final ValueChanged<bool> onChanged;

  const _TermsConsent({required this.accepted, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final cs = Theme.of(context).colorScheme;
    final linkStyle = TextStyle(
      color: cs.primary,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Checkbox(
          key: signupTermsCheckboxKey,
          value: accepted,
          semanticLabel: strings.text(
            en: 'I agree to the Terms of use and Privacy policy',
            vi: 'Tôi đồng ý với Điều khoản sử dụng và Chính sách bảo mật',
          ),
          onChanged: (value) => onChanged(value ?? false),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(
              children: [
                GestureDetector(
                  onTap: () => onChanged(!accepted),
                  child: Text(
                    strings.text(en: 'I agree to the ', vi: 'Tôi đồng ý với '),
                  ),
                ),
                InkWell(
                  onTap: () => LegalLinks.open(LegalLinks.terms),
                  child: Text(
                    strings.text(en: 'Terms of use', vi: 'Điều khoản sử dụng'),
                    style: linkStyle,
                  ),
                ),
                Text(strings.text(en: ' and ', vi: ' và ')),
                InkWell(
                  onTap: () => LegalLinks.open(LegalLinks.privacy),
                  child: Text(
                    strings.text(
                      en: 'Privacy policy',
                      vi: 'Chính sách bảo mật',
                    ),
                    style: linkStyle,
                  ),
                ),
                const Text('.'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
