import 'package:budget/functions/currency_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CurrencyMath', () {
    test('returns ISO-4217 minor unit exponents (0, 2, 3)', () {
      expect(CurrencyMath.exponentFor('JPY'), 0);
      expect(CurrencyMath.exponentFor('KRW'), 0);
      expect(CurrencyMath.exponentFor('USD'), 2);
      expect(CurrencyMath.exponentFor('EUR'), 2);
      expect(CurrencyMath.exponentFor('KWD'), 3);
      expect(CurrencyMath.exponentFor('BHD'), 3);
      expect(
        () => CurrencyMath.exponentFor('us'),
        throwsA(isA<CurrencyMathException>()),
      );
      expect(
        () => CurrencyMath.exponentFor('12A'),
        throwsA(isA<CurrencyMathException>()),
      );
    });

    test('matches golden_tests.json decimalToMinor exact parsing rules', () {
      expect(CurrencyMath.tryDecimalToMinor('1250', 'JPY'), 1250);
      expect(CurrencyMath.tryDecimalToMinor('12.34', 'USD'), 1234);
      expect(CurrencyMath.tryDecimalToMinor('-0.05', 'EUR'), -5);
      expect(CurrencyMath.tryDecimalToMinor('1.007', 'KWD'), 1007);
      expect(CurrencyMath.tryDecimalToMinor('9.5', 'BHD'), 9500);

      // Too many fractional digits for the currency exponent must return null
      expect(CurrencyMath.tryDecimalToMinor('3.1', 'JPY'), isNull);
      expect(CurrencyMath.tryDecimalToMinor('0.005', 'USD'), isNull);
      expect(CurrencyMath.tryDecimalToMinor('1.0001', 'KWD'), isNull);
      expect(CurrencyMath.tryDecimalToMinor('NaN', 'USD'), isNull);
      expect(CurrencyMath.tryDecimalToMinor('Infinity', 'USD'), isNull);
    });

    test('rejects zero, negative, NaN, Infinity, or missing FX rates instead of 1:1 fallback',
        () {
      expect(CurrencyMath.tryExchangeRatio(fromUsdRate: 0, toUsdRate: 1.0), isNull);
      expect(
          CurrencyMath.tryExchangeRatio(fromUsdRate: -1.2, toUsdRate: 1.0), isNull);
      expect(
          CurrencyMath.tryExchangeRatio(fromUsdRate: double.nan, toUsdRate: 1.0),
          isNull);
      expect(
          CurrencyMath.tryExchangeRatio(
              fromUsdRate: 1.0, toUsdRate: double.infinity),
          isNull);
      expect(CurrencyMath.tryExchangeRatio(fromUsdRate: null, toUsdRate: 1.0),
          isNull);

      expect(
        CurrencyMath.tryExchangeRatio(fromUsdRate: 2.0, toUsdRate: 4.0),
        closeTo(2.0, 1e-12),
      );
      expect(
        () => CurrencyMath.requirePositiveRate(0, label: 'USD'),
        throwsA(isA<CurrencyMathException>()),
      );
    });

    test('converts minor units across differing currency exponents without cross-currency mixing',
        () {
      // 1500 JPY (0 decimals) -> USD (2 decimals) at 150 JPY per 1 USD = 1000 cents ($10.00)
      final int usdCents = CurrencyMath.convertMinor(
        1500,
        fromCurrency: 'JPY',
        toCurrency: 'USD',
        fromUsdRate: 150.0,
        toUsdRate: 1.0,
      );
      expect(usdCents, 1000);

      // 1000 USD cents ($10.00) -> BHD (3 decimals) at 0.376 BHD per 1 USD = 3760 fils
      final int bhdFils = CurrencyMath.convertMinor(
        1000,
        fromCurrency: 'USD',
        toCurrency: 'BHD',
        fromUsdRate: 1.0,
        toUsdRate: 0.376,
      );
      expect(bhdFils, 3760);

      // Same-currency identity preserves exact minor units even without FX table
      expect(
        CurrencyMath.convertMinor(
          -4250,
          fromCurrency: 'EUR',
          toCurrency: 'EUR',
          fromUsdRate: 1.0,
          toUsdRate: 1.0,
        ),
        -4250,
      );
    });
  });
}
