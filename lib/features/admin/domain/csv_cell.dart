/// CSV cell rendering shared by the admin exporters.
///
/// Security: every cell passes the formula-injection guard — values
/// starting with `=`, `+`, `-`, `@`, TAB or CR are prefixed with a single
/// quote so spreadsheet apps treat them as text.
library;

String csvCell(String raw) {
  final safe = _formulaGuard(raw);
  if (safe.contains('"') || safe.contains(',') || safe.contains('\n')) {
    return '"${safe.replaceAll('"', '""')}"';
  }
  return safe;
}

String _formulaGuard(String value) {
  if (value.isEmpty) return value;
  const dangerous = {'=', '+', '-', '@', '\t', '\r'};
  if (dangerous.contains(value[0])) return "'$value";
  return value;
}
