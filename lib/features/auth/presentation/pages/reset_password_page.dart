import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/components/stitch/stitch_primary_cta.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';
import '../auth_failure_listener.dart';
import '../cubit/auth_cubit.dart';
import 'sign_up_page.dart' show signUpPasswordValidator;

class ResetPasswordPage extends StatefulWidget {
  const ResetPasswordPage({super.key});

  @override
  State<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends State<ResetPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscure = true;

  /// The recovery link signs the user in before this page opens, so an
  /// authenticated state alone is not a submitted password. The listener
  /// only acknowledges/leaves once this page actually submitted.
  bool _submitted = false;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ResponsiveScaffold(
      maxWidth: 560,
      body: BlocListener<AuthCubit, AuthState>(
        listener: (context, state) {
          if (_submitted && state.isAuthenticated) {
            showConfirmation(context, l.passwordUpdated);
            context.go(Routes.home);
          } else if (state.status == AuthStatus.failure) {
            _submitted = false;
            // Code-first copy — shared since the 2026-09-21 dedupe.
            showAuthFailure(context, state);
          }
        },
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 16),
                Center(
                  child: Chip(
                    avatar: const Icon(Icons.verified_user_outlined),
                    label: Text(l.security),
                  ),
                ),
                const SizedBox(height: 16),
                const Center(child: Icon(Icons.key, size: 48)),
                const SizedBox(height: 16),
                Text(l.resetPassword,
                    style: Theme.of(context).textTheme.headlineMedium,
                    textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(l.resetPasswordSubtitle, textAlign: TextAlign.center),
                const SizedBox(height: 32),
                TextFormField(
                  controller: _passwordCtrl,
                  decoration: InputDecoration(
                    labelText: l.newPassword,
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: l.password,
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                          _obscure ? Icons.visibility_off : Icons.visibility),
                    ),
                  ),
                  obscureText: _obscure,
                  textInputAction: TextInputAction.next,
                  // New passwords must meet the sign-up rule (length plus
                  // letter and digit), not the legacy sign-in rule.
                  validator: (v) => signUpPasswordValidator(
                    v,
                    tooShortMessage: l.passwordTooShort,
                    tooWeakMessage: l.passwordWeak,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(l.passwordStrength,
                        style: Theme.of(context).textTheme.labelSmall),
                    const SizedBox(width: 8),
                    Text(l.passwordStrong,
                        style: Theme.of(context).textTheme.labelSmall),
                  ],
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
                  validator: (v) =>
                      v != _passwordCtrl.text ? l.passwordsDoNotMatch : null,
                ),
                const SizedBox(height: 24),
                BlocBuilder<AuthCubit, AuthState>(
                  builder: (context, state) {
                    return StitchPrimaryCta(
                      label: l.resetPassword,
                      loading: state.isLoading,
                      onPressed: _submit,
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      _submitted = true;
      context.read<AuthCubit>().updatePassword(_passwordCtrl.text);
    }
  }
}
