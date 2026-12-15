import 'package:flutter/foundation.dart';

typedef SyncLogReader = Future<Map<String, DateTime>> Function();
typedef SyncRefreshCallback = Future<void> Function();

enum SyncModule {
  accounts,
  portfolio,
  categories,
  transactions,
  budgets,
  recurring,
  cashFlow;

  SyncModule get refreshTarget => this == portfolio ? accounts : this;

  /// ชื่อ module ใน sync_logs (module_name)
  String get key => this == cashFlow ? 'cash_flow' : name;

  static SyncModule? fromKey(String key) {
    for (final module in values) {
      if (module.key == key) return module;
    }
    return null;
  }
}

/// ความพร้อมของข้อมูล module: `ready` คือเคยโหลดสำเร็จแล้วอย่างน้อยหนึ่งครั้ง
/// ส่วน `failed` ใช้เฉพาะ module ที่ยังไม่เคยโหลดสำเร็จ
enum DataReadiness { notLoaded, loading, ready, failed }

class SyncProvider extends ChangeNotifier {
  final bool Function() isAuthenticated;
  final SyncLogReader getSyncLogs;

  /// โหลดข้อมูลเต็มของแต่ละ module (ใช้ตอน Initial Load)
  final Map<SyncModule, SyncRefreshCallback> loaders;

  /// โหลดเฉพาะข้อมูลที่ Background Sync ต้องใช้
  final Map<SyncModule, SyncRefreshCallback> refreshers;
  final Set<SyncModule> priorityModules;
  final DateTime Function() _now;
  final Duration cooldown;

  final Map<SyncModule, DateTime> _localTimestamps = {};
  final Map<SyncModule, DataReadiness> _readiness = {};
  Future<void>? _activeCheck;
  Future<void>? _activeInitialization;
  int _generation = 0;
  int? _initializationGeneration;
  Future<void>? _previousUserOperations;
  final Map<String, Future<void>> _activeRefreshes = {};
  DateTime? _lastCheckTime;

  // A failed initial log read must not disable subsequent checks.
  bool get canCheckForChanges =>
      _activeInitialization == null &&
      _readiness.containsValue(DataReadiness.ready);

  /// สถานะรวม: มีตัวไหนล้มเหลวถือว่าล้มเหลว, ทุกตัวพร้อมถือว่าพร้อม
  DataReadiness readinessOf(Iterable<SyncModule> modules) {
    final states = modules
        .map((module) => _readiness[module.refreshTarget])
        .toList();
    if (states.contains(DataReadiness.failed)) return DataReadiness.failed;
    if (states.every((state) => state == DataReadiness.ready)) {
      return DataReadiness.ready;
    }
    if (states.contains(DataReadiness.loading)) return DataReadiness.loading;
    return DataReadiness.notLoaded;
  }

  SyncProvider({
    required this.isAuthenticated,
    required this.getSyncLogs,
    required this.loaders,
    required this.refreshers,
    this.priorityModules = const {},
    DateTime Function()? now,
    this.cooldown = const Duration(seconds: 30),
  }) : _now = now ?? DateTime.now;

  Future<void> checkAndSync({bool force = false}) {
    final activeInitialization = _activeInitialization;
    if (activeInitialization != null) return activeInitialization;

    final activeCheck = _activeCheck;
    if (activeCheck != null) return activeCheck;

    final check = _runCheck(force);
    _activeCheck = check;
    return check;
  }

  Future<void> _runCheck(bool force) async {
    final generation = _generation;
    final previousUserOperations = _previousUserOperations;
    try {
      if (previousUserOperations != null) await previousUserOperations;
      if (generation != _generation) return;
      await _checkAndSync(force);
    } finally {
      _activeCheck = null;
    }
  }

  /// Manual Refresh: โหลด [modules] ใหม่ทั้งหมดโดยไม่ดู sync_logs และไม่ติด cooldown
  Future<void> refresh(Set<SyncModule> modules) {
    final targets = modules.map((module) => module.refreshTarget).toSet()
      ..retainAll(loaders.keys);
    final key = (targets.map((module) => module.index).toList()..sort()).join(
      ',',
    );

    final activeRefresh = _activeRefreshes[key];
    if (activeRefresh != null) return activeRefresh;

    late final Future<void> refresh;
    refresh = _runRefresh(targets).whenComplete(() {
      if (identical(_activeRefreshes[key], refresh)) {
        _activeRefreshes.remove(key);
      }
    });
    _activeRefreshes[key] = refresh;
    return refresh;
  }

  Future<void> _runRefresh(Set<SyncModule> targets) async {
    final generation = _generation;
    final previousUserOperations = _previousUserOperations;
    if (previousUserOperations != null) await previousUserOperations;
    if (generation != _generation) return;
    final activeInitialization = _activeInitialization;
    if (activeInitialization != null) {
      // Initial Load กำลังโหลด module เดียวกันอยู่ รอผลแทนการยิงซ้ำ
      // แล้วโหลดใหม่เฉพาะ module ที่ยังไม่พร้อม
      try {
        await activeInitialization;
      } catch (_) {}
      if (generation != _generation) return;
      targets.removeWhere(
        (module) => _readiness[module] == DataReadiness.ready,
      );
      if (targets.isEmpty) return;
    }

    final activeCheck = _activeCheck;
    if (activeCheck != null) {
      try {
        await activeCheck;
      } catch (_) {}
    }
    if (generation != _generation) return;

    if (!isAuthenticated()) {
      _throwFirstError(await _loadModules(targets));
      return;
    }

    // อ่าน log ก่อนโหลด เพื่อให้การแก้ที่เกิดระหว่างโหลดยังถูก Background Sync เก็บต่อ
    final logs = await _readRemoteLogs();
    if (generation != _generation) return;
    final errors = await _loadModules(targets);
    if (generation != _generation) return;
    for (final entry in logs.entries) {
      final target = entry.key.refreshTarget;
      if (targets.contains(target) && !errors.containsKey(target)) {
        _localTimestamps[entry.key] = entry.value;
      }
    }
    _throwFirstError(errors);
  }

  Future<void> initialize() {
    final activeInitialization = _activeInitialization;
    if (activeInitialization != null) {
      if (_initializationGeneration == _generation) return activeInitialization;
      return _initializeAfterPreviousUser(activeInitialization, _generation);
    }

    _initializationGeneration = _generation;
    final initialization = _runInitialization(
      _generation,
      _previousUserOperations,
    );
    _activeInitialization = initialization;
    return initialization;
  }

  Future<void> _initializeAfterPreviousUser(
    Future<void> previous,
    int generation,
  ) async {
    try {
      await previous;
    } catch (_) {}
    if (generation == _generation) await initialize();
  }

  Future<void> _runInitialization(
    int generation,
    Future<void>? previousUserOperations,
  ) async {
    try {
      if (previousUserOperations != null) await previousUserOperations;
      final activeCheck = _activeCheck;
      if (activeCheck != null) await activeCheck;
      if (generation != _generation) return;
      await _initialize(generation);
    } finally {
      _activeInitialization = null;
    }
  }

  Future<void> _initialize(int generation) async {
    final allTargets = loaders.keys.toSet();
    final priorityTargets =
        priorityModules.map((module) => module.refreshTarget).toSet()
          ..retainAll(allTargets);
    final remainingTargets = allTargets.difference(priorityTargets);

    if (!isAuthenticated()) {
      _markModulesLoading(allTargets);
      final errors = await _loadStagedModules(
        generation,
        priorityTargets: priorityTargets,
        remainingTargets: remainingTargets,
      );
      if (generation != _generation) return;
      _throwFirstError(errors);
      return;
    }

    _markModulesLoading(allTargets);

    // เริ่มอ่าน sync_logs (before) พร้อม Stage 1 เพื่อไม่ให้เสีย 1 round-trip ก่อนเริ่มโหลด
    // จับ error ไว้ล่วงหน้าเพื่อกัน unhandled async exception ระหว่างรอโหลด Stage 1/2
    final beforeFuture = _readRemoteLogs()
        .then<(Map<SyncModule, DateTime>?, (Object, StackTrace)?)>(
          (logs) => (logs, null),
          onError: (Object error, StackTrace stackTrace) =>
              (null, (error, stackTrace)),
        );

    final errors = await _loadStagedModules(
      generation,
      priorityTargets: priorityTargets,
      remainingTargets: remainingTargets,
    );
    if (generation != _generation) return;

    final (before, beforeError) = await beforeFuture;
    if (generation != _generation) return;
    if (beforeError != null) {
      Error.throwWithStackTrace(beforeError.$1, beforeError.$2);
    }
    final after = await _readRemoteLogs();
    if (generation != _generation) return;

    // Only acknowledge changes covered by successful loads.
    bool ready(SyncModule module) =>
        _readiness[module.refreshTarget] == DataReadiness.ready;
    for (final entry in before!.entries) {
      if (ready(entry.key)) _localTimestamps[entry.key] = entry.value;
    }
    await _refreshChanged({
      for (final entry in after.entries)
        if (ready(entry.key)) entry.key: entry.value,
    });
    if (generation != _generation) return;
    _lastCheckTime = _now();
    _throwFirstError(errors);
  }

  Future<Map<SyncModule, (Object, StackTrace)>> _loadStagedModules(
    int generation, {
    required Set<SyncModule> priorityTargets,
    required Set<SyncModule> remainingTargets,
  }) async {
    final errors = <SyncModule, (Object, StackTrace)>{};
    if (priorityTargets.isNotEmpty) {
      errors.addAll(await _loadModules(priorityTargets, markLoading: false));
      if (generation != _generation) return errors;
    }
    if (remainingTargets.isNotEmpty) {
      errors.addAll(await _loadModules(remainingTargets, markLoading: false));
    }
    return errors;
  }

  void _markModulesLoading(Iterable<SyncModule> modules) {
    var changed = false;
    for (final module in modules) {
      if (_readiness[module] != DataReadiness.ready &&
          _readiness[module] != DataReadiness.loading) {
        _readiness[module] = DataReadiness.loading;
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  /// โหลดทุก module ขนานกัน และแจ้ง readiness ทันทีที่แต่ละตัวเสร็จ
  Future<Map<SyncModule, (Object, StackTrace)>> _loadModules(
    Iterable<SyncModule> modules, {
    bool markLoading = true,
  }) async {
    final generation = _generation;
    final targets = modules.toSet();
    if (markLoading) {
      _markModulesLoading(targets);
    }

    final errors = <SyncModule, (Object, StackTrace)>{};
    await Future.wait(
      targets.map((module) async {
        try {
          await loaders[module]!();
          if (generation != _generation) return;
          _readiness[module] = DataReadiness.ready;
          notifyListeners();
        } catch (error, stackTrace) {
          if (generation != _generation) return;
          if (_readiness[module] != DataReadiness.ready) {
            _readiness[module] = DataReadiness.failed;
          }
          errors[module] = (error, stackTrace);
          notifyListeners();
        }
      }),
    );
    return errors;
  }

  void _throwFirstError(Map<SyncModule, (Object, StackTrace)> errors) {
    if (errors.isEmpty) return;
    final (error, stackTrace) = errors.values.first;
    Error.throwWithStackTrace(error, stackTrace);
  }

  Future<void> markLocalMutation(
    Set<SyncModule> modules, {
    Map<SyncModule, DateTime>? serverTimestamps,
  }) async {
    if (modules.isEmpty || !isAuthenticated()) return;
    final generation = _generation;

    Map<SyncModule, DateTime> resolved;
    final hasAllProvided =
        serverTimestamps != null &&
        modules.every((module) => serverTimestamps.containsKey(module));
    if (hasAllProvided) {
      resolved = serverTimestamps;
    } else {
      try {
        final remote = await _readRemoteLogs();
        resolved = {...remote, ...?serverTimestamps};
      } catch (error) {
        debugPrint(
          '[SyncProvider] Failed to acknowledge local mutation timestamps: $error',
        );
        return;
      }
    }
    if (generation != _generation) return;

    for (final module in modules) {
      final ts = resolved[module];
      if (ts == null) continue;
      final existing = _localTimestamps[module];
      if (existing == null || ts.isAfter(existing)) {
        _localTimestamps[module] = ts;
      }
    }
  }

  Future<void> _checkAndSync(bool force) async {
    if (!isAuthenticated()) return;
    final generation = _generation;

    final now = _now();
    if (!force &&
        _lastCheckTime != null &&
        now.difference(_lastCheckTime!) < cooldown) {
      return;
    }
    _lastCheckTime = null;

    final logs = await _readRemoteLogs();
    if (generation != _generation) return;
    await _refreshChanged(logs);
    if (generation == _generation) _lastCheckTime = _now();
  }

  Future<Map<SyncModule, DateTime>> _readRemoteLogs() async {
    final remoteLogs = await getSyncLogs();
    final normalized = <SyncModule, DateTime>{};

    for (final entry in remoteLogs.entries) {
      final module = SyncModule.fromKey(entry.key);
      if (module == null) {
        debugPrint('[SyncProvider] Unknown module: ${entry.key}');
        continue;
      }
      normalized[module] = entry.value;
    }
    return normalized;
  }

  Future<void> _refreshChanged(Map<SyncModule, DateTime> remoteLogs) async {
    final generation = _generation;
    final changedByTarget = <SyncModule, Map<SyncModule, DateTime>>{};

    for (final entry in remoteLogs.entries) {
      final module = entry.key;
      final localTime = _localTimestamps[module];
      if (localTime == null || entry.value.isAfter(localTime)) {
        (changedByTarget[module.refreshTarget] ??= {})[module] = entry.value;
      }
    }

    for (final entry in changedByTarget.entries) {
      if (generation != _generation) return;
      final includePortfolio =
          entry.key == SyncModule.accounts &&
          entry.value.containsKey(SyncModule.portfolio);
      final refresh =
          (includePortfolio ? refreshers[SyncModule.portfolio] : null) ??
          refreshers[entry.key];
      if (refresh == null) {
        debugPrint('[SyncProvider] No refresher for ${entry.key.name}');
        continue;
      }
      await refresh();
      if (generation != _generation) return;
      _localTimestamps.addAll(entry.value);
      if (_readiness[entry.key] != DataReadiness.ready) {
        _readiness[entry.key] = DataReadiness.ready;
        notifyListeners();
      }
    }
  }

  void reset() {
    // Drain old requests before loading another user. Their results must never
    // mark the new user's modules ready while old providers are still writing.
    final pending = <Future<void>>[
      ?_previousUserOperations,
      ?_activeInitialization,
      ?_activeCheck,
      ..._activeRefreshes.values,
    ];
    _previousUserOperations = Future.wait(
      pending.map((operation) async {
        try {
          await operation;
        } catch (_) {}
      }),
    ).then((_) {});
    _generation++;
    _localTimestamps.clear();
    _activeRefreshes.clear();
    _readiness.clear();
    _lastCheckTime = null;
    notifyListeners();
  }
}

/// ชุด module ที่แต่ละหน้าอ่าน ใช้ร่วมกันทั้ง skeleton, error state และ Manual Refresh
abstract final class ScreenModules {
  static const primaryTabs = {
    SyncModule.accounts,
    SyncModule.transactions,
    SyncModule.categories,
    SyncModule.budgets,
  };
  static const accounts = {SyncModule.accounts, SyncModule.transactions};
  static const budgets = {
    SyncModule.budgets,
    SyncModule.transactions,
    SyncModule.categories,
    SyncModule.accounts,
  };
  static const transactions = {
    SyncModule.transactions,
    SyncModule.accounts,
    SyncModule.categories,
  };
  static const statistics = {
    SyncModule.transactions,
    SyncModule.accounts,
    SyncModule.categories,
  };
  static const cashFlow = {
    SyncModule.cashFlow,
    SyncModule.accounts,
    SyncModule.budgets,
    SyncModule.transactions,
  };
  static const recurring = {
    SyncModule.recurring,
    SyncModule.accounts,
    SyncModule.categories,
    SyncModule.transactions,
  };
  static const categories = {SyncModule.categories, SyncModule.transactions};
}
