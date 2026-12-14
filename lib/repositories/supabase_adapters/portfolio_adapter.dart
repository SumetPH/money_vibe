import 'package:supabase_flutter/supabase_flutter.dart';
import '../../models/stock_holding.dart';
import '../../models/stock_purchase.dart';
import '../../models/stock_trade.dart';
import '../database_repository.dart';
import '../supabase_repository.dart';

/// Adapter สำหรับจัดการข้อมูลพอร์ตโฟลิโอและหุ้น (Stock Holding) บน Supabase
class SupabasePortfolioAdapter implements PortfolioRepositoryInterface {
  final SupabaseRepository repo;

  SupabasePortfolioAdapter(this.repo);

  PostgrestClient get client => repo.client;
  String? get currentUserId => repo.currentUserId;

  void _requireAuth() {
    if (currentUserId == null) {
      throw StateError('User not authenticated. Please login first.');
    }
  }

  Map<String, dynamic> _holdingToSupabase(StockHolding holding) {
    return {
      'id': holding.id,
      'user_id': currentUserId,
      'portfolio_id': holding.portfolioId,
      'ticker': holding.ticker,
      'name': holding.name,
      'shares': holding.shares,
      'price_usd': holding.priceUsd,
      'cost_basis_usd': holding.costBasisUsd,
      'logo_url': holding.logoUrl,
      'sort_order': holding.sortOrder,
      'sell_plan_enabled': holding.sellPlanEnabled,
      'take_profit_pct': holding.takeProfitPct,
      'trailing_stop_pct': holding.trailingStopPct,
      'stop_loss_pct': holding.stopLossPct,
      'peak_profit_pct': holding.peakProfitPct,
      'portfolio_group': holding.portfolioGroup,
    };
  }

  StockHolding _holdingFromSupabase(Map<String, dynamic> row) {
    final normalized = repo.normalizeRow(row);
    return StockHolding.fromMap(normalized);
  }

  @override
  Future<List<StockHolding>> getPortfolioHoldings() async {
    _requireAuth();
    repo.log('Fetching portfolio holdings for user: $currentUserId');
    final response = await client
        .from('portfolio_holdings')
        .select()
        .eq('user_id', currentUserId!)
        .order('sort_order');
    return (response as List).map((row) => _holdingFromSupabase(row)).toList();
  }

  @override
  Future<void> insertHolding(StockHolding holding) async {
    _requireAuth();
    repo.log('Inserting holding: ${holding.id} for user: $currentUserId');
    await client.from('portfolio_holdings').insert(_holdingToSupabase(holding));
  }

  @override
  Future<void> updateHolding(StockHolding holding) async {
    _requireAuth();
    repo.log('Updating holding: ${holding.id} for user: $currentUserId');
    await client
        .from('portfolio_holdings')
        .update(_holdingToSupabase(holding))
        .eq('id', holding.id)
        .eq('user_id', currentUserId!);
  }

  @override
  Future<void> updateHoldingMarketData(StockHolding holding) async {
    _requireAuth();
    repo.log('Updating holding market data: ${holding.id}');
    await client
        .from('portfolio_holdings')
        .update({
          'price_usd': holding.priceUsd,
          'logo_url': holding.logoUrl,
          'peak_profit_pct': holding.peakProfitPct,
        })
        .eq('id', holding.id)
        .eq('user_id', currentUserId!);
  }

  static List<Map<String, dynamic>> buildMarketDataPayload(
    List<StockHolding> holdings,
  ) => holdings
      .map(
        (h) => {
          'id': h.id,
          'price_usd': h.priceUsd,
          'logo_url': h.logoUrl,
          'peak_profit_pct': h.peakProfitPct,
        },
      )
      .toList();

  static Map<String, dynamic> buildStockBuyRpcParams({
    required StockPurchase purchase,
    required StockHolding holding,
    required bool isNewHolding,
    required double newCashBalance,
  }) => {
    'p_purchase': purchase.toMap(),
    'p_holding': {
      'id': holding.id,
      'portfolio_id': holding.portfolioId,
      'ticker': holding.ticker,
      'name': holding.name,
      'shares': holding.shares,
      'price_usd': holding.priceUsd,
      'cost_basis_usd': holding.costBasisUsd,
      'logo_url': holding.logoUrl,
      'sort_order': holding.sortOrder,
      'sell_plan_enabled': holding.sellPlanEnabled,
      'take_profit_pct': holding.takeProfitPct,
      'trailing_stop_pct': holding.trailingStopPct,
      'stop_loss_pct': holding.stopLossPct,
      'peak_profit_pct': holding.peakProfitPct,
      'portfolio_group': holding.portfolioGroup,
    },
    'p_is_new_holding': isNewHolding,
    'p_new_cash_balance': newCashBalance,
  };

  static Map<String, dynamic> buildStockSellRpcParams({
    required StockTrade trade,
    required String holdingId,
    required bool isFullSell,
    required double remainingShares,
    required double remainingCostBasisUsd,
    required double? peakProfitPct,
    required double newCashBalance,
  }) => {
    'p_trade': {
      'id': trade.id,
      'portfolio_id': trade.portfolioId,
      'holding_id': trade.holdingId,
      'ticker': trade.ticker,
      'name': trade.name,
      'logo_url': trade.logoUrl,
      'shares_sold': trade.sharesSold,
      'sell_price_usd': trade.sellPriceUsd,
      'cash_received_usd': trade.cashReceivedUsd,
      'cost_basis_usd': trade.costBasisUsd,
      'realized_pnl_usd': trade.realizedPnlUsd,
      if (trade.grossProceedsUsd != null)
        'gross_proceeds_usd': trade.grossProceedsUsd,
      if (trade.brokerFeeUsd != null) 'broker_fee_usd': trade.brokerFeeUsd,
      if (trade.exchangeFeeUsd != null)
        'exchange_fee_usd': trade.exchangeFeeUsd,
      if (trade.taxFeeUsd != null) 'tax_fee_usd': trade.taxFeeUsd,
      'cost_method': trade.costMethod.name,
      'pnl_source': trade.pnlSource.name,
      if (trade.settledAt != null)
        'settled_at': trade.settledAt!.toIso8601String(),
      if (trade.brokerOrderRef != null)
        'broker_order_ref': trade.brokerOrderRef,
      'sold_at': trade.soldAt.toIso8601String(),
      'created_at': trade.createdAt.toIso8601String(),
    },
    'p_holding_id': holdingId,
    'p_is_full_sell': isFullSell,
    'p_remaining_shares': remainingShares,
    'p_remaining_cost_basis_usd': remainingCostBasisUsd,
    'p_peak_profit_pct': peakProfitPct,
    'p_new_cash_balance': newCashBalance,
  };

  static Map<String, DateTime> parseSyncTimestampsResponse(Object? response) {
    if (response is! Map) return const {};
    final parsed = <String, DateTime>{};
    for (final entry in response.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is String && value is String && value.isNotEmpty) {
        final dt = DateTime.tryParse(value);
        if (dt != null) parsed[key] = dt;
      }
    }
    return parsed;
  }

  @override
  Future<Map<String, DateTime>> batchUpdatePortfolioMarketData({
    required String portfolioId,
    required List<StockHolding> holdings,
    double? exchangeRate,
  }) async {
    _requireAuth();
    repo.log(
      'Batch updating market data for portfolio $portfolioId (${holdings.length} holdings)',
    );
    final response = await client.rpc(
      'batch_update_holding_market_data',
      params: {
        'p_portfolio_id': portfolioId,
        'p_holdings': buildMarketDataPayload(holdings),
        'p_exchange_rate': exchangeRate,
      },
    );
    return parseSyncTimestampsResponse(response);
  }

  @override
  Future<Map<String, DateTime>> executeStockBuy({
    required StockPurchase purchase,
    required StockHolding holding,
    required bool isNewHolding,
    required double newCashBalance,
  }) async {
    _requireAuth();
    repo.log('Executing atomic stock buy RPC for ${holding.ticker}');
    final response = await client.rpc(
      'execute_stock_buy',
      params: buildStockBuyRpcParams(
        purchase: purchase,
        holding: holding,
        isNewHolding: isNewHolding,
        newCashBalance: newCashBalance,
      ),
    );
    return parseSyncTimestampsResponse(response);
  }

  @override
  Future<Map<String, DateTime>> executeStockSell({
    required StockTrade trade,
    required String holdingId,
    required bool isFullSell,
    required double remainingShares,
    required double remainingCostBasisUsd,
    required double? peakProfitPct,
    required double newCashBalance,
  }) async {
    _requireAuth();
    repo.log('Executing atomic stock sell RPC for ${trade.ticker}');
    final response = await client.rpc(
      'execute_stock_sell',
      params: buildStockSellRpcParams(
        trade: trade,
        holdingId: holdingId,
        isFullSell: isFullSell,
        remainingShares: remainingShares,
        remainingCostBasisUsd: remainingCostBasisUsd,
        peakProfitPct: peakProfitPct,
        newCashBalance: newCashBalance,
      ),
    );
    return parseSyncTimestampsResponse(response);
  }

  @override
  Future<void> updateHoldingSortOrder(String id, int sortOrder) async {
    _requireAuth();
    repo.log('Updating holding sort order: $id -> $sortOrder');
    try {
      final response = await client
          .from('portfolio_holdings')
          .update({'sort_order': sortOrder})
          .eq('id', id)
          .eq('user_id', currentUserId!)
          .select();

      if ((response as List).isEmpty) {
        throw Exception(
          'Failed to update holding sort order: No rows affected',
        );
      }
      repo.log('Updated holding sort order successfully: $id');
    } catch (e) {
      repo.logError('Error updating holding sort order', e);
      rethrow;
    }
  }

  @override
  Future<void> deleteHolding(String id) async {
    _requireAuth();
    repo.log('Deleting holding: $id for user: $currentUserId');
    await client
        .from('portfolio_holdings')
        .delete()
        .eq('id', id)
        .eq('user_id', currentUserId!);
  }

  @override
  Future<void> deleteHoldingsByPortfolio(String portfolioId) async {
    _requireAuth();
    repo.log(
      'Deleting holdings for portfolio: $portfolioId, user: $currentUserId',
    );
    await client
        .from('portfolio_holdings')
        .delete()
        .eq('portfolio_id', portfolioId)
        .eq('user_id', currentUserId!);
  }

  @override
  Future<Set<String>> getExistingHoldingIds() async {
    _requireAuth();
    final response = await client
        .from('portfolio_holdings')
        .select('id')
        .eq('user_id', currentUserId!);
    return (response as List).map((r) => r['id'] as String).toSet();
  }

  @override
  Future<void> bulkInsertHoldings(List<StockHolding> holdings) async {
    _requireAuth();
    repo.log(
      'Bulk inserting ${holdings.length} holdings for user: $currentUserId',
    );
    await repo.batchInsert(
      'portfolio_holdings',
      holdings.map((h) => _holdingToSupabase(h)).toList(),
    );
  }
}
