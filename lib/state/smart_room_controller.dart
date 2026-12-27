import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/services.dart';

/// Result returned to the UI after dispatching a control or alarm command.
class CommandResult {
  const CommandResult({required this.success, required this.message});

  final bool success;
  final String message;
}

typedef SmartRoomServiceBuilder = SmartRoomService Function(
  AppSettings settings,
  AuthTokens tokens,
);

/// Reactive application state controller coordinating polling, controls,
/// history buffering, alerts, notifications, and connection settings.
class SmartRoomController extends ChangeNotifier {
  SmartRoomController({
    required this._storage,
    AlertNotifier? alertNotifier,
    this._serviceBuilder,
  }) : _alertNotifier = alertNotifier ?? LocalAlertNotifier();

  final SettingsStorage _storage;
  final AlertNotifier _alertNotifier;
  final SmartRoomServiceBuilder? _serviceBuilder;

  final Set<String> _notifiedAlarmIds = <String>{};

  AppSettings _settings = const AppSettings();
  SmartRoomService? _service;
  Timer? _pollTimer;
  Timer? _delayedRefreshTimer;
  Future<void>? _initFuture;
  Future<void> _settingsQueue = Future<void>.value();

  TelemetrySnapshot? _snapshot;
  List<TelemetryPoint> _history = <TelemetryPoint>[];
  ChartTimeWindow _selectedWindow = ChartTimeWindow.last15Minutes;
  List<AlarmItem> _alarms = <AlarmItem>[];

  int _sessionGeneration = 0;
  int _commandRevision = 0;
  int _windowRequestSeq = 0;

  bool _initialized = false;
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isCommandBusy = false;
  bool _bannerDismissed = false;
  bool _wasHighTempAlert = false;
  bool _appPaused = false;
  bool _disposed = false;
  String? _errorMessage;
  String? _alarmErrorMessage;
  int _lastManualSpeed = FanPwmPolicy.defaultManualSpeed;

  AppSettings get settings => _settings;
  TelemetrySnapshot? get snapshot => _snapshot;
  ChartTimeWindow get selectedWindow => _selectedWindow;
  List<AlarmItem> get alarms => List<AlarmItem>.unmodifiable(_alarms);
  bool get initialized => _initialized;
  bool get isLoading => _isLoading;
  bool get isRefreshing => _isRefreshing;
  bool get isCommandBusy => _isCommandBusy;
  String? get errorMessage => _errorMessage;
  String? get alarmErrorMessage => _alarmErrorMessage;
  bool get isMockMode => _settings.connectionMode == ConnectionMode.mockDemo;

  List<TelemetryPoint> get filteredHistory {
    if (_history.isEmpty) {
      return const <TelemetryPoint>[];
    }
    final now = DateTime.now();
    final latest = _history.last.timestamp;
    // Anchor to latest telemetry timestamp if device/server clock lags or leads.
    final reference = latest.isBefore(now) ? latest : now;
    final cutoff = reference.subtract(_selectedWindow.duration);
    return _history
        .where((p) => !p.timestamp.isBefore(cutoff))
        .toList(growable: false);
  }

  int get activeAlarmCount => _alarms.where((a) => !a.isCleared).length;

  int get activeUnacknowledgedAlarmCount =>
      _alarms.where((a) => a.isActiveUnacknowledged).length;

  bool get hasActiveHighTempAlert =>
      _alarms.any((a) => !a.isCleared && a.isHighTemperature) ||
      ((_snapshot?.temperature ?? 0) > LocalAlarmTracker.highTempTriggerC);

  bool get shouldShowHighTempBanner =>
      !_bannerDismissed && hasActiveHighTempAlert;

  /// Loads persisted settings, creates the active service, and starts polling.
  /// Safe to call multiple times concurrently (re-entrancy guarded).
  Future<void> initialize() {
    if (_initialized || _disposed) {
      return Future<void>.value();
    }
    return _initFuture ??= _performInitialize();
  }

  Future<void> _performInitialize() async {
    _isLoading = true;
    _safeNotify();

    try {
      final loadedSettings = await _storage.loadSettings();
      if (_disposed) return;

      final tokens = await _storage.loadTokens();
      if (_disposed) return;

      _settings = loadedSettings;
      if (_settings.notificationsEnabled) {
        await _alertNotifier.initialize();
        if (_disposed) return;
      }

      _rebuildService(_settings, tokens);
      _initialized = true;

      await refreshNow(force: true);
      if (_disposed) return;
      _startPollingTimer();
    } catch (e) {
      if (!_disposed) {
        _errorMessage = 'Failed to initialize SmartRoom: $e';
        _isLoading = false;
        _initialized = true;
        _safeNotify();
      }
    } finally {
      _initFuture = null;
    }
  }

  /// Pauses or resumes periodic polling when app lifecycle changes.
  void setAppPaused(bool paused) {
    if (_disposed || _appPaused == paused) return;
    _appPaused = paused;
    if (paused) {
      _pollTimer?.cancel();
      _pollTimer = null;
      _delayedRefreshTimer?.cancel();
      _delayedRefreshTimer = null;
    } else if (_initialized) {
      _startPollingTimer();
      refreshNow();
    }
  }

  /// Refreshes latest telemetry, chart history, and alarms.
  Future<void> refreshNow({bool force = false}) async {
    final service = _service;
    if (service == null || _disposed) return;
    if (_isRefreshing && !force) return;

    final gen = _sessionGeneration;
    final cmdRev = _commandRevision;

    _isRefreshing = true;
    if (_snapshot == null) {
      _isLoading = true;
    }
    _safeNotify();

    try {
      final latest = await service.fetchLatest();
      if (_disposed || gen != _sessionGeneration) return;

      if (cmdRev == _commandRevision) {
        _snapshot = latest;
        if (latest.mode == FanMode.manual && latest.fanSpeed > 0) {
          _lastManualSpeed = latest.fanSpeed;
        }
      } else if (_snapshot != null) {
        // Preserve newer optimistic/confirmed control state while updating sensors.
        _snapshot = latest.copyWith(
          mode: _snapshot!.mode,
          fanOn: _snapshot!.fanOn,
          fanSpeed: _snapshot!.fanSpeed,
        );
      } else {
        _snapshot = latest;
      }
      _errorMessage = null;

      await _refreshHistory(service, latest, gen);
      if (_disposed || gen != _sessionGeneration) return;

      await _refreshAlarms(service, latest, gen);
      if (_disposed || gen != _sessionGeneration) return;

      _syncBannerResetState();
    } on SmartRoomApiException catch (e) {
      if (_disposed || gen != _sessionGeneration) return;
      _errorMessage = e.message;
      _markOfflineOnError();
    } catch (e) {
      if (_disposed || gen != _sessionGeneration) return;
      _errorMessage = 'Connection error: $e';
      _markOfflineOnError();
    } finally {
      if (!_disposed && gen == _sessionGeneration) {
        _isLoading = false;
        _isRefreshing = false;
        _safeNotify();
      }
    }
  }

  Future<void> setChartWindow(ChartTimeWindow window) async {
    if (_disposed || _selectedWindow == window) return;
    _selectedWindow = window;
    final seq = ++_windowRequestSeq;
    final gen = _sessionGeneration;
    _safeNotify();

    final service = _service;
    if (service == null) return;
    try {
      final points = await service.fetchHistory(window);
      if (_disposed || gen != _sessionGeneration || seq != _windowRequestSeq) {
        return;
      }
      _mergeHistoryPoints(points);
      _safeNotify();
    } catch (_) {
      // Keep buffered history if history fetch fails transiently.
    }
  }

  Future<CommandResult> setMode(FanMode mode) async {
    final service = _service;
    if (service == null || _disposed) {
      return const CommandResult(
        success: false,
        message: 'Service is not initialized.',
      );
    }

    return _runCommand(
      action: () => service.setMode(mode),
      optimisticSnapshot: _snapshot?.copyWith(mode: mode),
      successMessage: 'Fan mode set to ${mode.label}',
      scheduleFollowUpRefresh:
          _settings.connectionMode == ConnectionMode.coreIotCloud,
    );
  }

  Future<CommandResult> setFan(bool on) async {
    final service = _service;
    if (service == null || _disposed) {
      return const CommandResult(
        success: false,
        message: 'Service is not initialized.',
      );
    }

    final targetSpeed = on ? _lastManualSpeed : 0;
    return _runCommand(
      action: () => service.setFan(on),
      optimisticSnapshot: _snapshot?.copyWith(
        mode: FanMode.manual,
        fanOn: on,
        fanSpeed: targetSpeed,
      ),
      successMessage: 'Fan turned ${on ? 'ON' : 'OFF'}',
      scheduleFollowUpRefresh:
          _settings.connectionMode == ConnectionMode.coreIotCloud,
    );
  }

  Future<CommandResult> setFanSpeed(int requestedPercent) async {
    final service = _service;
    if (service == null || _disposed) {
      return const CommandResult(
        success: false,
        message: 'Service is not initialized.',
      );
    }

    final clamped = FanPwmPolicy.clampManualSpeed(requestedPercent);
    final wasRaised = requestedPercent > 0 && requestedPercent < 40;
    final msg = wasRaised
        ? 'Fan PWM set to $clamped% (raised to 40% min start speed)'
        : 'Fan PWM set to $clamped%';

    return _runCommand(
      action: () => service.setFanSpeed(clamped),
      optimisticSnapshot: _snapshot?.copyWith(
        mode: FanMode.manual,
        fanOn: clamped > 0,
        fanSpeed: clamped,
      ),
      successMessage: msg,
      scheduleFollowUpRefresh:
          _settings.connectionMode == ConnectionMode.coreIotCloud,
      onSucceeded: () {
        if (clamped > 0) {
          _lastManualSpeed = clamped;
        }
      },
    );
  }

  Future<CommandResult> acknowledgeAlarm(String alarmId) async {
    final service = _service;
    if (service == null || _disposed) {
      return const CommandResult(
        success: false,
        message: 'Service is not initialized.',
      );
    }
    final gen = _sessionGeneration;

    try {
      await service.acknowledgeAlarm(alarmId);
      if (_disposed || gen != _sessionGeneration) {
        return const CommandResult(success: false, message: 'Cancelled');
      }
      _commandRevision++;
      _alarms = _alarms
          .map(
            (a) => a.id == alarmId
                ? a.copyWith(
                    status: AlarmStatus.acknowledged,
                    acknowledgedAt: DateTime.now(),
                  )
                : a,
          )
          .toList(growable: false);
      _safeNotify();
      return const CommandResult(success: true, message: 'Alarm acknowledged.');
    } on SmartRoomApiException catch (e) {
      return CommandResult(success: false, message: e.message);
    } catch (e) {
      return CommandResult(
        success: false,
        message: 'Failed to acknowledge alarm: $e',
      );
    }
  }

  Future<CommandResult> clearAlarm(String alarmId) async {
    final service = _service;
    if (service == null || _disposed) {
      return const CommandResult(
        success: false,
        message: 'Service is not initialized.',
      );
    }
    final gen = _sessionGeneration;

    try {
      await service.clearAlarm(alarmId);
      if (_disposed || gen != _sessionGeneration) {
        return const CommandResult(success: false, message: 'Cancelled');
      }
      _commandRevision++;
      _alarms = _alarms
          .map(
            (a) => a.id == alarmId
                ? a.copyWith(
                    status: AlarmStatus.cleared,
                    clearedAt: DateTime.now(),
                  )
                : a,
          )
          .toList(growable: false);
      _notifiedAlarmIds.remove(alarmId);
      _syncBannerResetState();
      _safeNotify();
      return const CommandResult(success: true, message: 'Alarm cleared.');
    } on SmartRoomApiException catch (e) {
      return CommandResult(success: false, message: e.message);
    } catch (e) {
      return CommandResult(
        success: false,
        message: 'Failed to clear alarm: $e',
      );
    }
  }

  void dismissBanner() {
    if (_disposed || _bannerDismissed) return;
    _bannerDismissed = true;
    _safeNotify();
  }

  /// Saves updated settings, resets history/service if connection changed, and polls.
  /// Calls are serialized to avoid out-of-order persistence or service swaps.
  Future<void> updateSettings(AppSettings next) {
    final completer = Completer<void>();
    _settingsQueue = _settingsQueue.then((_) async {
      try {
        await _applySettingsUpdate(next);
        completer.complete();
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<void> _applySettingsUpdate(AppSettings next) async {
    if (_disposed) return;

    final previous = _settings;
    final connectionChanged =
        next.connectionMode != previous.connectionMode ||
        next.normalizedCoreIotBaseUrl != previous.normalizedCoreIotBaseUrl ||
        next.coreIotDeviceId.trim() != previous.coreIotDeviceId.trim() ||
        next.coreIotUsername.trim() != previous.coreIotUsername.trim() ||
        next.coreIotPassword != previous.coreIotPassword ||
        next.normalizedGatewayBaseUrl != previous.normalizedGatewayBaseUrl;

    _settings = next;
    await _storage.saveSettings(next);
    if (_disposed) return;

    if (next.notificationsEnabled && !previous.notificationsEnabled) {
      await _alertNotifier.initialize();
      if (_disposed) return;
    }

    if (connectionChanged) {
      _sessionGeneration++;
      _delayedRefreshTimer?.cancel();
      _delayedRefreshTimer = null;
      _isRefreshing = false;
      _isCommandBusy = false;
      _lastManualSpeed = FanPwmPolicy.defaultManualSpeed;

      await _storage.clearTokens();
      if (_disposed) return;

      _snapshot = null;
      _history = <TelemetryPoint>[];
      _alarms = <AlarmItem>[];
      _notifiedAlarmIds.clear();
      _bannerDismissed = false;
      _wasHighTempAlert = false;
      _errorMessage = null;
      _alarmErrorMessage = null;
      _rebuildService(next, const AuthTokens());
    }

    if (!_appPaused) {
      _startPollingTimer();
    }
    _safeNotify();

    if (connectionChanged) {
      await refreshNow(force: true);
    }
  }

  /// Tests candidate settings without mutating the active session or stored JWTs.
  Future<ConnectionTestResult> testConnection(AppSettings candidate) async {
    final tempService = _createService(
      candidate,
      const AuthTokens(),
      persistTokens: false,
    );
    try {
      return await tempService.testConnection();
    } finally {
      tempService.dispose();
    }
  }

  /// Triggers a >30 C spike in Mock Demo Mode to verify controls and alerts.
  Future<void> triggerMockHighTempSpike() async {
    final service = _service;
    if (service is! MockSmartRoomService || _disposed) return;
    final gen = _sessionGeneration;
    _bannerDismissed = false;

    final latest = await service.triggerHighTemperatureSpike();
    if (_disposed || gen != _sessionGeneration) return;

    _snapshot = latest;
    await _refreshHistory(service, latest, gen);
    if (_disposed || gen != _sessionGeneration) return;

    await _refreshAlarms(service, latest, gen);
    if (_disposed || gen != _sessionGeneration) return;

    _syncBannerResetState();
    _safeNotify();
  }

  /// Restores normal temperature (<=29 C) in Mock Demo Mode to clear alarms.
  Future<void> resetMockNormalTemperature() async {
    final service = _service;
    if (service is! MockSmartRoomService || _disposed) return;
    final gen = _sessionGeneration;

    final latest = await service.normalizeTemperature();
    if (_disposed || gen != _sessionGeneration) return;

    _snapshot = latest;
    await _refreshHistory(service, latest, gen);
    if (_disposed || gen != _sessionGeneration) return;

    await _refreshAlarms(service, latest, gen);
    if (_disposed || gen != _sessionGeneration) return;

    _syncBannerResetState();
    _safeNotify();
  }

  Future<CommandResult> _runCommand({
    required Future<TelemetrySnapshot?> Function() action,
    required TelemetrySnapshot? optimisticSnapshot,
    required String successMessage,
    required bool scheduleFollowUpRefresh,
    VoidCallback? onSucceeded,
  }) async {
    if (_disposed) {
      return const CommandResult(success: false, message: 'Cancelled');
    }
    if (_isCommandBusy) {
      return const CommandResult(
        success: false,
        message: 'Another command is still in progress.',
      );
    }

    final gen = _sessionGeneration;
    _isCommandBusy = true;
    _safeNotify();

    try {
      final returned = await action();
      if (_disposed || gen != _sessionGeneration) {
        return const CommandResult(success: false, message: 'Cancelled');
      }

      _commandRevision++;
      onSucceeded?.call();
      if (returned != null) {
        _snapshot = returned;
      } else if (optimisticSnapshot != null) {
        _snapshot = optimisticSnapshot;
      }
      _errorMessage = null;

      if (scheduleFollowUpRefresh && !_appPaused) {
        _delayedRefreshTimer?.cancel();
        _delayedRefreshTimer = Timer(const Duration(milliseconds: 3500), () {
          if (!_disposed && gen == _sessionGeneration && !_appPaused) {
            refreshNow();
          }
        });
      }
      return CommandResult(success: true, message: successMessage);
    } on SmartRoomApiException catch (e) {
      return CommandResult(success: false, message: e.message);
    } catch (e) {
      return CommandResult(success: false, message: 'Command failed: $e');
    } finally {
      if (!_disposed && gen == _sessionGeneration) {
        _isCommandBusy = false;
        _safeNotify();
      }
    }
  }

  Future<void> _refreshHistory(
    SmartRoomService service,
    TelemetrySnapshot latest,
    int gen,
  ) async {
    try {
      final points = await service.fetchHistory(_selectedWindow);
      if (_disposed || gen != _sessionGeneration) return;
      if (points.isNotEmpty) {
        _mergeHistoryPoints(points);
      }
    } catch (_) {
      // Fallback to appending the latest point below.
    }
    if (_disposed || gen != _sessionGeneration) return;

    final latestPoint = latest.toTelemetryPoint();
    if (latestPoint != null) {
      _mergeHistoryPoints(<TelemetryPoint>[latestPoint]);
    }
  }

  void _mergeHistoryPoints(List<TelemetryPoint> incoming) {
    final byTimestamp = <int, TelemetryPoint>{
      for (final point in _history)
        point.timestamp.millisecondsSinceEpoch: point,
    };
    for (final point in incoming) {
      final key = point.timestamp.millisecondsSinceEpoch;
      final existing = byTimestamp[key];
      byTimestamp[key] = existing == null ? point : existing.mergeWith(point);
    }
    final sorted = byTimestamp.values.toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    if (sorted.isEmpty) {
      _history = const <TelemetryPoint>[];
      return;
    }

    final now = DateTime.now();
    final latest = sorted.last.timestamp;
    final reference = latest.isBefore(now) ? latest : now;
    final cutoff = reference.subtract(const Duration(hours: 2));
    _history = sorted
        .where((p) => !p.timestamp.isBefore(cutoff))
        .toList(growable: false);
  }

  Future<void> _refreshAlarms(
    SmartRoomService service,
    TelemetrySnapshot latest,
    int gen,
  ) async {
    final alarmCmdRev = _commandRevision;
    try {
      final fetched = await service.fetchAlarms();
      if (_disposed || gen != _sessionGeneration) return;
      if (alarmCmdRev != _commandRevision) return;

      _alarms = fetched;
      _alarmErrorMessage = null;

      // Prune cleared/absent alarm IDs so the dedup set stays bounded.
      final activeIds = fetched
          .where((a) => !a.isCleared)
          .map((a) => a.id)
          .toSet();
      _notifiedAlarmIds.retainAll(activeIds);

      final newlyActive = fetched
          .where(
            (a) =>
                a.isActiveUnacknowledged && !_notifiedAlarmIds.contains(a.id),
          )
          .toList(growable: false);

      if (newlyActive.isNotEmpty) {
        _bannerDismissed = false;
        if (_settings.notificationsEnabled) {
          for (final alarm in newlyActive) {
            if (_disposed || gen != _sessionGeneration) return;
            _notifiedAlarmIds.add(alarm.id);
            final tempValue = alarm.temperature ?? latest.temperature ?? 30.1;
            await _alertNotifier.showHighTemperatureAlert(
              alarmId: alarm.id,
              temperature: tempValue,
              title: 'SmartRoom Alert: ${alarm.type}',
              body:
                  'Room temperature reached ${tempValue.toStringAsFixed(1)} °C (> 30 °C threshold).',
            );
          }
        }
      }
    } on SmartRoomApiException catch (e) {
      if (_disposed || gen != _sessionGeneration) return;
      _alarmErrorMessage = e.message;
    } catch (e) {
      if (_disposed || gen != _sessionGeneration) return;
      _alarmErrorMessage = 'Failed to fetch alarms: $e';
    }
  }

  void _syncBannerResetState() {
    final isAlertNow = hasActiveHighTempAlert;
    if (_wasHighTempAlert && !isAlertNow) {
      _bannerDismissed = false;
    }
    _wasHighTempAlert = isAlertNow;
  }

  void _markOfflineOnError() {
    if (_snapshot != null) {
      _snapshot = _snapshot!.copyWith(
        deviceOnline: false,
        gatewayError: _errorMessage,
      );
    }
  }

  void _startPollingTimer() {
    _pollTimer?.cancel();
    if (_disposed || _appPaused) return;
    final seconds = _settings.pollIntervalSeconds.clamp(2, 60);
    _pollTimer = Timer.periodic(
      Duration(seconds: seconds),
      (_) => refreshNow(),
    );
  }

  void _rebuildService(AppSettings settings, AuthTokens tokens) {
    _service?.dispose();
    _service = _createService(settings, tokens);
  }

  SmartRoomService _createService(
    AppSettings settings,
    AuthTokens tokens, {
    bool persistTokens = true,
  }) {
    final override = _serviceBuilder;
    if (override != null) {
      return override(settings, tokens);
    }

    final gen = _sessionGeneration;
    switch (settings.connectionMode) {
      case ConnectionMode.coreIotCloud:
        return CoreIotApiService(
          baseUrl: settings.normalizedCoreIotBaseUrl,
          deviceId: settings.coreIotDeviceId,
          username: settings.coreIotUsername,
          password: settings.coreIotPassword,
          initialToken: tokens.token,
          initialRefreshToken: tokens.refreshToken,
          onTokensUpdated: persistTokens
              ? (token, refreshToken) async {
                  if (!_disposed && gen == _sessionGeneration) {
                    await _storage.saveTokens(token, refreshToken);
                  }
                }
              : null,
        );
      case ConnectionMode.localGateway:
        return GatewayApiService(baseUrl: settings.normalizedGatewayBaseUrl);
      case ConnectionMode.mockDemo:
        return MockSmartRoomService();
    }
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _sessionGeneration++;
    _pollTimer?.cancel();
    _delayedRefreshTimer?.cancel();
    _service?.dispose();
    super.dispose();
  }
}
