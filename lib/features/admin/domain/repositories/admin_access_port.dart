/// Narrow port for the admin access probe.
///
/// Split out of [AdminRepository] so shell cubits can answer "is this user
/// an admin?" without depending on the ~20-method facade. The facade still
/// implements it, so existing wiring resolves one shared instance.
abstract interface class AdminAccessPort {
  /// Check if the current user is an admin.
  Future<bool> isCurrentUserAdmin();
}
