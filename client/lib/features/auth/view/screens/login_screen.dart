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

const loginForgotPasswordKey = Key('login-forgot-password');

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final formKey = GlobalKey<FormState>();
  bool _handledLoginRoute = false;

  @override
  void dispose() {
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
          if (_handledLoginRoute) {
            return;
          }
          _handledLoginRoute = true;
          context.go(_resolvePostLoginRoute(data.role));
        },
        error: (error, st) {
          if (!mounted) return;
          _handledLoginRoute = false;
          showSnackBar(context, error.toString());
          if (error is EmailNotVerifiedError) {
            context.push(AppRoutes.verifyEmailFor(error.email, resend: true));
          }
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
            children: [
              const Align(
                alignment: Alignment.centerRight,
                child: LanguageSelector(),
              ),

              const SizedBox(height: 12),

              const AuthLogo(),

              const SizedBox(height: 20),

              Text(
                strings.loginTitle,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),

              const SizedBox(height: 6),

              Text(
                strings.loginSubtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),

              const SizedBox(height: 28),

              CustomField(
                label: strings.email,
                hintText: 'ban@email.com',
                prefixIcon: Icons.mail_outline,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.next,
                controller: emailController,
                requiredMessage: strings.requiredField(strings.email),
              ),

              const SizedBox(height: 16),

              CustomField(
                label: strings.password,
                hintText: strings.text(
                  en: 'At least 8 characters',
                  vi: 'Tối thiểu 8 ký tự',
                ),
                prefixIcon: Icons.lock_outline,
                controller: passwordController,
                isObscureText: true,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(strings),
                requiredMessage: strings.requiredField(strings.password),
              ),

              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: loginForgotPasswordKey,
                  onPressed: () => context.push(
                    AppRoutes.forgotPasswordFor(emailController.text.trim()),
                  ),
                  child: Text(
                    strings.text(en: 'Forgot password?', vi: 'Quên mật khẩu?'),
                  ),
                ),
              ),

              const SizedBox(height: 12),

              AuthGradientButton(
                buttonText: strings.signIn,
                onTap: () => _submit(strings),
              ),

              if (GoogleSignInButton.isSupported) ...[
                const SizedBox(height: 14),
                AuthOrDivider(
                  label: strings.text(en: 'or', vi: 'hoặc'),
                ),
                const SizedBox(height: 14),
                GoogleSignInButton(
                  label: strings.googleSignIn,
                  onTap: () async {
                    _handledLoginRoute = false;
                    await ref
                        .read(authViewModelProvider.notifier)
                        .loginWithGoogle();
                  },
                ),
              ],

              const SizedBox(height: 28),

              TextButton(
                onPressed: () => context.push(AppRoutes.signup),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                child: Text.rich(
                  TextSpan(
                    text: strings.dontHaveAccount,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w400,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    children: [
                      TextSpan(
                        text: strings.signUp,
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

  Future<void> _submit(AppStrings strings) async {
    if (formKey.currentState!.validate()) {
      TextInput.finishAutofillContext();
      await ref
          .read(authViewModelProvider.notifier)
          .loginUser(
            email: emailController.text.trim(),
            password: passwordController.text,
          );
    } else {
      showSnackBar(context, strings.missingFields);
    }
  }

  // Thieu tai khoan ngan hang van vao trang chu; chi bi chan khi tao/dang ky lop.
  String _resolvePostLoginRoute(String role) => AppRoutes.homeForRole(role);
}
