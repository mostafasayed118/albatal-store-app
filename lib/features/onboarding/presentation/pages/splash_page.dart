import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../shared/components/app_image.dart';
import '../../../../shared/components/brand_logo.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../../../shared/services/logger.dart';
import '../../../../shared/services/remote_config_service.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/utils/app_durations.dart';
import '../cubit/onboarding_cubit.dart';
import '../cubit/onboarding_state.dart';

class SplashPage extends StatefulWidget {
  const SplashPage({super.key, this.remoteConfig});

  /// §13: remote config gate, resolved at the composition root. Null
  /// (tests without the bean registered) skips the gate entirely.
  final RemoteConfigService? remoteConfig;

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _logoOpacity;
  late final Animation<Offset> _logoOffset;

  /// Platform "reduce motion": skip the logo animation and the 350ms
  /// navigation delay so the app opens immediately (Task 5). Read from the
  /// platform in initState and from MediaQuery in didChangeDependencies
  /// (an inherited widget cannot be consulted during initState).
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _logoOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, .72, curve: Curves.easeOut),
    );
    _logoOffset = Tween<Offset>(
      begin: const Offset(0, .08),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, .72, curve: Curves.easeOutCubic),
    ));
    _controller.forward();
    context.read<OnboardingCubit>().resolveDestination();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && !_reduceMotion) {
      _reduceMotion = true;
      _controller.duration = Duration.zero;
      if (_controller.isAnimating) _controller.stop();
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _openDestination(OnboardingDestination destination) async {
    if (!mounted) return;
    // §13: remote config gate (injected at the composition root).
    // Failures degrade to defaults — the app never boot-blocks on
    // config availability.
    final config = widget.remoteConfig;
    if (config != null) {
      // Bounded wait: a slow/unreachable config endpoint must not hold
      // the user on splash — defaults apply and the gate is advisory.
      try {
        await config.refresh().timeout(AppDurations.splashConfigRefreshTimeout);
      } on TimeoutException {
        Log.w('remote config refresh timed out; using defaults');
      }
      if (!mounted) return;
      if (config.maintenanceMode) {
        if (!mounted) return;
        context.go(Routes.maintenance);
        return;
      }
      if (await config.updateRequired()) {
        if (!mounted) return;
        context.go(Routes.updateRequired);
        return;
      }
    }
    if (!mounted) return;
    // T12A: an inbound deep link may have replaced this route while the
    // splash stayed mounted through the transition. Only the splash's own
    // destination may navigate while the splash is still the current
    // location; otherwise `go(home)` would discard the link.
    final location =
        GoRouter.of(context).routerDelegate.currentConfiguration.uri.path;
    if (location != Routes.splash) return;
    context.go(destination == OnboardingDestination.home
        ? Routes.home
        : Routes.onboarding);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return BlocListener<OnboardingCubit, OnboardingState>(
      listenWhen: (previous, current) =>
          previous.destination != current.destination &&
          current.destination != null,
      listener: (_, state) {
        Future<void>.delayed(
            _reduceMotion ? Duration.zero : const Duration(milliseconds: 350),
            () {
          if (mounted && state.destination != null) {
            _openDestination(state.destination!);
          }
        });
      },
      child: BlocBuilder<OnboardingCubit, OnboardingState>(
        builder: (context, state) => Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      AppColors.primary,
                      colorScheme.primaryContainer,
                      AppColors.darkOnPrimary,
                      AppColors.primary,
                    ],
                    stops: const [0, .35, .7, 1],
                  ),
                ),
              ),
              Opacity(
                opacity: .16,
                child: AppImage(
                  source: 'assets/images/onboarding/fabric-texture.svg',
                  fit: BoxFit.cover,
                  colorFilter: ColorFilter.mode(
                      colorScheme.secondary, BlendMode.overlay),
                ),
              ),
              Center(
                child: FadeTransition(
                  opacity: _logoOpacity,
                  child: SlideTransition(
                    position: _logoOffset,
                    // P2-14: the lockup height follows the available
                    // space instead of a fixed 240dp that overflowed
                    // the centered column on short screens (landscape,
                    // small phones). 240dp remains the design size on
                    // tall phones; width is handled by BoxFit.contain
                    // inside BrandLogo.
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final scaled = constraints.maxHeight * .35;
                        final logoHeight = scaled > 240
                            ? 240.0
                            : (scaled < 96 ? 96.0 : scaled);
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            BrandLogo.lockup(
                              height: logoHeight,
                              tone: BrandLogoTone.onDark,
                            ),
                            const SizedBox(height: 24),
                            Container(
                              width: 48,
                              height: 4,
                              decoration: BoxDecoration(
                                color: colorScheme.secondary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
              if (state.status == OnboardingStatus.failure)
                PositionedDirectional(
                  bottom: 40,
                  start: 32,
                  end: 32,
                  child: FilledButton(
                    onPressed:
                        context.read<OnboardingCubit>().resolveDestination,
                    style: FilledButton.styleFrom(
                      backgroundColor: colorScheme.secondary,
                      foregroundColor: colorScheme.onSecondary,
                    ),
                    child: Text(context.l10n.retry),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
