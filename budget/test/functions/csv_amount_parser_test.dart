import 'package:budget/functions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('getAmountFromString', () {
    test('parses US formatted amounts', () {
      expect(getAmountFromString(r'$1,234.56'), 1234.56);
      expect(getAmountFromString('-42.50'), -42.50);
      expect(getAmountFromString(r'$-12.50'), -12.50);
      expect(getAmountFromString('\u221212.50'), -12.50);
      expect(getAmountFromString('(\$10.25)'), -10.25);
      expect(getAmountFromString('1,234.00'), 1234.0);
    });

    test('parses European formatted amounts', () {
      expect(getAmountFromString('1.234,56 €'), 1234.56);
      expect(getAmountFromString('-12,50'), -12.50);
      expect(getAmountFromString('€ 2.500,00'), 2500.0);
    });

    test('does not treat text hyphen as negative sign', () {
      expect(getAmountFromString('Coffee - Latte 5.00'), 5.0);
      expect(getAmountFromString('Lunch - Sushi 12,50'), 12.5);
    });

    test('returns null for extreme overflow values instead of Infinity', () {
      final huge = '9' * 350;
      expect(getAmountFromString(huge), isNull);
      expect(getAmountFromString('-$huge'), isNull);
    });

    test('returns null for empty/invalid input', () {
      expect(getAmountFromString(''), isNull);
      expect(getAmountFromString('abc'), isNull);
    });
  });
}
