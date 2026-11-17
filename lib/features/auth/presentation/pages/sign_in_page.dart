import 'package:flutter/material.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/error/result.dart';
import '../../../../core/utils/email_validator.dart';
import '../../../../shared/components/brand_logo.dart';
import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/responsive_shell.dart';
import '../../../../shared/components/stitch/stitch_primary_cta.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../../../shared/services/oauth_service.dart';
import '../auth_failure_listener.dart';
import '../cubit/auth_cubit.dart';
import 'sign_up_page.dart' show passwordValidator;

class SignInPage extends StatefulWidget {
  const SignInPage({super.key, this.oauthService});

  /// [OAuthService] resolved at the composition root (audit
  /// 2026-09-13: no build-time GetIt probe). Null (tests without the
  /// bean registered) degrades to the oauthUnavailable message.
  final OAuthService? oauthService;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  /// Resolves the post-login destination.
  ///
  /// The router issues `/sign-in?redirect=<path>` when an auth-required
  /// route is blocked (e.g. checkout). Honor it so users return to what
  /// they were doing instead of landing on Home. Only same-app absolute
  /// paths are accepted — protocol-relative (`//host`) and external URLs
  /// fall back to `/home`.
  String _redirectTarget(BuildContext context) {
    final raw = GoRouterState.of(context).uri.queryParameters['redirect'];
    if (raw == null || !raw.startsWith('/') || raw.startsWith('//')) {
      return Routes.home;
    }
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final redirectTarget = _redirectTarget(context);
    return Scaffold(
      body: ResponsiveShell(
        maxWidth: 560,
        child: BlocListener<AuthCubit, AuthState>(
          listener: (context, state) {
            if (state.isAuthenticated) {
              hapticSuccess();
              context.go(redirectTarget);
            } else if (state.status == AuthStatus.failure) {
              // Code-first copy (audit 2026-09-19, sweep part 32) — one
              // shared implementation since the 2026-09-21 dedupe.
              showAuthFailure(context, state);
            }
          },
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.all(24),
            child: Form(
              key: _formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 32),
                  const Center(child: BrandLogo.lockup(height: 88)),
                  const SizedBox(height: 16),
                  Text(l.welcomeBack,
                      style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  Text(l.signInSubtitle,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 32),
                  TextFormField(
                    controller: _emailCtrl,
                    decoration: InputDecoration(
                      labelText: l.emailAddress,
                      prefixIcon: const Icon(Icons.mail_outline),
                    ),
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    autocorrect: false,
                    enableSuggestions: false,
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
                      suffixIcon: IconButton(
                        tooltip: l.passwordVisibility,
                        onPressed: () => setState(() => _obscure = !_obscure),
                        icon: Icon(
                            _obscure ? Icons.visibility_off : Icons.visibility),
                      ),
                    ),
                    obscureText: _obscure,
                    autofillHints: const [AutofillHints.password],
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _submit(),
                    // Unified 8-char rule: the sign-up constant is the
                    // source (imported above), not a page-local literal.
                    validator: (v) => passwordValidator(v,
                        tooShortMessage: l.passwordTooShort),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: () => context.push(Routes.forgotPassword),
                      child: Text(l.forgotPassword),
                    ),
                  ),
                  const SizedBox(height: 24),
                  BlocBuilder<AuthCubit, AuthState>(
                    builder: (context, state) {
                      return StitchPrimaryCta(
                        label: l.signIn,
                        loading: state.isLoading,
                        onPressed: _submit,
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(child: Divider()),
                      Padding(
                        padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: 16),
                        child: Text(l.orLabel,
                            style: Theme.of(context).textTheme.labelSmall),
                      ),
                      const Expanded(child: Divider()),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // §15: social sign-in. Providers must be enabled in the
                  // Supabase dashboard; failures map to a friendly message
                  // instead of dead buttons.
                  OutlinedButton.icon(
                    onPressed: () => _signInWith(OAuthProvider.google),
                    icon: const Icon(Icons.g_mobiledata),
                    label: Text(l.continueWithGoogle),
                  ),
                  if (Theme.of(context).platform == TargetPlatform.iOS) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => _signInWith(OAuthProvider.apple),
                      icon: const Icon(Icons.apple),
                      label: Text(l.signInWithApple),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(l.dontHaveAccount),
                      TextButton(
                        onPressed: () => context.push(Routes.signUp),
                        child: Text(l.signUp),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  OutlinedButton(
                    onPressed: () => context.go(Routes.home),
                    child: Text(l.continueAsGuest),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _signInWith(OAuthProvider provider) async {
    final messenger = ScaffoldMessenger.of(context);
    final oauth = widget.oauthService;
    if (oauth == null) {
      messenger.showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(context.l10n.oauthUnavailable)));
      return;
    }
    final result = await oauth.signIn(provider);
    if (!mounted) return;
    switch (result) {
      case Success():
        break; // auth stream drives navigation
      case Failure(:final error):
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text((error.code ?? error.message) == kOAuthCancelled
              ? context.l10n.oauthCancelled
              : context.l10n.oauthUnavailable),
        ));
    }
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      context.read<AuthCubit>().signIn(
            email: _emailCtrl.text.trim(),
            password: _passwordCtrl.text,
          );
    }
  }
}
