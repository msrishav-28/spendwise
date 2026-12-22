import 'dart:convert';

import 'package:budget/database/tables.dart';
import 'package:budget/functions/currency_math.dart';
import 'package:budget/social/supabaseConfig.dart';
import 'package:budget/struct/logging.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

Map<String, dynamic> currenciesJSON = {};

loadCurrencyJSON() async {
  currenciesJSON = await json.decode(
      await rootBundle.loadString('assets/static/generated/currencies.json'));
}

double? _positiveRate(Object? value) {
  final rate = value is num
      ? value.toDouble()
      : value is String
          ? double.tryParse(value)
          : null;
  return rate != null && rate.isFinite && rate > 0 ? rate : null;
}

Map<String, double> _validRates(Object? rates) {
  final result = <String, double>{};
  if (rates is Map) {
    for (final entry in rates.entries) {
      if (entry.key is! String) continue;
      final code = (entry.key as String).trim().toLowerCase();
      final rate = _positiveRate(entry.value);
      if (code.isNotEmpty && code != 'usd' && rate != null) result[code] = rate;
    }
  }
  return result;
}

Future<bool> getExchangeRates({
  Future<List<Map<String, dynamic>>> Function()? fetchSupabase,
}) async {
  const timeout = Duration(seconds: 5);
  final fresh = <String, double>{};
  if (isSupabaseReady || fetchSupabase != null) {
    try {
      final rows =
          await (fetchSupabase?.call() ?? supabase.from('fx_rates').select())
              .timeout(timeout);
      for (final row in rows) {
        final base = row['base_currency'] ?? row['base'];
        final quote = row['quote_currency'] ?? row['quote'];
        if (base is! String || base.trim().toLowerCase() != 'usd') continue;
        fresh.addAll(_validRates({quote: row['rate']}));
      }
    } on Exception {
      logDebug('FX cache unavailable, trying CDN');
    }
  }

  if (fresh.isEmpty) {
    try {
      final url = Uri.parse(
          'https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/usd.min.json');
      final response = await http.get(url).timeout(timeout);
      if (response.statusCode != 200) return false;
      final data = jsonDecode(response.body);
      if (data is Map) fresh.addAll(_validRates(data['usd']));
    } on Exception {
      logDebug('FX refresh failed, retaining cached rates');
      return false;
    }
  }

  if (fresh.isEmpty) return false;
  final cached = _validRates(appStateSettings['cachedCurrencyExchange']);
  return updateSettings(
    'cachedCurrencyExchange',
    {'usd': 1.0, ...cached, ...fresh},
    updateGlobalState: cached.isEmpty,
  );
}

double amountRatioToPrimaryCurrencyGivenPk(
  AllWallets allWallets,
  String walletPk, {
  Map<String, dynamic>? appStateSettingsPassed,
}) {
  final wallet = allWallets.indexedByPk[walletPk];
  if (wallet == null) {
    throw const CurrencyMathException('Missing source wallet');
  }
  return amountRatioToPrimaryCurrency(
    allWallets,
    wallet.currency,
    appStateSettingsPassed: appStateSettingsPassed,
  );
}

double amountRatioToPrimaryCurrency(
  AllWallets allWallets,
  String? walletCurrency, {
  Map<String, dynamic>? appStateSettingsPassed,
}) {
  final settings = appStateSettingsPassed ?? appStateSettings;
  final primary = allWallets.indexedByPk[settings['selectedWalletPk'] ?? '0'];
  if (primary == null) {
    throw const CurrencyMathException('Missing primary wallet');
  }
  if (walletCurrency == primary.currency) return 1;
  return requireExchangeRatio(walletCurrency, primary.currency,
      settings: settings);
}

double? amountRatioFromToCurrency(String from, String to,
    {Map<String, dynamic>? settings}) {
  if (from.isNotEmpty && from.toLowerCase() == to.toLowerCase()) return 1;
  return CurrencyMath.tryExchangeRatio(
    fromUsdRate: _rateFor(from, settings ?? appStateSettings),
    toUsdRate: _rateFor(to, settings ?? appStateSettings),
  );
}

double requireExchangeRatio(String? from, String? to,
    {Map<String, dynamic>? settings}) {
  if (from == null || to == null) {
    throw const CurrencyMathException('Missing wallet currency');
  }
  return CurrencyMath.requirePositiveRate(
    amountRatioFromToCurrency(from, to, settings: settings),
    label: '$from to $to',
  );
}

// assume selected wallets currency
String getCurrencyString(AllWallets allWallets, {String? currencyKey}) {
  String? selectedWalletCurrency =
      allWallets.indexedByPk[appStateSettings["selectedWalletPk"]]?.currency;
  return currencyKey != null
      ? (currenciesJSON[currencyKey]?["Symbol"] ?? "")
      : selectedWalletCurrency == null
          ? ""
          : (currenciesJSON[selectedWalletCurrency]?["Symbol"] ?? "");
}

double? _rateFor(String? key, Map<String, dynamic> settings) {
  final code = key?.trim().toLowerCase();
  if (code == null || code.isEmpty) return null;
  if (code == 'usd') return 1;
  for (final source in ['customCurrencyAmounts', 'cachedCurrencyExchange']) {
    final rates = settings[source];
    if (rates is! Map) continue;
    final rate = _positiveRate(rates[code] ?? rates[code.toUpperCase()]);
    if (rate != null) return rate;
  }
  return null;
}

double getCurrencyExchangeRate(
  String? currencyKey, {
  Map<String, dynamic>? appStateSettingsPassed,
}) {
  return CurrencyMath.requirePositiveRate(
    _rateFor(currencyKey, appStateSettingsPassed ?? appStateSettings),
    label: currencyKey ?? 'unknown currency',
  );
}

double budgetAmountToPrimaryCurrency(AllWallets allWallets, Budget budget) {
  return budget.amount *
      (amountRatioToPrimaryCurrencyGivenPk(allWallets, budget.walletFk));
}

double objectiveAmountToPrimaryCurrency(
    AllWallets allWallets, Objective objective) {
  return objective.amount *
      (amountRatioToPrimaryCurrencyGivenPk(allWallets, objective.walletFk));
}

double categoryBudgetLimitToPrimaryCurrency(
    AllWallets allWallets, CategoryBudgetLimit limit) {
  return limit.amount *
      (amountRatioToPrimaryCurrencyGivenPk(allWallets, limit.walletFk));
}

// Positive (input)
double getAmountRatioWalletTransferTo(AllWallets allWallets, String walletToPk,
    {String? enteredAmountWalletPk}) {
  return requireExchangeRatio(
    allWallets
        .indexedByPk[
            enteredAmountWalletPk ?? appStateSettings["selectedWalletPk"]]
        ?.currency,
    allWallets.indexedByPk[walletToPk]?.currency,
  );
}

// Negative (output)
double getAmountRatioWalletTransferFrom(
    AllWallets allWallets, String walletFromPk,
    {String? enteredAmountWalletPk}) {
  return -requireExchangeRatio(
    allWallets
        .indexedByPk[
            enteredAmountWalletPk ?? appStateSettings["selectedWalletPk"]]
        ?.currency,
    allWallets.indexedByPk[walletFromPk]?.currency,
  );
}
