/// Shared JSON parsing helpers for Supabase rows.
///
/// Supabase returns rows as `Map<String, dynamic>` with timestamptz as ISO-8601
/// strings, `numeric` as a num or String, and uuids as Strings. These helpers
/// normalise that safely. Money is `numeric(14,2)` in Postgres (major units,
/// e.g. dollars); split/balance math uses integer minor units (cents), so use
/// [moneyToMinor]/[minorToMoney] at the boundary.
library;

String asString(dynamic v) => v?.toString() ?? '';

String? asStringOrNull(dynamic v) => v?.toString();

// Tolerant on purpose: a single malformed row must not throw and blank a whole
// list/screen. Non-numeric text falls back to 0 (numeric(14,2) in Postgres makes
// that practically unreachable, but the client stays defensive).
double asMoney(dynamic v) => v == null
    ? 0
    : (v is num ? v.toDouble() : (double.tryParse(v.toString()) ?? 0));

double? asMoneyOrNull(dynamic v) => v == null
    ? null
    : (v is num ? v.toDouble() : double.tryParse(v.toString()));

num? asNumOrNull(dynamic v) =>
    v == null ? null : (v is num ? v : num.tryParse(v.toString()));

bool asBool(dynamic v) => v == true || v == 'true' || v == 1;

/// Parse an ISO-8601 timestamp; returns null when absent or unparseable
/// (tolerant — a malformed timestamp must not throw during a row parse).
DateTime? asDateOrNull(dynamic v) =>
    (v == null || v.toString().isEmpty) ? null : DateTime.tryParse(v.toString());

/// Parse an ISO-8601 timestamp, defaulting to epoch when absent.
DateTime asDate(dynamic v) =>
    asDateOrNull(v) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

/// Parse an enum value by its name (the DB stores the enum's name as text).
/// Falls back to [fallback] for unknown/null values.
T asEnum<T extends Enum>(dynamic v, List<T> values, T fallback) {
  final name = v?.toString();
  if (name == null) return fallback;
  for (final e in values) {
    if (e.name == name) return e;
  }
  return fallback;
}

/// Money conversion at the persistence boundary.
int moneyToMinor(double major) => (major * 100).round();
double minorToMoney(int minor) => minor / 100.0;
