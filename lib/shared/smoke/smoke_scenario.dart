import 'package:go_router/go_router.dart';

import '../../features/admin/presentation/cubit/admin_cubit.dart';
import '../../features/admin/presentation/cubit/admin_low_stock_cubit.dart';

/// One observable outcome of a smoke-scenario step.
///
/// Scenarios report [SmokeCheck]s instead of printing free-form text so
/// the harness can render a uniform, greppable PASS/FAIL summary.
class SmokeCheck {
  const SmokeCheck(this.name, {required this.ok});

  /// Short snake_case identifier, stable across runs.
  final String name;

  /// Whether the expectation held. Checks should pass on any environment
  /// unless a contract is genuinely broken.
  final bool ok;
}

/// Everything a scenario may touch, captured before the first async gap so
/// no BuildContext is ever used across awaits.
class SmokeContext {
  const SmokeContext({
    required this.router,
    required this.log,
    required this.pump,
    required this.adminCubit,
    required this.lowStockCubit,
  });

  /// The app's real router — scenarios navigate through actual routes, so
  /// dead ends and guard behavior are exercised, not bypassed.
  final GoRouter router;

  /// Emits a greppable `[SMOKE]` line to logcat (and the harness buffer).
  final Future<void> Function(String message) log;

  /// Real-async settle: long enough for route animations and RPCs on a
  /// slow device. Not a frame pump — the device does its own rendering.
  final Future<void> Function([Duration duration]) pump;

  /// App-scope cubits captured at harness start.
  final AdminCubit adminCubit;
  final AdminLowStockCubit lowStockCubit;
}

/// A scenario receives a [SmokeContext] and reports [SmokeCheck]s.
typedef SmokeScenario = Future<List<SmokeCheck>> Function(SmokeContext ctx);
