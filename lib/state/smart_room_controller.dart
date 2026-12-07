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

  TelemetrySnapshot? _snapshot;
  List<TelemetryPoint> _history = <TelemetryPoint>[];
  ChartTimeWindow _selectedWindow = ChartTimeWindow.last15Minutes;
  List<AlarmItem> _alarms = <AlarmItem>[];

  bool _initialized = false;
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isCommandBusy = false;
  bool _bannerDismissed = false;
  bool _disposed = false;
  String? _errorMessage;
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
  bool get isMockMode => _settings.connectionMode == ConnectionMode.mockDemo;

  List<TelemetryPoint> get filteredHistory {
    final cutoff = DateTime.now().subtract(_selectedWindow.duration);
    return _history
        .where((p) => !p.timestamp.isBefore(cutoff))
        .toList(growable: false);
  }

  int get activeUnacknowledgedAlarmCount =>
      _alarms.where((a) => a.isActiveUnacknowledged).length;

  bool get hasActiveHighTempAlert =>
      _alarms.any((a) => !a.isCleared) ||
      ((_snapshot?.temperature ?? 0) > LocalAlarmTracker.highTempTriggerC);

  bool get shouldShowHighTempBanner =>
      !_bannerDismissed && hasActiveHighTempAlert;

  /// Loads persisted settings, creates the active service, and starts polling.
  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    _isLoading = true;
    notifyListeners();

    _settings = await _storage.loadSettings();
    final tokens = await _storage.loadTokens();
    await _alertNotifier.initialize();
    _rebuildService(_settings, tokens);

    _initialized = true;
    await refreshNow();
    _startPollingTimer();
  }

  /// Refreshes latest telemetry, chart history, and alarms.
  Future<void> refreshNow() async {
    final service = _service;
    if (service == null || _isRefreshing || _disposed) return;

    _isRefreshing = true;
    if (_snapshot == null) {
      _isLoading = true;
    }
    notifyListeners();

    try {
      final latest = await service.fetchLatest();
      if (_disposed) return;

      _snapshot = latest;
      if (latest.mode == FanMode.manual && latest.fanSpeed > 0) {
        _lastManualSpeed = latest.fanSpeed;
      }
      _errorMessage = null;

      await _refreshHistory(service, latest);
      if (_disposed) return;

      await _refreshAlarms(service, latest);
    } on SmartRoomApiException catch (e) {
      if (_disposed) return;
      _errorMessage = e.message;
      _markOfflineOnError();
    } catch (e) {
      if (_disposed) return;
      _errorMessage = 'Connection error: $e';
      _markOfflineOnError();
    } finally {
      if (!_disposed) {
        _isLoading = false;
        _isRefreshing = false;
        notifyListeners();
      }
    }
  }

  Future<void> setChartWindow(ChartTimeWindow window) async {
    if (_selectedWindow == window) return;
    _selectedWindow = window;
    notifyListeners();

    final service = _service;
    if (service == null || _disposed) return;
    try {
      final points = await service.fetchHistory(window);
      if (_disposed) return;
      _mergeHistoryPoints(points);
      notifyListeners();
    } catch (_) {
      // Keep buffered history if history fetch fails transiently.
    }
  }

  Future<CommandResult> setMode(FanMode mode) async {
    final service = _service;
    if (service == null) {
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
    if (service == null) {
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
    if (service == null) {
      return const CommandResult(
        success: false,
        message: 'Service is not initialized.',
      );
    }

    final clamped = FanPwmPolicy.clampManualSpeed(requestedPercent);
    if (clamped > 0) {
      _lastManualSpeed = clamped;
    }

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
    );
  }

  Future<CommandResult> acknowledgeAlarm(String alarmId) async {
    final service = _service;
    if (service == null) {
      return const CommandResult(
        success: false,
        message: 'Service is not initialized.',
      );
    }

    try {
      await service.acknowledgeAlarm(alarmId);
      if (_disposed) {
        return const CommandResult(success: false, message: 'Cancelled');
      }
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
      notifyListeners();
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

  void dismissBanner() {
    if (_bannerDismissed) return;
    _bannerDismissed = true;
    notifyListeners();
  }

  /// Saves updated settings, resets history/service if connection changed, and polls.
  Future<void> updateSettings(AppSettings next) async {
    final connectionChanged =
        next.connectionMode != _settings.connectionMode ||
        next.normalizedCoreIotBaseUrl != _settings.normalizedCoreIotBaseUrl ||
        next.coreIotDeviceId.trim() != _settings.coreIotDeviceId.trim() ||
        next.coreIotUsername.trim() != _settings.coreIotUsername.trim() ||
        next.coreIotPassword != _settings.coreIotPassword ||
        next.normalizedGatewayBaseUrl != _settings.normalizedGatewayBaseUrl;

    _settings = next;
    await _storage.saveSettings(next);

    if (connectionChanged) {
      await _storage.clearTokens();
      _snapshot = null;
      _history = <TelemetryPoint>[];
      _alarms = <AlarmItem>[];
      _notifiedAlarmIds.clear();
      _bannerDismissed = false;
      _errorMessage = null;
      _rebuildService(next, const AuthTokens());
    }

    _startPollingTimer();
    notifyListeners();

    if (connectionChanged) {
      await refreshNow();
    }
  }

  /// Tests candidate settings without overwriting the currently active session.
  Future<ConnectionTestResult> testConnection(AppSettings candidate) async {
    final tempService = _createService(candidate, const AuthTokens());
    try {
      return await tempService.testConnection();
    } finally {
      tempService.dispose();
    }
  }

  /// Triggers a >30 C spike in Mock Demo Mode to verify controls and alerts.
  Future<void> triggerMockHighTempSpike() async {
    final service = _service;
    if (service is! MockSmartRoomService) return;
    _bannerDismissed = false;
    final latest = await service.triggerHighTemperatureSpike();
    if (_disposed) return;
    _snapshot = latest;
    await _refreshHistory(service, latest);
    await _refreshAlarms(service, latest);
    notifyListeners();
  }

  /// Restores normal temperature (<=29 C) in Mock Demo Mode to clear alarms.
  Future<void> resetMockNormalTemperature() async {
    final service = _service;
    if (service is! MockSmartRoomService) return;
    final latest = await service.normalizeTemperature();
    if (_disposed) return;
    _snapshot = latest;
    await _refreshHistory(service, latest);
    await _refreshAlarms(service, latest);
    notifyListeners();
  }

  Future<CommandResult> _runCommand({
    required Future<TelemetrySnapshot?> Function() action,
    required TelemetrySnapshot? optimisticSnapshot,
    required String successMessage,
    required bool scheduleFollowUpRefresh,
  }) async {
    if (_isCommandBusy) {
      return const CommandResult(
        success: false,
        message: 'Another command is still in progress.',
      );
    }

    _isCommandBusy = true;
    notifyListeners();

    try {
      final returned = await action();
      if (_disposed) {
        return const CommandResult(success: false, message: 'Cancelled');
      }

      if (returned != null) {
        _snapshot = returned;
      } else if (optimisticSnapshot != null) {
        _snapshot = optimisticSnapshot;
      }
      _errorMessage = null;

      if (scheduleFollowUpRefresh) {
        _delayedRefreshTimer?.cancel();
        _delayedRefreshTimer = Timer(
          const Duration(milliseconds: 1200),
          refreshNow,
        );
      }
      return CommandResult(success: true, message: successMessage);
    } on SmartRoomApiException catch (e) {
      return CommandResult(success: false, message: e.message);
    } catch (e) {
      return CommandResult(success: false, message: 'Command failed: $e');
    } finally {
      if (!_disposed) {
        _isCommandBusy = false;
        notifyListeners();
      }
    }
  }

  Future<void> _refreshHistory(
    SmartRoomService service,
    TelemetrySnapshot latest,
  ) async {
    try {
      final points = await service.fetchHistory(_selectedWindow);
      if (points.isNotEmpty) {
        _mergeHistoryPoints(points);
      }
    } catch (_) {
      // Fallback to appending the latest point below.
    }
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
      byTimestamp[point.timestamp.millisecondsSinceEpoch] = point;
    }
    final sorted = byTimestamp.values.toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final cutoff = DateTime.now().subtract(const Duration(hours: 2));
    _history = sorted
        .where((p) => !p.timestamp.isBefore(cutoff))
        .toList(growable: false);
  }

  Future<void> _refreshAlarms(
    SmartRoomService service,
    TelemetrySnapshot latest,
  ) async {
    try {
      final fetched = await service.fetchAlarms();
      if (_disposed) return;
      _alarms = fetched;

      final newlyActive = fetched
          .where(
            (a) =>
                a.isActiveUnacknowledged && !_notifiedAlarmIds.contains(a.id),
          )
          .toList(growable: false);

      if (newlyActive.isNotEmpty) {
        _bannerDismissed = false;
        for (final alarm in newlyActive) {
          _notifiedAlarmIds.add(alarm.id);
          if (_settings.notificationsEnabled) {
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
    } catch (_) {
      // Preserve previously fetched alarms on transient fetch failure.
    }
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

  SmartRoomService _createService(AppSettings settings, AuthTokens tokens) {
    final override = _serviceBuilder;
    if (override != null) {
      return override(settings, tokens);
    }

    switch (settings.connectionMode) {
      case ConnectionMode.coreIotCloud:
        return CoreIotApiService(
          baseUrl: settings.normalizedCoreIotBaseUrl,
          deviceId: settings.coreIotDeviceId,
          username: settings.coreIotUsername,
          password: settings.coreIotPassword,
          initialToken: tokens.token,
          initialRefreshToken: tokens.refreshToken,
          onTokensUpdated: _storage.saveTokens,
        );
      case ConnectionMode.localGateway:
        return GatewayApiService(baseUrl: settings.normalizedGatewayBaseUrl);
      case ConnectionMode.mockDemo:
        return MockSmartRoomService();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    _delayedRefreshTimer?.cancel();
    _service?.dispose();
    super.dispose();
  }
}
