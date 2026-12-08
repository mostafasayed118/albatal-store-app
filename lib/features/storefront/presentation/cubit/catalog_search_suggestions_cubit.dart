import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../shared/utils/app_durations.dart';
import '../../domain/repositories/catalog_repository.dart';

/// Search-suggestion view state (extracted from `CatalogState`).
final class CatalogSearchSuggestionsState extends Equatable {
  const CatalogSearchSuggestionsState({
    this.suggestions = const [],
    this.recentQueries = const [],
  });

  /// Server-side search suggestions for the current query. Empty means the
  /// page falls back to the local name matcher.
  final List<String> suggestions;

  /// Most recent queries, newest first, capped at five.
  final List<String> recentQueries;

  CatalogSearchSuggestionsState copyWith({
    List<String>? suggestions,
    List<String>? recentQueries,
  }) =>
      CatalogSearchSuggestionsState(
        suggestions: suggestions ?? this.suggestions,
        recentQueries: recentQueries ?? this.recentQueries,
      );

  @override
  List<Object?> get props => [suggestions, recentQueries];
}

/// Owner of the catalog search suggestions and recent queries (extracted
/// from `CatalogCubit`).
///
/// Carries the legacy 300ms debounce and generation guard: a slow response
/// for an older query can never overwrite the newest suggestion list. The
/// catalog page-load debounce stays in [CatalogCubit]; both timers start on
/// the same user event and share [AppDurations.searchDebounce], so the
/// observable timing is unchanged.
final class CatalogSearchSuggestionsCubit
    extends Cubit<CatalogSearchSuggestionsState> {
  CatalogSearchSuggestionsCubit(this._repository)
      : super(const CatalogSearchSuggestionsState());

  final CatalogRepository _repository;
  Timer? _debounce;
  int _generation = 0;

  /// Debounced entry point for a query change. Records the trimmed query in
  /// [CatalogSearchSuggestionsState.recentQueries] (newest first, max five)
  /// and fetches server suggestions for it.
  void updateQuery(String query) {
    _debounce?.cancel();
    _debounce = Timer(AppDurations.searchDebounce, () {
      if (isClosed) return;
      final trimmed = query.trim();
      final recents = trimmed.isEmpty
          ? state.recentQueries
          : [trimmed, ...state.recentQueries.where((r) => r != trimmed)]
              .take(5)
              .toList();
      emit(state.copyWith(recentQueries: recents));
      unawaited(_loadSuggestions(trimmed));
    });
  }

  Future<void> _loadSuggestions(String query) async {
    final generation = ++_generation;
    if (query.isEmpty) {
      if (state.suggestions.isNotEmpty) {
        emit(state.copyWith(suggestions: const []));
      }
      return;
    }
    final repository = _repository;
    final result = repository is CatalogPagingRepository
        ? await (repository as CatalogPagingRepository)
            .fetchSearchSuggestions(query)
        : await repository.fetchSearchSuggestions(query);
    if (isClosed || generation != _generation) return;
    result.when(
      success: (suggestions) => emit(state.copyWith(suggestions: suggestions)),
      failure: (_) {
        // RPC not applied / offline: the page falls back to its local name
        // matcher. Never surface a suggestion failure.
        if (state.suggestions.isNotEmpty) {
          emit(state.copyWith(suggestions: const []));
        }
      },
    );
  }

  void deleteRecentQuery(String query) => emit(state.copyWith(
      recentQueries: state.recentQueries.where((r) => r != query).toList()));

  @override
  Future<void> close() {
    _debounce?.cancel();
    return super.close();
  }
}
