import 'package:flutter/material.dart';

import '../../../../shared/components/app_card.dart';
import '../../../../shared/extensions/build_context_x.dart';

/// Cart promo-code entry (screen 15, item 7). Accepts any non-empty code as a
/// local selection and never computes a discount: the server confirms the
/// amount when the order is placed, so the summary totals stay authoritative.
final class CartPromoField extends StatefulWidget {
  const CartPromoField({super.key});

  @override
  State<CartPromoField> createState() => CartPromoFieldState();
}

final class CartPromoFieldState extends State<CartPromoField> {
  final _controller = TextEditingController();
  String? _appliedCode;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _apply() {
    final code = _controller.text.trim();
    if (code.isEmpty) return;
    setState(() => _appliedCode = code);
  }

  void _remove() {
    setState(() {
      _controller.clear();
      _appliedCode = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return AppCard(
      child: Padding(
        padding:
            const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('cartPromoField'),
              controller: _controller,
              readOnly: _appliedCode != null,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: l.promoCodeLabel,
                hintText: l.promoCodeLabel,
                isDense: true,
                suffixIcon: _appliedCode == null
                    ? IconButton(
                        key: const ValueKey('cartPromoApply'),
                        tooltip: l.couponApply,
                        icon: const Icon(Icons.check),
                        onPressed: _apply,
                      )
                    : IconButton(
                        key: const ValueKey('cartPromoRemove'),
                        tooltip: l.couponRemove,
                        icon: const Icon(Icons.close),
                        onPressed: _remove,
                      ),
              ),
            ),
            if (_appliedCode != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(top: 8),
                child: Text(
                  '${l.couponApplied} ($_appliedCode)',
                  style: TextStyle(color: scheme.primary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
