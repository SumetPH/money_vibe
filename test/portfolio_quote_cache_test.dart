import 'package:flutter_test/flutter_test.dart';
import 'package:money_vibe/models/stock_quote.dart';
import 'package:money_vibe/services/portfolio_quote_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PortfolioQuoteCache.clearMemory();
  });

  tearDown(PortfolioQuoteCache.clearMemory);

  test(
    'StockQuote toCacheMap/fromCacheMap round-trips valid quotes and rejects invalid ones',
    () {
      const fullQuote = StockQuote(price: 123.45, changePercent: -2.34);
      final parsedFull = StockQuote.fromCacheMap(fullQuote.toCacheMap());
      expect(parsedFull?.price, 123.45);
      expect(parsedFull?.changePercent, -2.34);

      const priceOnlyQuote = StockQuote(price: 50.0);
      final parsedPriceOnly = StockQuote.fromCacheMap(
        priceOnlyQuote.toCacheMap(),
      );
      expect(parsedPriceOnly?.price, 50.0);
      expect(parsedPriceOnly?.changePercent, isNull);

      expect(StockQuote.fromCacheMap('invalid'), isNull);
      expect(StockQuote.fromCacheMap({'price': 0}), isNull);
      expect(StockQuote.fromCacheMap({'price': -10}), isNull);
      expect(StockQuote.fromCacheMap({'price': double.nan}), isNull);

      final parsedBadChange = StockQuote.fromCacheMap({
        'price': 80,
        'changePercent': double.infinity,
      });
      expect(parsedBadChange?.price, 80.0);
      expect(parsedBadChange?.changePercent, isNull);
    },
  );

  test(
    'StockQuote matchesHoldingPrice tolerates 4-decimal rounding and rejects manual price edits',
    () {
      const quote = StockQuote(price: 123.45674, changePercent: 1.5);
      expect(quote.matchesHoldingPrice(123.4567), isTrue);
      expect(quote.matchesHoldingPrice(123.45674), isTrue);
      expect(quote.matchesHoldingPrice(123.50), isFalse);
      expect(quote.matchesHoldingPrice(0), isFalse);
    },
  );

  test(
    'PortfolioQuoteCache saves to memory and SharedPreferences and reloads after clearMemory',
    () async {
      final quotes = {
        'NVDA': const StockQuote(price: 140.5, changePercent: 1.85),
        'AAPL': const StockQuote(price: 225.0, changePercent: -0.42),
      };

      await PortfolioQuoteCache.save('portfolio-1', quotes);

      final fromMemory = PortfolioQuoteCache.readMemory('portfolio-1');
      expect(fromMemory.keys, containsAll(['NVDA', 'AAPL']));
      expect(fromMemory['NVDA']?.price, 140.5);
      expect(fromMemory['NVDA']?.changePercent, 1.85);
      expect(fromMemory['AAPL']?.changePercent, -0.42);

      PortfolioQuoteCache.clearMemory();
      expect(PortfolioQuoteCache.readMemory('portfolio-1'), isEmpty);

      final reloaded = await PortfolioQuoteCache.load('portfolio-1');
      expect(reloaded.keys, containsAll(['NVDA', 'AAPL']));
      expect(reloaded['NVDA']?.price, 140.5);
      expect(reloaded['NVDA']?.changePercent, 1.85);
      expect(reloaded['AAPL']?.changePercent, -0.42);
      expect(PortfolioQuoteCache.readMemory('portfolio-1').length, 2);
    },
  );

  test(
    'PortfolioQuoteCache.load tolerates corrupt JSON and skips malformed entries',
    () async {
      SharedPreferences.setMockInitialValues({
        'portfolio_quotes_corrupt': '{not-json',
        'portfolio_quotes_partial':
            '{"MSFT":{"price":420.25,"changePercent":0.75},"BAD":{"price":-1},"TEXT":"oops"}',
      });

      expect(await PortfolioQuoteCache.load('corrupt'), isEmpty);

      final partial = await PortfolioQuoteCache.load('partial');
      expect(partial.keys, ['MSFT']);
      expect(partial['MSFT']?.price, 420.25);
      expect(partial['MSFT']?.changePercent, 0.75);
    },
  );
}
