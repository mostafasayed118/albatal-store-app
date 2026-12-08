/// Lifecycle of an admin read/write surface.
///
/// Lives in its own file because more than one admin cubit reports it
/// ([AdminCubit], [AdminLowStockCubit]) and neither should depend on the
/// other just to name a status.
enum AdminStatus { initial, loading, ready, error }
