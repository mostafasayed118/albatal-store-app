import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/email_validator.dart';
import '../../../../shared/components/brand_logo.dart';
import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/responsive_shell.dart';
import '../../../../shared/components/stitch/stitch_primary_cta.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';
import '../auth_failure_listener.dart';
import '../cubit/auth_cubit.dart';

/// Minimum accepted password length for new accounts (audit S9).
const int minPasswordLength = 8;

/// Password rule for the sign-up form: at least [minPasswordLength]
/// characters.
///
/// Top-level (not a closure) so the rule is unit-testable without a
/// widget tree. [tooShortMessage] carries the localized copy from the
/// page; the fallback exists only so the validator is testable
/// standalone. Returns null when the value is acceptable.
///
/// Length-only on purpose: sign-up is the trust boundary the audit
/// flagged; server (GoTrue floor 8, verified live 2026-09-13) stays
/// authoritative. Sign-in/reset keep accepting legacy credentials.
String? passwordValidator(String? value, {String? tooShortMessage}) =>
    (value == null || value.length < minPasswordLength)
        ? tooShortMessage ??
            'Password must be at least $minPasswordLength characters'
        : null;

/// Password rule for NEW accounts: [passwordValidator] plus at least one
/// letter and one digit (audit 2026-09-14). Length-only passwords like
/// `12345678` or `longenough` are no longer accepted at sign-up.
///
/// Kept separate from [passwordValidator] so legacy credentials still
/// sign in. Returns null when the value is acceptable.
String? signUpPasswordValidator(
  String? value, {
  String? tooShortMessage,
  String? tooWeakMessage,
}) {
  final tooShort = passwordValidator(value, tooShortMessage: tooShortMessage);
  if (tooShort != null) return tooShort;
  final password = value!;
  final hasLetter = password.contains(RegExp(r'[A-Za-z]'));
  final hasDigit = password.contains(RegExp(r'\d'));
  if (!hasLetter || !hasDigit) {
    return tooWeakMessage ??
        'Password must contain at least one letter and one digit';
  }
  return null;
}

class SignUpPage extends StatefulWidget {
  const SignUpPage({super.key});

  @override
  State<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends State<SignUpPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      body: ResponsiveShell(
        maxWidth: 560,
        child: BlocListener<AuthCubit, AuthState>(
          listener: (context, state) {
            if (state.isAuthenticated) {
              hapticSuccess();
              context.go(Routes.home);
            } else if (state.status == AuthStatus.failure) {
              // Code-first copy — shared since the 2026-09-21 dedupe.
              showAuthFailure(context, state);
            } else if (state.status == AuthStatus.unauthenticated) {
              // Email confirmation required
              showConfirmation(context, l.checkEmailToVerify);
              context.go(Routes.signIn);
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 32),
                    const Center(child: BrandLogo.lockup(height: 80)),
                    const SizedBox(height: 16),
                    Text(l.createAccount,
                        style: Theme.of(context).textTheme.headlineMedium),
                    const SizedBox(height: 8),
                    Text(l.createAccountSubtitle,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant)),
                    const SizedBox(height: 32),
                    TextFormField(
                      controller: _nameCtrl,
                      decoration: InputDecoration(
                        labelText: l.fullName,
                        prefixIcon: const Icon(Icons.person_outline),
                      ),
                      textInputAction: TextInputAction.next,
                      validator: (v) => (v == null || v.trim().length < 2)
                          ? l.nameRequired
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _emailCtrl,
                      decoration: InputDecoration(
                        labelText: l.emailAddress,
                        prefixIcon: const Icon(Icons.mail_outline),
                      ),
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      validator: (v) =>
                          emailValidator(v, invalidMessage: l.invalidEmail),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _passwordCtrl,
                      decoration: InputDecoration(
                        labelText: l.password,
                        prefixIcon: const Icon(Icons.lock_outline),
                        // State the full rule up front so the user never has
                        // to learn it from a validation error. Uses the
                        // existing localized too-short copy; the letter+digit
                        // fallback stays English until the next l10n
                        // regen (lib-only scope — no .arb edits in this slice).
                        helperText: l.passwordTooShort,
                        suffixIcon: IconButton(
                          tooltip: l.passwordVisibility,
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(_obscure
                              ? Icons.visibility_off
                              : Icons.visibility),
                        ),
                      ),
                      obscureText: _obscure,
                      textInputAction: TextInputAction.next,
                      validator: (v) => signUpPasswordValidator(
                        v,
                        tooShortMessage: l.passwordTooShort,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _confirmCtrl,
                      decoration: InputDecoration(
                        labelText: l.confirmPassword,
                        prefixIcon: const Icon(Icons.lock_reset_outlined),
                      ),
                      obscureText: _obscure,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      validator: (v) => v != _passwordCtrl.text
                          ? l.passwordsDoNotMatch
                          : null,
                    ),
                    const SizedBox(height: 32),
                    BlocBuilder<AuthCubit, AuthState>(
                      builder: (context, state) {
                        return StitchPrimaryCta(
                          label: l.signUp,
                          loading: state.isLoading,
                          onPressed: _submit,
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(l.alreadyHaveAccount),
                        TextButton(
                          onPressed: () => context.push(Routes.signIn),
                          child: Text(l.signIn),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      context.read<AuthCubit>().signUp(
            email: _emailCtrl.text.trim(),
            password: _passwordCtrl.text,
            fullName: _nameCtrl.text.trim(),
          );
    }
  }
}
