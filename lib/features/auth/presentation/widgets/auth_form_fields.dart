import 'package:flutter/material.dart';

import '../../../../shared/extensions/build_context_x.dart';

/// Email field shared by the sign-in and sign-up forms.
///
/// Only the differing platform hints are parameters; label, icon and
/// keyboard type stay in one place so the two forms cannot drift.
final class AuthEmailField extends StatelessWidget {
  const AuthEmailField({
    super.key,
    required this.controller,
    required this.validator,
    this.autofillHints,
    this.textInputAction = TextInputAction.next,
    this.autocorrect = true,
    this.enableSuggestions = true,
  });

  final TextEditingController controller;
  final String? Function(String?) validator;
  final Iterable<String>? autofillHints;
  final TextInputAction textInputAction;
  final bool autocorrect;
  final bool enableSuggestions;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: context.l10n.emailAddress,
        prefixIcon: const Icon(Icons.mail_outline),
      ),
      keyboardType: TextInputType.emailAddress,
      autofillHints: autofillHints,
      autocorrect: autocorrect,
      enableSuggestions: enableSuggestions,
      textInputAction: textInputAction,
      validator: validator,
    );
  }
}

/// Password field with the shared visibility toggle.
///
/// [helperText] is used by sign-up to state the rule up front; sign-in
/// leaves it null. The toggle is owned by the caller so each page keeps
/// its own obscure state.
final class AuthPasswordField extends StatelessWidget {
  const AuthPasswordField({
    super.key,
    required this.controller,
    required this.obscure,
    required this.onToggleObscure,
    required this.validator,
    this.helperText,
    this.autofillHints,
    this.textInputAction = TextInputAction.next,
    this.onFieldSubmitted,
    this.autocorrect = true,
    this.enableSuggestions = true,
  });

  final TextEditingController controller;
  final bool obscure;
  final VoidCallback onToggleObscure;
  final String? Function(String?) validator;
  final String? helperText;
  final Iterable<String>? autofillHints;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onFieldSubmitted;
  final bool autocorrect;
  final bool enableSuggestions;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: l.password,
        prefixIcon: const Icon(Icons.lock_outline),
        helperText: helperText,
        suffixIcon: IconButton(
          tooltip: l.passwordVisibility,
          onPressed: onToggleObscure,
          icon: Icon(obscure ? Icons.visibility_off : Icons.visibility),
        ),
      ),
      obscureText: obscure,
      autofillHints: autofillHints,
      autocorrect: autocorrect,
      enableSuggestions: enableSuggestions,
      textInputAction: textInputAction,
      onFieldSubmitted: onFieldSubmitted,
      validator: validator,
    );
  }
}
