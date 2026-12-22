import 'dart:math' as math;

class CurrencyMathException implements Exception {
  const CurrencyMathException(this.message);
  final String message;

  @override
  String toString() => 'CurrencyMathException: $message';
}

/// Pure minor-unit money & validated FX conversion helpers matching
/// `spendwise-backend` `0001_core_profiles_and_personal.sql` (`currency_exponent`)
/// and `tests/golden/golden_tests.json`.
class CurrencyMath {
  CurrencyMath._();

  static const Set<String> _zeroDecimalCurrencies = <String>{
    'JPY',
    'KRW',
    'VND',
    'CLP',
    'ISK',
    'HUF',
    'TWD',
    'UGX',
    'RWF',
  };

  static const Set<String> _threeDecimalCurrencies = <String>{
    'BHD',
    'IQD',
    'JOD',
    'KWD',
    'LYD',
    'OMR',
    'TND',
  };

  static final RegExp _iso4217Pattern = RegExp(r'^[A-Z]{3}$');

  /// Validates an uppercase ISO-4217 code and returns its decimal exponent (`0`, `2`, `3`).
  static int exponentFor(String currency) {
    if (!_iso4217Pattern.hasMatch(currency)) {
      throw CurrencyMathException('Invalid ISO-4217 currency code: "$currency"');
    }
    if (_zeroDecimalCurrencies.contains(currency)) return 0;
    if (_threeDecimalCurrencies.contains(currency)) return 3;
    return 2;
  }

  /// Parses an exact decimal string into integer minor units using pure integer
  /// string math (zero IEEE-754 float drift). Returns `null` if invalid or if the
  /// input contains more fractional digits than `exponentFor(currency)`.
  static int? tryDecimalToMinor(String rawDecimal, String currency) {
    final int exponent;
    try {
      exponent = exponentFor(currency);
    } on CurrencyMathException {
      return null;
    }

    String trimmed = rawDecimal.trim();
    if (trimmed.isEmpty) return null;

    bool negative = false;
    if (trimmed.startsWith('-')) {
      negative = true;
      trimmed = trimmed.substring(1);
    } else if (trimmed.startsWith('+')) {
      trimmed = trimmed.substring(1);
    }

    final Match? match = RegExp(r'^(\d+)(?:\.(\d+))?$').firstMatch(trimmed);
    if (match == null) return null;

    final String wholePart = match.group(1)!;
    final String fracPart = match.group(2) ?? '';
    if (fracPart.length > exponent) return null;

    final String paddedFrac = fracPart.padRight(exponent, '0');
    final int? parsed = int.tryParse('$wholePart$paddedFrac');
    if (parsed == null) return null;

    if (parsed == 0) return 0;
    return negative ? -parsed : parsed;
  }

  static double requirePositiveRate(double? rate, {required String label}) {
    if (rate == null || !rate.isFinite || rate <= 0) {
      throw CurrencyMathException('Invalid or missing FX rate for $label: $rate');
    }
    return rate;
  }

  /// Computes `fromCurrency -> toCurrency` multiplier when USD-based rates are both
  /// strictly positive and finite; returns `null` instead of `Infinity`/`NaN`/`1:1`.
  static double? tryExchangeRatio({
    required double? fromUsdRate,
    required double? toUsdRate,
  }) {
    if (fromUsdRate == null ||
        toUsdRate == null ||
        !fromUsdRate.isFinite ||
        !toUsdRate.isFinite ||
        fromUsdRate <= 0 ||
        toUsdRate <= 0) {
      return null;
    }
    final double ratio = toUsdRate / fromUsdRate;
    return ratio.isFinite && ratio > 0 ? ratio : null;
  }

  /// Converts an integer minor-unit amount between two currencies using validated FX rates.
  static int convertMinor(
    int amountMinor, {
    required String fromCurrency,
    required String toCurrency,
    required double? fromUsdRate,
    required double? toUsdRate,
  }) {
    exponentFor(fromCurrency);
    exponentFor(toCurrency);
    if (fromCurrency == toCurrency) return amountMinor;

    final int fromExp = exponentFor(fromCurrency);
    final int toExp = exponentFor(toCurrency);
    final double ratio = tryExchangeRatio(
          fromUsdRate: fromUsdRate,
          toUsdRate: toUsdRate,
        ) ??
        (throw CurrencyMathException(
          'Missing valid FX rate converting $fromCurrency to $toCurrency',
        ));

    final num fromScale = math.pow(10, fromExp);
    final num toScale = math.pow(10, toExp);
    final double converted = (amountMinor / fromScale) * ratio * toScale;
    if (!converted.isFinite) {
      throw CurrencyMathException('Non-finite FX conversion result');
    }
    return converted.round();
  }
}
