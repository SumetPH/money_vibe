import 'package:flutter_test/flutter_test.dart';
import 'package:money_vibe/models/stock_holding.dart';
import 'package:money_vibe/models/stock_purchase.dart';
import 'package:money_vibe/models/stock_trade.dart';
import 'package:money_vibe/repositories/supabase_adapters/portfolio_adapter.dart';

void main() {
  group('SupabasePortfolioAdapter RPC payload builders', () {
    test('buildMarketDataPayload serializes minimal market fields', () {
      final holdings = [
        StockHolding(
          id: 'h-1',
          portfolioId: 'p-1',
          ticker: 'VOO',
          shares: 2.5,
          priceUsd: 525.25,
          costBasisUsd: 500,
          logoUrl:
              'https://example.supabase.co/storage/v1/object/public/stock-logos/u/VOO.png',
          peakProfitPct: 12.5,
        ),
      ];

      final payload = SupabasePortfolioAdapter.buildMarketDataPayload(holdings);
      expect(payload, [
        {
          'id': 'h-1',
          'price_usd': 525.25,
          'logo_url':
              'https://example.supabase.co/storage/v1/object/public/stock-logos/u/VOO.png',
          'peak_profit_pct': 12.5,
        },
      ]);
    });

    test(
      'buildStockBuyRpcParams serializes purchase, holding, and cash balance',
      () {
        final boughtAt = DateTime(2026, 12, 8, 10, 30);
        final purchase = StockPurchase(
          id: 'buy-1',
          portfolioId: 'p-1',
          holdingId: 'h-1',
          ticker: 'QQQM',
          name: 'Invesco QQQM',
          sharesBought: 1.5,
          buyPriceUsd: 210.0,
          cashPaidUsd: 315.5,
          grossCostUsd: 315.0,
          brokerFeeUsd: 0.5,
          boughtAt: boughtAt,
          createdAt: boughtAt,
        );
        final holding = StockHolding(
          id: 'h-1',
          portfolioId: 'p-1',
          ticker: 'QQQM',
          name: 'Invesco QQQM',
          shares: 3.5,
          priceUsd: 210.0,
          costBasisUsd: 205.0,
          sortOrder: 10,
        );

        final params = SupabasePortfolioAdapter.buildStockBuyRpcParams(
          purchase: purchase,
          holding: holding,
          isNewHolding: false,
          newCashBalance: 684.5,
        );

        expect(params['p_is_new_holding'], isFalse);
        expect(params['p_new_cash_balance'], 684.5);
        expect((params['p_purchase'] as Map)['id'], 'buy-1');
        expect(
          (params['p_purchase'] as Map)['bought_at'],
          boughtAt.toIso8601String(),
        );
        expect((params['p_holding'] as Map)['shares'], 3.5);
        expect((params['p_holding'] as Map)['cost_basis_usd'], 205.0);
      },
    );

    test('buildStockSellRpcParams serializes trade and sell state', () {
      final soldAt = DateTime(2026, 12, 8, 11, 0);
      final trade = StockTrade(
        id: 'trade-1',
        portfolioId: 'p-1',
        holdingId: 'h-1',
        ticker: 'VOO',
        sharesSold: 1.0,
        sellPriceUsd: 530.0,
        cashReceivedUsd: 529.0,
        costBasisUsd: 500.0,
        soldAt: soldAt,
        createdAt: soldAt,
      );

      final params = SupabasePortfolioAdapter.buildStockSellRpcParams(
        trade: trade,
        holdingId: 'h-1',
        isFullSell: false,
        remainingShares: 1.5,
        remainingCostBasisUsd: 500.0,
        peakProfitPct: 6.0,
        newCashBalance: 1529.0,
      );

      expect(params['p_holding_id'], 'h-1');
      expect(params['p_is_full_sell'], isFalse);
      expect(params['p_remaining_shares'], 1.5);
      expect(params['p_remaining_cost_basis_usd'], 500.0);
      expect(params['p_peak_profit_pct'], 6.0);
      expect(params['p_new_cash_balance'], 1529.0);
      expect((params['p_trade'] as Map)['id'], 'trade-1');
      expect((params['p_trade'] as Map)['sold_at'], soldAt.toIso8601String());
    });

    test(
      'parseSyncTimestampsResponse parses valid ISO timestamps and ignores nulls/invalid',
      () {
        final parsed = SupabasePortfolioAdapter.parseSyncTimestampsResponse({
          'accounts': '2026-12-08T07:05:00.123Z',
          'portfolio': '2026-12-08T07:05:01.456Z',
          'empty': null,
          'bad': 'not-a-date',
        });

        expect(parsed.keys, containsAll(['accounts', 'portfolio']));
        expect(parsed.keys, isNot(contains('empty')));
        expect(parsed.keys, isNot(contains('bad')));
        expect(parsed['accounts'], DateTime.utc(2026, 12, 8, 7, 5, 0, 123));
        expect(parsed['portfolio'], DateTime.utc(2026, 12, 8, 7, 5, 1, 456));
        expect(
          SupabasePortfolioAdapter.parseSyncTimestampsResponse(null),
          isEmpty,
        );
      },
    );
  });
}
