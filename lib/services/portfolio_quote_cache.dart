import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/stock_quote.dart';

/// แคชราคาล่าสุดและ % เปลี่ยนแปลงรายวันของหุ้นในแต่ละพอร์ต (memory + SharedPreferences)
class PortfolioQuoteCache {
  PortfolioQuoteCache._();

  static const _keyPrefix = 'portfolio_quotes_';
  static final Map<String, Map<String, StockQuote>> _memoryCache = {};

  static Map<String, StockQuote> readMemory(String portfolioId) {
    final cached = _memoryCache[portfolioId];
    return cached == null ? {} : Map<String, StockQuote>.from(cached);
  }

  static Future<Map<String, StockQuote>> load(String portfolioId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_keyPrefix$portfolioId');
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final parsed = <String, StockQuote>{};
      for (final entry in decoded.entries) {
        final key = entry.key;
        if (key is! String) continue;
        final quote = StockQuote.fromCacheMap(entry.value);
        if (quote != null) parsed[key] = quote;
      }
      _memoryCache[portfolioId] = Map<String, StockQuote>.from(parsed);
      return parsed;
    } catch (_) {
      return {};
    }
  }

  static Future<void> save(
    String portfolioId,
    Map<String, StockQuote> quotes,
  ) async {
    _memoryCache[portfolioId] = Map<String, StockQuote>.from(quotes);
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(
        quotes.map((symbol, quote) => MapEntry(symbol, quote.toCacheMap())),
      );
      await prefs.setString('$_keyPrefix$portfolioId', encoded);
    } catch (_) {}
  }

  @visibleForTesting
  static void clearMemory() {
    _memoryCache.clear();
  }
}
