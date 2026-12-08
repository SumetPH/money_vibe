import 'package:flutter_test/flutter_test.dart';
import 'package:money_vibe/providers/sync_provider.dart';

import 'dart:async';

void main() {
  test('account and portfolio changes refresh shared data once', () async {
    var refreshCount = 0;
    final changedAt = DateTime.utc(2026, 9, 23, 1);
    final provider = SyncProvider(
      isAuthenticated: () => true,
      getSyncLogs: () async => {'accounts': changedAt, 'portfolio': changedAt},
      loaders: const {},
      refreshers: {SyncModule.accounts: () async => refreshCount++},
    );

    await provider.checkAndSync();

    expect(refreshCount, 1);
  });

  test(
    'initial load establishes checkpoints without reloading providers',
    () async {
      var logReads = 0;
      var initialLoads = 0;
      var refreshes = 0;
      final baseline = DateTime.utc(2026, 9, 23, 1);
      final provider = SyncProvider(
        isAuthenticated: () => true,
        getSyncLogs: () async {
          logReads++;
          return {'accounts': baseline};
        },
        loaders: {SyncModule.accounts: () async => initialLoads++},
        refreshers: {SyncModule.accounts: () async => refreshes++},
      );

      await provider.initialize();

      expect(logReads, 2);
      expect(initialLoads, 1);
      expect(refreshes, 0);
    },
  );

  test(
    'initial load refreshes a module changed while data was loading',
    () async {
      var logReads = 0;
      var refreshes = 0;
      final before = DateTime.utc(2026, 9, 23, 1);
      final after = DateTime.utc(2026, 9, 23, 1, 1);
      final provider = SyncProvider(
        isAuthenticated: () => true,
        getSyncLogs: () async => {
          'transactions': logReads++ == 0 ? before : after,
        },
        loaders: {SyncModule.transactions: () async {}},
        refreshers: {SyncModule.transactions: () async => refreshes++},
      );

      await provider.initialize();

      expect(refreshes, 1);
    },
  );

  test('failed refresh remains eligible after the cooldown', () async {
    var now = DateTime.utc(2026, 9, 23, 1);
    var attempts = 0;
    final provider = SyncProvider(
      isAuthenticated: () => true,
      getSyncLogs: () async => {'budgets': DateTime.utc(2026, 9, 23)},
      loaders: const {},
      refreshers: {
        SyncModule.budgets: () async {
          attempts++;
          if (attempts == 1) throw StateError('offline');
        },
      },
      now: () => now,
    );

    await expectLater(provider.checkAndSync(), throwsStateError);
    now = now.add(const Duration(seconds: 31));
    await provider.checkAndSync();

    expect(attempts, 2);
  });

  test('concurrent checks share one remote read', () async {
    var logReads = 0;
    final response = Completer<Map<String, DateTime>>();
    final provider = SyncProvider(
      isAuthenticated: () => true,
      getSyncLogs: () {
        logReads++;
        return response.future;
      },
      loaders: const {},
      refreshers: const {},
    );

    final first = provider.checkAndSync();
    final second = provider.checkAndSync();
    response.complete({});
    await Future.wait([first, second]);

    expect(logReads, 1);
  });

  test('checks wait for an in-flight initial load', () async {
    var logReads = 0;
    final initialLoad = Completer<void>();
    final provider = SyncProvider(
      isAuthenticated: () => true,
      getSyncLogs: () async {
        logReads++;
        return {};
      },
      loaders: {SyncModule.accounts: () => initialLoad.future},
      refreshers: const {},
    );

    final initialization = provider.initialize();
    final check = provider.checkAndSync();
    expect(identical(initialization, check), isTrue);

    initialLoad.complete();
    await Future.wait([initialization, check]);

    expect(logReads, 2);
  });

  test('cooldown suppresses repeated eligible triggers', () async {
    var now = DateTime.utc(2026, 9, 23, 1);
    var logReads = 0;
    final provider = SyncProvider(
      isAuthenticated: () => true,
      getSyncLogs: () async {
        logReads++;
        return {};
      },
      loaders: const {},
      refreshers: const {},
      now: () => now,
    );

    await provider.checkAndSync();
    now = now.add(const Duration(seconds: 29));
    await provider.checkAndSync();
    now = now.add(const Duration(seconds: 2));
    await provider.checkAndSync();

    expect(logReads, 2);
  });

  test('signed-out checks perform no remote work', () async {
    var logReads = 0;
    final provider = SyncProvider(
      isAuthenticated: () => false,
      getSyncLogs: () async {
        logReads++;
        return {};
      },
      loaders: const {},
      refreshers: const {},
    );

    await provider.checkAndSync();

    expect(logReads, 0);
  });

  test(
    'failed sync-log reads remain distinguishable from empty logs',
    () async {
      var now = DateTime.utc(2026, 9, 23, 1);
      var reads = 0;
      final provider = SyncProvider(
        isAuthenticated: () => true,
        getSyncLogs: () async {
          reads++;
          if (reads == 1) throw StateError('offline');
          return {};
        },
        loaders: const {},
        refreshers: const {},
        now: () => now,
      );

      await expectLater(provider.checkAndSync(), throwsStateError);
      now = now.add(const Duration(seconds: 31));
      await provider.checkAndSync();

      expect(reads, 2);
    },
  );

  test(
    'initial load marks loaded modules ready and failed modules failed',
    () async {
      final provider = SyncProvider(
        isAuthenticated: () => true,
        getSyncLogs: () async => {},
        loaders: {
          SyncModule.accounts: () async {},
          SyncModule.transactions: () async => throw StateError('offline'),
        },
        refreshers: const {},
      );

      await expectLater(provider.initialize(), throwsStateError);

      expect(provider.readinessOf({SyncModule.accounts}), DataReadiness.ready);
      expect(
        provider.readinessOf({SyncModule.transactions}),
        DataReadiness.failed,
      );
      expect(
        provider.readinessOf({SyncModule.accounts, SyncModule.transactions}),
        DataReadiness.failed,
      );
    },
  );

  test('portfolio readiness follows accounts', () async {
    final provider = SyncProvider(
      isAuthenticated: () => true,
      getSyncLogs: () async => {},
      loaders: {SyncModule.accounts: () async {}},
      refreshers: const {},
    );

    expect(
      provider.readinessOf({SyncModule.portfolio}),
      DataReadiness.notLoaded,
    );
    await provider.initialize();

    expect(provider.readinessOf({SyncModule.portfolio}), DataReadiness.ready);
  });

  test('initial load does not background-refresh a failed module', () async {
    var logReads = 0;
    var refreshes = 0;
    final provider = SyncProvider(
      isAuthenticated: () => true,
      getSyncLogs: () async => {
        'budgets': DateTime.utc(2026, 9, 23, 1, logReads++),
      },
      loaders: {SyncModule.budgets: () async => throw StateError('offline')},
      refreshers: {SyncModule.budgets: () async => refreshes++},
    );

    await expectLater(provider.initialize(), throwsStateError);

    expect(refreshes, 0);
    expect(provider.readinessOf({SyncModule.budgets}), DataReadiness.failed);
  });

  test('reset returns every module to not loaded', () async {
    final provider = SyncProvider(
      isAuthenticated: () => true,
      getSyncLogs: () async => {},
      loaders: {SyncModule.categories: () async {}},
      refreshers: const {},
    );

    await provider.initialize();
    provider.reset();

    expect(
      provider.readinessOf({SyncModule.categories}),
      DataReadiness.notLoaded,
    );
  });

  test('reset clears checkpoints and cooldown for a new user', () async {
    var reads = 0;
    final provider = SyncProvider(
      isAuthenticated: () => true,
      getSyncLogs: () async {
        reads++;
        return {};
      },
      loaders: const {},
      refreshers: const {},
    );

    await provider.checkAndSync();
    provider.reset();
    await provider.checkAndSync();

    expect(reads, 2);
  });

  group('manual refresh', () {
    test('reloads modules even when sync logs are unchanged', () async {
      var now = DateTime.utc(2026, 9, 23, 1);
      var loads = 0;
      final provider = SyncProvider(
        isAuthenticated: () => true,
        getSyncLogs: () async => {'accounts': DateTime.utc(2026, 9, 23)},
        loaders: {SyncModule.accounts: () async => loads++},
        refreshers: const {},
        now: () => now,
      );

      await provider.initialize();
      await provider.refresh({SyncModule.portfolio});
      await provider.refresh({SyncModule.accounts});

      expect(loads, 3);
    });

    test('waits for an in-flight initial load instead of reloading', () async {
      var loads = 0;
      final initialLoad = Completer<void>();
      final provider = SyncProvider(
        isAuthenticated: () => true,
        getSyncLogs: () async => {},
        loaders: {
          SyncModule.budgets: () {
            loads++;
            return initialLoad.future;
          },
        },
        refreshers: const {},
      );

      final initialization = provider.initialize();
      final refresh = provider.refresh({SyncModule.budgets});
      initialLoad.complete();
      await Future.wait([initialization, refresh]);

      expect(loads, 1);
      expect(provider.readinessOf({SyncModule.budgets}), DataReadiness.ready);
    });

    test('recovers a module whose initial load failed', () async {
      var attempts = 0;
      final provider = SyncProvider(
        isAuthenticated: () => true,
        getSyncLogs: () async => {},
        loaders: {
          SyncModule.transactions: () async {
            if (attempts++ == 0) throw StateError('offline');
          },
        },
        refreshers: const {},
      );

      await expectLater(provider.initialize(), throwsStateError);
      await provider.refresh({SyncModule.transactions});

      expect(
        provider.readinessOf({SyncModule.transactions}),
        DataReadiness.ready,
      );
    });

    test('keeps a ready module ready when the refresh fails', () async {
      var attempts = 0;
      final provider = SyncProvider(
        isAuthenticated: () => true,
        getSyncLogs: () async => {},
        loaders: {
          SyncModule.categories: () async {
            if (attempts++ > 0) throw StateError('offline');
          },
        },
        refreshers: const {},
      );

      await provider.initialize();

      await expectLater(
        provider.refresh({SyncModule.categories}),
        throwsStateError,
      );
      expect(
        provider.readinessOf({SyncModule.categories}),
        DataReadiness.ready,
      );
    });

    test('background sync skips modules it just reloaded', () async {
      var now = DateTime.utc(2026, 9, 23, 1);
      var changedAt = DateTime.utc(2026, 9, 23);
      var refreshes = 0;
      final provider = SyncProvider(
        isAuthenticated: () => true,
        getSyncLogs: () async => {'recurring': changedAt},
        loaders: {SyncModule.recurring: () async {}},
        refreshers: {SyncModule.recurring: () async => refreshes++},
        now: () => now,
      );

      await provider.initialize();
      changedAt = DateTime.utc(2026, 9, 23, 1);
      await provider.refresh({SyncModule.recurring});
      now = now.add(const Duration(minutes: 1));
      await provider.checkAndSync();

      expect(refreshes, 0);
    });

    test('concurrent refreshes of the same modules share one load', () async {
      var loads = 0;
      final load = Completer<void>();
      final provider = SyncProvider(
        isAuthenticated: () => true,
        getSyncLogs: () async => {},
        loaders: {
          SyncModule.cashFlow: () {
            loads++;
            return load.future;
          },
        },
        refreshers: const {},
      );

      final first = provider.refresh({SyncModule.cashFlow});
      final second = provider.refresh({SyncModule.cashFlow});
      load.complete();
      await Future.wait([first, second]);

      expect(loads, 1);
    });
  });

  group('prioritized & progressive initial load', () {
    test(
      'notifies listeners immediately as each module finishes without waiting for slower ones',
      () async {
        final accountsDone = Completer<void>();
        final budgetsDone = Completer<void>();
        final provider = SyncProvider(
          isAuthenticated: () => true,
          getSyncLogs: () async => {},
          loaders: {
            SyncModule.accounts: () => accountsDone.future,
            SyncModule.budgets: () => budgetsDone.future,
          },
          refreshers: const {},
        );

        var accountsReadyNotifications = 0;
        provider.addListener(() {
          if (provider.readinessOf({SyncModule.accounts}) ==
              DataReadiness.ready) {
            accountsReadyNotifications++;
          }
        });

        final initialization = provider.initialize();
        accountsDone.complete();
        await Future<void>.delayed(Duration.zero);

        expect(
          provider.readinessOf({SyncModule.accounts}),
          DataReadiness.ready,
        );
        expect(
          provider.readinessOf({SyncModule.budgets}),
          DataReadiness.loading,
        );
        expect(accountsReadyNotifications, 1);

        budgetsDone.complete();
        await initialization;
        expect(provider.readinessOf({SyncModule.budgets}), DataReadiness.ready);
      },
    );

    test(
      'marks all modules loading upfront and starts priority stage before secondary stage',
      () async {
        final stage1 = Completer<void>();
        final started = <SyncModule>[];
        final provider = SyncProvider(
          isAuthenticated: () => true,
          getSyncLogs: () async => {},
          priorityModules: const {SyncModule.accounts, SyncModule.transactions},
          loaders: {
            SyncModule.accounts: () {
              started.add(SyncModule.accounts);
              return stage1.future;
            },
            SyncModule.transactions: () async {
              started.add(SyncModule.transactions);
            },
            SyncModule.budgets: () async {
              started.add(SyncModule.budgets);
            },
            SyncModule.categories: () async {
              started.add(SyncModule.categories);
            },
          },
          refreshers: const {},
        );

        final initialization = provider.initialize();
        await Future<void>.delayed(Duration.zero);

        expect(
          started,
          containsAll([SyncModule.accounts, SyncModule.transactions]),
        );
        expect(started, isNot(contains(SyncModule.budgets)));
        expect(started, isNot(contains(SyncModule.categories)));
        expect(
          provider.readinessOf({SyncModule.budgets, SyncModule.categories}),
          DataReadiness.loading,
        );
        expect(
          provider.readinessOf({SyncModule.transactions}),
          DataReadiness.ready,
        );

        stage1.complete();
        await initialization;

        expect(
          started,
          containsAll([
            SyncModule.accounts,
            SyncModule.transactions,
            SyncModule.budgets,
            SyncModule.categories,
          ]),
        );
      },
    );

    test(
      'starts Stage 1 loader immediately without waiting for initial sync_logs read',
      () async {
        final beforeLogs = Completer<Map<String, DateTime>>();
        var logReads = 0;
        var stage1Started = false;
        var refreshes = 0;
        final provider = SyncProvider(
          isAuthenticated: () => true,
          getSyncLogs: () {
            if (logReads++ == 0) return beforeLogs.future;
            return Future.value({
              'accounts': DateTime.utc(2026, 11, 29, 10, 5),
            });
          },
          priorityModules: const {SyncModule.accounts},
          loaders: {
            SyncModule.accounts: () async {
              stage1Started = true;
            },
          },
          refreshers: {
            SyncModule.accounts: () async {
              refreshes++;
            },
          },
        );

        final initialization = provider.initialize();
        await Future<void>.delayed(Duration.zero);

        expect(stage1Started, isTrue);
        expect(
          provider.readinessOf({SyncModule.accounts}),
          DataReadiness.ready,
        );

        beforeLogs.complete({'accounts': DateTime.utc(2026, 11, 29, 10, 0)});
        await initialization;
        expect(refreshes, 1);
      },
    );

    test(
      'propagates initial sync_logs failure cleanly without unhandled async error',
      () async {
        final beforeLogs = Completer<Map<String, DateTime>>();
        final stage1 = Completer<void>();
        final provider = SyncProvider(
          isAuthenticated: () => true,
          getSyncLogs: () => beforeLogs.future,
          priorityModules: const {SyncModule.accounts},
          loaders: {SyncModule.accounts: () => stage1.future},
          refreshers: const {},
        );

        final initialization = provider.initialize();
        beforeLogs.completeError(StateError('sync_logs failed'));
        await Future<void>.delayed(Duration.zero);
        stage1.complete();

        await expectLater(initialization, throwsStateError);
      },
    );

    test(
      'cache hit marks priority modules ready immediately and skips loader when sync_logs matches',
      () async {
        final ts = DateTime.utc(2026, 12, 1, 4, 0);
        final logsCompleter = Completer<Map<String, DateTime>>();
        var accountsLoads = 0;
        var transactionsLoads = 0;
        var accountsRefreshes = 0;
        var transactionsRefreshes = 0;
        var budgetsLoads = 0;
        final syncedCalls = <(SyncModule, DateTime)>[];

        final provider = SyncProvider(
          isAuthenticated: () => true,
          getSyncLogs: () => logsCompleter.future,
          priorityModules: const {SyncModule.accounts, SyncModule.transactions},
          hydrateCache: () async => {
            SyncModule.accounts: ts,
            SyncModule.transactions: ts,
          },
          onModuleSynced: (module, syncedAt) async {
            syncedCalls.add((module, syncedAt));
          },
          loaders: {
            SyncModule.accounts: () async => accountsLoads++,
            SyncModule.transactions: () async => transactionsLoads++,
            SyncModule.budgets: () async => budgetsLoads++,
          },
          refreshers: {
            SyncModule.accounts: () async => accountsRefreshes++,
            SyncModule.transactions: () async => transactionsRefreshes++,
          },
        );

        final initFuture = provider.initialize();
        await Future<void>.delayed(Duration.zero);

        expect(
          provider.readinessOf({SyncModule.accounts, SyncModule.transactions}),
          DataReadiness.ready,
        );
        expect(accountsLoads, 0);
        expect(transactionsLoads, 0);
        expect(budgetsLoads, 1);

        logsCompleter.complete({
          'accounts': ts,
          'transactions': ts,
          'budgets': ts,
        });
        await initFuture;

        expect(accountsRefreshes, 0);
        expect(transactionsRefreshes, 0);
        expect(syncedCalls, [(SyncModule.budgets, ts)]);
      },
    );

    test(
      'cache hit with newer remote sync_logs refreshes in background and invokes onModuleSynced',
      () async {
        final cachedTs = DateTime.utc(2026, 12, 1, 4, 0);
        final newerTs = DateTime.utc(2026, 12, 1, 4, 5);
        var accountsRefreshes = 0;
        var transactionsRefreshes = 0;
        final syncedCalls = <(SyncModule, DateTime)>[];

        final provider = SyncProvider(
          isAuthenticated: () => true,
          getSyncLogs: () async => {
            'accounts': newerTs,
            'transactions': cachedTs,
          },
          priorityModules: const {SyncModule.accounts, SyncModule.transactions},
          hydrateCache: () async => {
            SyncModule.accounts: cachedTs,
            SyncModule.transactions: cachedTs,
          },
          onModuleSynced: (module, syncedAt) async {
            syncedCalls.add((module, syncedAt));
          },
          loaders: {
            SyncModule.accounts: () async {},
            SyncModule.transactions: () async {},
          },
          refreshers: {
            SyncModule.accounts: () async => accountsRefreshes++,
            SyncModule.transactions: () async => transactionsRefreshes++,
          },
        );

        await provider.initialize();

        expect(accountsRefreshes, 1);
        expect(transactionsRefreshes, 0);
        expect(syncedCalls, [(SyncModule.accounts, newerTs)]);
      },
    );

    test(
      'failed getSyncLogs during background revalidation does not downgrade hydrated ready modules',
      () async {
        final cachedTs = DateTime.utc(2026, 12, 1, 4, 0);

        final provider = SyncProvider(
          isAuthenticated: () => true,
          getSyncLogs: () async => throw StateError('offline'),
          priorityModules: const {SyncModule.accounts, SyncModule.transactions},
          hydrateCache: () async => {
            SyncModule.accounts: cachedTs,
            SyncModule.transactions: cachedTs,
          },
          loaders: {
            SyncModule.accounts: () async {},
            SyncModule.transactions: () async {},
          },
          refreshers: const {},
        );

        await provider.initialize();

        expect(
          provider.readinessOf({SyncModule.accounts, SyncModule.transactions}),
          DataReadiness.ready,
        );
      },
    );

    test(
      'primaryTabs cache hit marks all 4 main tabs ready immediately and refreshes only newer remote modules',
      () async {
        final cachedTs = DateTime.utc(2026, 12, 1, 4, 0);
        final newerTs = DateTime.utc(2026, 12, 1, 4, 5);
        final logsCompleter = Completer<Map<String, DateTime>>();
        final loads = <SyncModule, int>{};
        final refreshes = <SyncModule, int>{};
        final syncedCalls = <(SyncModule, DateTime)>[];

        final provider = SyncProvider(
          isAuthenticated: () => true,
          getSyncLogs: () => logsCompleter.future,
          priorityModules: ScreenModules.primaryTabs,
          hydrateCache: () async => {
            SyncModule.accounts: cachedTs,
            SyncModule.transactions: cachedTs,
            SyncModule.categories: cachedTs,
            SyncModule.budgets: cachedTs,
          },
          onModuleSynced: (module, syncedAt) async {
            syncedCalls.add((module, syncedAt));
          },
          loaders: {
            SyncModule.accounts: () async => loads[SyncModule.accounts] =
                (loads[SyncModule.accounts] ?? 0) + 1,
            SyncModule.transactions: () async =>
                loads[SyncModule.transactions] =
                    (loads[SyncModule.transactions] ?? 0) + 1,
            SyncModule.categories: () async => loads[SyncModule.categories] =
                (loads[SyncModule.categories] ?? 0) + 1,
            SyncModule.budgets: () async => loads[SyncModule.budgets] =
                (loads[SyncModule.budgets] ?? 0) + 1,
            SyncModule.recurring: () async => loads[SyncModule.recurring] =
                (loads[SyncModule.recurring] ?? 0) + 1,
            SyncModule.cashFlow: () async => loads[SyncModule.cashFlow] =
                (loads[SyncModule.cashFlow] ?? 0) + 1,
          },
          refreshers: {
            SyncModule.accounts: () async => refreshes[SyncModule.accounts] =
                (refreshes[SyncModule.accounts] ?? 0) + 1,
            SyncModule.transactions: () async =>
                refreshes[SyncModule.transactions] =
                    (refreshes[SyncModule.transactions] ?? 0) + 1,
            SyncModule.categories: () async =>
                refreshes[SyncModule.categories] =
                    (refreshes[SyncModule.categories] ?? 0) + 1,
            SyncModule.budgets: () async => refreshes[SyncModule.budgets] =
                (refreshes[SyncModule.budgets] ?? 0) + 1,
          },
        );

        final initFuture = provider.initialize();
        await Future<void>.delayed(Duration.zero);

        expect(
          provider.readinessOf(ScreenModules.accounts),
          DataReadiness.ready,
        );
        expect(
          provider.readinessOf(ScreenModules.budgets),
          DataReadiness.ready,
        );
        expect(
          provider.readinessOf(ScreenModules.transactions),
          DataReadiness.ready,
        );
        expect(
          provider.readinessOf(ScreenModules.statistics),
          DataReadiness.ready,
        );
        expect(loads[SyncModule.accounts], isNull);
        expect(loads[SyncModule.transactions], isNull);
        expect(loads[SyncModule.categories], isNull);
        expect(loads[SyncModule.budgets], isNull);
        expect(loads[SyncModule.recurring], 1);
        expect(loads[SyncModule.cashFlow], 1);

        logsCompleter.complete({
          'accounts': cachedTs,
          'transactions': cachedTs,
          'categories': cachedTs,
          'budgets': newerTs,
          'recurring': cachedTs,
          'cash_flow': cachedTs,
        });
        await initFuture;

        expect(refreshes[SyncModule.accounts], isNull);
        expect(refreshes[SyncModule.transactions], isNull);
        expect(refreshes[SyncModule.categories], isNull);
        expect(refreshes[SyncModule.budgets], 1);
        expect(
          syncedCalls,
          containsAll([
            (SyncModule.recurring, cachedTs),
            (SyncModule.cashFlow, cachedTs),
            (SyncModule.budgets, newerTs),
          ]),
        );
      },
    );

    test(
      'primaryTabs loads all 4 primary modules in Stage 1 before recurring and cashFlow on cache miss',
      () async {
        final stage1 = Completer<void>();
        final started = <SyncModule>[];

        final provider = SyncProvider(
          isAuthenticated: () => true,
          getSyncLogs: () async => {},
          priorityModules: ScreenModules.primaryTabs,
          loaders: {
            SyncModule.accounts: () {
              started.add(SyncModule.accounts);
              return stage1.future;
            },
            SyncModule.transactions: () async =>
                started.add(SyncModule.transactions),
            SyncModule.categories: () async =>
                started.add(SyncModule.categories),
            SyncModule.budgets: () async => started.add(SyncModule.budgets),
            SyncModule.recurring: () async => started.add(SyncModule.recurring),
            SyncModule.cashFlow: () async => started.add(SyncModule.cashFlow),
          },
          refreshers: const {},
        );

        final initFuture = provider.initialize();
        await Future<void>.delayed(Duration.zero);

        expect(
          started,
          containsAll([
            SyncModule.accounts,
            SyncModule.transactions,
            SyncModule.categories,
            SyncModule.budgets,
          ]),
        );
        expect(started, isNot(contains(SyncModule.recurring)));
        expect(started, isNot(contains(SyncModule.cashFlow)));

        stage1.complete();
        await initFuture;

        expect(
          started,
          containsAll([SyncModule.recurring, SyncModule.cashFlow]),
        );
      },
    );
  });

  group('markLocalMutation & decoupled portfolio refresher', () {
    test(
      'advances local timestamp and cache syncedAt so next checkAndSync skips echo reload',
      () async {
        var now = DateTime.utc(2026, 12, 8, 7, 0);
        var remoteTxTime = DateTime.utc(2026, 12, 8, 7, 0);
        var txRefreshes = 0;
        final syncedCallbacks = <SyncModule, DateTime>{};

        final provider = SyncProvider(
          isAuthenticated: () => true,
          getSyncLogs: () async => {'transactions': remoteTxTime},
          loaders: {SyncModule.transactions: () async {}},
          refreshers: {SyncModule.transactions: () async => txRefreshes++},
          onModuleSynced: (module, syncedAt) async {
            syncedCallbacks[module] = syncedAt;
          },
          now: () => now,
        );

        await provider.initialize();
        expect(txRefreshes, 0);

        // Simulate local write advancing server sync_logs
        remoteTxTime = DateTime.utc(2026, 12, 8, 7, 0, 5);
        await provider.markLocalMutation({SyncModule.transactions});
        expect(syncedCallbacks[SyncModule.transactions], remoteTxTime);

        // Next checkAndSync after cooldown must NOT re-download transactions
        now = now.add(const Duration(seconds: 31));
        await provider.checkAndSync();
        expect(txRefreshes, 0);

        // Concurrent edit from another device advances server timestamp further
        remoteTxTime = DateTime.utc(2026, 12, 8, 7, 1, 0);
        now = now.add(const Duration(seconds: 31));
        await provider.checkAndSync();
        expect(txRefreshes, 1);
      },
    );

    test(
      'uses provided serverTimestamps without issuing an extra getSyncLogs read',
      () async {
        var now = DateTime.utc(2026, 12, 8, 7, 0);
        var logReads = 0;
        var remotePortfolioTime = DateTime.utc(2026, 12, 8, 7, 0);
        var accountRefreshes = 0;
        final syncedCallbacks = <SyncModule, DateTime>{};

        final provider = SyncProvider(
          isAuthenticated: () => true,
          getSyncLogs: () async {
            logReads++;
            return {'portfolio': remotePortfolioTime};
          },
          loaders: {SyncModule.accounts: () async {}},
          refreshers: {SyncModule.accounts: () async => accountRefreshes++},
          onModuleSynced: (module, syncedAt) async {
            syncedCallbacks[module] = syncedAt;
          },
          now: () => now,
        );

        await provider.initialize();
        final readsAfterInit = logReads;

        remotePortfolioTime = DateTime.utc(2026, 12, 8, 7, 0, 10);
        await provider.markLocalMutation(
          {SyncModule.portfolio},
          serverTimestamps: {SyncModule.portfolio: remotePortfolioTime},
        );
        expect(logReads, readsAfterInit);
        expect(syncedCallbacks[SyncModule.accounts], remotePortfolioTime);

        now = now.add(const Duration(seconds: 31));
        await provider.checkAndSync();
        expect(accountRefreshes, 0);
      },
    );

    test(
      'degrades safely when reading remote sync_logs fails during markLocalMutation',
      () async {
        var now = DateTime.utc(2026, 12, 8, 7, 0);
        var failReads = false;
        var remoteTxTime = DateTime.utc(2026, 12, 8, 7, 0);
        var txRefreshes = 0;

        final provider = SyncProvider(
          isAuthenticated: () => true,
          getSyncLogs: () async {
            if (failReads) throw StateError('network timeout');
            return {'transactions': remoteTxTime};
          },
          loaders: {SyncModule.transactions: () async {}},
          refreshers: {SyncModule.transactions: () async => txRefreshes++},
          now: () => now,
        );

        await provider.initialize();

        remoteTxTime = DateTime.utc(2026, 12, 8, 7, 0, 5);
        failReads = true;
        // Must not throw
        await provider.markLocalMutation({SyncModule.transactions});

        // Next successful sync check reconciles safely
        failReads = false;
        now = now.add(const Duration(seconds: 31));
        await provider.checkAndSync();
        expect(txRefreshes, 1);
      },
    );

    test(
      'routes accounts-only changes to accounts refresher and portfolio changes to portfolio refresher',
      () async {
        var now = DateTime.utc(2026, 12, 8, 7, 0);
        var accountsTime = DateTime.utc(2026, 12, 8, 7, 0);
        var portfolioTime = DateTime.utc(2026, 12, 8, 7, 0);
        var accountsOnlyRefreshes = 0;
        var portfolioRefreshes = 0;

        final provider = SyncProvider(
          isAuthenticated: () => true,
          getSyncLogs: () async => {
            'accounts': accountsTime,
            'portfolio': portfolioTime,
          },
          loaders: {SyncModule.accounts: () async {}},
          refreshers: {
            SyncModule.accounts: () async => accountsOnlyRefreshes++,
            SyncModule.portfolio: () async => portfolioRefreshes++,
          },
          now: () => now,
        );

        await provider.initialize();

        // Only accounts changed
        accountsTime = DateTime.utc(2026, 12, 8, 7, 1);
        now = now.add(const Duration(seconds: 31));
        await provider.checkAndSync();
        expect(accountsOnlyRefreshes, 1);
        expect(portfolioRefreshes, 0);

        // Portfolio changed
        portfolioTime = DateTime.utc(2026, 12, 8, 7, 2);
        now = now.add(const Duration(seconds: 31));
        await provider.checkAndSync();
        expect(accountsOnlyRefreshes, 1);
        expect(portfolioRefreshes, 1);
      },
    );
  });
}
