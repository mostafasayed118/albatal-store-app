import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/entities/product.dart';
import '../../domain/entities/flash_sale.dart';
import '../../domain/repositories/catalog_repository.dart';
import 'flash_sale_ticker.dart';

/// Flash-sale view state (extracted from `CatalogState`).
final class FlashSaleState extends Equatable {
  const FlashSaleState({
    this.flashSales = const [],
    this.flashProduct,
  });

  /// Active flash sales (T1) — typed domain entities mapped from the
  /// repository; schema knowledge lives in `FlashSaleCodec.fromRow`.
  final List<FlashSale> flashSales;

  /// Product resolved for the first active flash sale when it is not in the
  /// loaded catalog pages. Null means the page uses its normal first-visible
  /// fallback.
  final Product? flashProduct;

  /// Discount label for the first active flash sale (the one the storefront
  /// renders), or the legacy `'-15%'` placeholder when no sale is active.
  String get discountLabel => flashSales.isEmpty
      ? '-${FlashSale.defaultDiscountPct}%'
      : '-${flashSales.first.discountPct}%';

  FlashSale? get activeSale => flashSales.isEmpty ? null : flashSales.first;

  FlashSaleState copyWith({
    List<FlashSale>? flashSales,
    Product? flashProduct,
    bool clearFlashProduct = false,
  }) =>
      FlashSaleState(
        flashSales: flashSales ?? this.flashSales,
        flashProduct:
            clearFlashProduct ? null : (flashProduct ?? this.flashProduct),
      );

  @override
  List<Object?> get props => [flashSales, flashProduct];
}

/// Owner of flash-sale polling, state and countdown (extracted from
/// `CatalogCubit`).
///
/// The 60s refresh poll survives page navigation and dies with this cubit.
/// Countdown ticks flow on [countdown] instead of state, so 1Hz activity can
/// never cause state inequality or rebuilds (audit P3).
final class FlashSaleCubit extends Cubit<FlashSaleState> {
  /// Flash-sale list refresh cadence. Named so tests can reference the
  /// contract instead of re-typing the literal.
  static const pollInterval = Duration(seconds: 60);

  FlashSaleCubit(
    this._repository, {
    DateTime Function()? now,
    Product? Function(String id)? findLoadedProduct,
    Future<Product?> Function(String id)? fetchProduct,
  })  : _now = now ?? DateTime.now,
        _findLoadedProduct = findLoadedProduct,
        _fetchProduct = fetchProduct,
        super(const FlashSaleState()) {
    _ticker = FlashSaleTicker(now: _now);
  }

  final CatalogRepository _repository;

  /// Resolves the hero product from the already-loaded catalog pages first.
  final Product? Function(String id)? _findLoadedProduct;

  /// Falls back to a single repository read for off-page ids.
  final Future<Product?> Function(String id)? _fetchProduct;

  /// Injectable clock so the flash countdown is testable deterministically.
  final DateTime Function() _now;
  late final FlashSaleTicker _ticker;

  /// Countdown ticks on a dedicated broadcast stream: ticks never change
  /// state equality, so no flash listener ever rebuilds from them.
  final _countdown = StreamController<Duration>.broadcast();

  /// Live countdown; single-value events once per second. Emits the initial
  /// remaining value immediately on [startFlashSale], clamps at
  /// `Duration.zero`, and closes with the cubit.
  Stream<Duration> get countdown => _countdown.stream;

  Timer? _pollTimer;

  /// Single-flight guard: poll ticks and retries join the running request
  /// instead of stacking duplicates.
  Future<void>? _loadInFlight;

  /// True once the poll has started; filter/search reloads never restart it.
  bool _started = false;

  /// Loads flash sales once; repeated calls after the first are no-ops.
  /// Used by the catalog's first successful page load.
  Future<void> start() {
    if (_started) return Future<void>.value();
    return loadFlashSales();
  }

  /// Loads active flash sales and starts the refresh poll once.
  Future<void> loadFlashSales() {
    final inFlight = _loadInFlight;
    if (inFlight != null) return inFlight;
    final future = _loadOnce().whenComplete(() {
      _loadInFlight = null;
    });
    _loadInFlight = future;
    return future;
  }

  Future<void> _loadOnce() async {
    if (isClosed) return;
    if (!_started) {
      _started = true;
      _pollTimer = Timer.periodic(
        pollInterval,
        (_) => unawaited(loadFlashSales()),
      );
    }
    final result = await _repository.getActiveFlashSales();
    if (isClosed) return;
    result.when(
      success: (sales) {
        if (sales.isNotEmpty) {
          final first = sales.first;
          if (state.flashProduct?.id != first.productId) {
            unawaited(_resolveFlashProduct(first.productId));
          }
        }
        // Deep-equal polls emit nothing: a 60s refresh must not rebuild every
        // flash listener (and restart the ticker) for an identical payload.
        if (_salesEqual(sales, state.flashSales)) return;
        emit(state.copyWith(
          flashSales: sales,
          clearFlashProduct: sales.isEmpty,
        ));
        if (sales.isNotEmpty) {
          final endsAt = sales.first.endsAt;
          if (endsAt != null) startFlashSale(end: endsAt);
        } else {
          // The sales list emptied on refresh — stop the countdown so the
          // 1Hz ticker stays silent while flashSales is empty.
          _ticker.cancel();
        }
      },
      // Flash sales are non-critical: swallow failures so catalog loading
      // never regresses to error because of a flash fetch.
      failure: (_) {},
    );
  }

  Future<void> _resolveFlashProduct(String id) async {
    final cached = _findLoadedProduct?.call(id);
    if (cached != null) {
      if (state.flashProduct?.id != id) {
        emit(state.copyWith(flashProduct: cached));
      }
      return;
    }
    final fetch = _fetchProduct;
    if (fetch == null) return;
    try {
      final product = await fetch(id);
      if (isClosed || product == null || state.flashProduct?.id == id) return;
      emit(state.copyWith(flashProduct: product));
    } catch (_) {
      // Flash-sale decoration must never break the catalog load.
    }
  }

  /// Starts the flash-sale countdown ending at [end].
  void startFlashSale({required DateTime end}) {
    _ticker.start(end, onTick: _countdown.add);
  }

  @override
  Future<void> close() {
    _ticker.cancel();
    _pollTimer?.cancel();
    unawaited(_countdown.close());
    return super.close();
  }

  /// Element-wise equality for flash polls (covers the empty==empty case too).
  bool _salesEqual(List<FlashSale> a, List<FlashSale> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
