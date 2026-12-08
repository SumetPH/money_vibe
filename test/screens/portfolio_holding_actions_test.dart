import 'package:flutter_test/flutter_test.dart';
import 'package:money_vibe/models/stock_holding.dart';
import 'package:money_vibe/screens/account/portfolio_holding_actions.dart';
import 'package:money_vibe/services/stock_logo_storage_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final storageService = StockLogoStorageService(
    client: SupabaseClient('https://example.supabase.co', 'anon-key'),
  );
  const storedUrl =
      'https://example.supabase.co/storage/v1/object/public/stock-logos/u/VOO_123.png';

  test('skips Finnhub profile lookup when holding already has stored logo', () {
    final existing = StockHolding(
      id: 'h-1',
      portfolioId: 'p-1',
      ticker: 'VOO',
      logoUrl: storedUrl,
    );
    final updated = existing.copyWith(shares: 5);

    expect(
      shouldSkipHoldingProfileLookup(
        logoStorageService: storageService,
        holding: updated,
        existing: existing,
      ),
      isTrue,
    );
  });

  test('does not skip when logo is empty or non-storage external URL', () {
    final noLogo = StockHolding(
      id: 'h-1',
      portfolioId: 'p-1',
      ticker: 'NVDA',
      logoUrl: '',
    );
    final externalLogo = StockHolding(
      id: 'h-2',
      portfolioId: 'p-1',
      ticker: 'AAPL',
      logoUrl: 'https://static2.finnhub.io/file/publicdatany/aapl.png',
    );

    expect(
      shouldSkipHoldingProfileLookup(
        logoStorageService: storageService,
        holding: noLogo,
      ),
      isFalse,
    );
    expect(
      shouldSkipHoldingProfileLookup(
        logoStorageService: storageService,
        holding: externalLogo,
      ),
      isFalse,
    );
  });

  test(
    'does not skip when ticker changed and new holding has no stored logo',
    () {
      final existing = StockHolding(
        id: 'h-1',
        portfolioId: 'p-1',
        ticker: 'VOO',
        logoUrl: storedUrl,
      );
      final renamed = existing.copyWith(ticker: 'QQQM', logoUrl: '');

      expect(
        shouldSkipHoldingProfileLookup(
          logoStorageService: storageService,
          holding: renamed,
          existing: existing,
        ),
        isFalse,
      );
    },
  );
}
