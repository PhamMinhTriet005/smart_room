import 'dart:math' as math;

import '../models/models.dart';
import 'local_alarm_tracker.dart';
import 'smart_room_service.dart';

/// Hardware-free simulator matching YoloUNO TinyML, PWM, and T12 alarm rules.
class MockSmartRoomService implements SmartRoomService {
  MockSmartRoomService({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    _seedHistory();
  }

  static const int _maxHistoryPoints = 720;

  final DateTime Function() _clock;
  final LocalAlarmTracker _alarmTracker = LocalAlarmTracker();
  final List<TelemetryPoint> _history = <TelemetryPoint>[];

  double _temperature = 28.4;
  double _humidity = 61.5;
  double _predTemperature5m = 28.7;
  double _predHumidity5m = 61.0;
  FanMode _mode = FanMode.auto;
  int _autoStep = 1; // 28.4 C -> 40%
  int _fanSpeed = 40;
  int _manualFanSpeed = FanPwmPolicy.defaultManualSpeed;
  bool _fanOn = true;
  bool _spikeActive = false;
  int _tick = 0;

  void _seedHistory() {
    final now = _clock();
    for (var minutesAgo = 60; minutesAgo >= 1; minutesAgo--) {
      final ts = now.subtract(Duration(minutes: minutesAgo));
      final wave = math.sin((60 - minutesAgo) * 0.16);
      final temp = double.parse((28.3 + wave * 0.7).toStringAsFixed(2));
      final hum = double.parse((61.5 - wave * 2.2).toStringAsFixed(2));
      final predT = double.parse(
        (temp + math.cos((60 - minutesAgo) * 0.16) * 0.35).toStringAsFixed(2),
      );
      final predH = double.parse(
        (hum - math.cos((60 - minutesAgo) * 0.16) * 0.9).toStringAsFixed(2),
      );
      _history.add(
        TelemetryPoint(
          timestamp: ts,
          temperature: temp,
          humidity: hum,
          predTemperature5m: predT,
          predHumidity5m: predH,
        ),
      );
    }
    _autoStep = FanPwmPolicy.initialAutoStep(_temperature);
    _fanSpeed = FanPwmPolicy.speedForStep(_autoStep);
    _fanOn = _fanSpeed > 0;
  }

  void _appendHistoryPoint(TelemetryPoint point) {
    if (_history.isNotEmpty &&
        _history.last.timestamp.millisecondsSinceEpoch ==
            point.timestamp.millisecondsSinceEpoch) {
      _history[_history.length - 1] = _history.last.mergeWith(point);
      return;
    }
    _history.add(point);
    if (_history.length > _maxHistoryPoints) {
      _history.removeRange(0, _history.length - _maxHistoryPoints);
    }
  }

  @override
  Future<TelemetrySnapshot> fetchLatest() async {
    _tick++;
    final now = _clock();

    final ambientTarget = _spikeActive ? 32.8 : 28.6;
    final ambientWave = math.sin(_tick * 0.35) * 0.22;
    final cooling =
        (_fanOn ? _fanSpeed / 100.0 : 0.0) * (_spikeActive ? 0.5 : 1.1);
    final desiredTemp = ambientTarget + ambientWave - cooling * 0.6;
    _temperature = double.parse(
      (_temperature + (desiredTemp - _temperature) * 0.35).toStringAsFixed(2),
    );
    _humidity = double.parse(
      (61.5 - (_temperature - 28.0) * 1.4 + math.cos(_tick * 0.25) * 0.6)
          .clamp(35.0, 90.0)
          .toStringAsFixed(2),
    );
    _predTemperature5m = double.parse(
      (_temperature +
              (desiredTemp - _temperature) * 0.6 +
              (_spikeActive ? 0.45 : 0.12))
          .toStringAsFixed(2),
    );
    _predHumidity5m = double.parse(
      (_humidity - (_predTemperature5m - _temperature) * 1.1)
          .clamp(35.0, 90.0)
          .toStringAsFixed(2),
    );

    if (_mode == FanMode.auto) {
      _applyAutoFan();
    }
    _alarmTracker.evaluateTemperature(_temperature, at: now);

    final snapshot = _buildSnapshot(now);
    final point = snapshot.toTelemetryPoint();
    if (point != null) {
      _appendHistoryPoint(point);
    }
    return snapshot;
  }

  @override
  Future<List<TelemetryPoint>> fetchHistory(ChartTimeWindow window) async {
    final cutoff = _clock().subtract(window.duration);
    return _history
        .where((p) => !p.timestamp.isBefore(cutoff))
        .toList(growable: false);
  }

  @override
  Future<List<AlarmItem>> fetchAlarms() async {
    return _alarmTracker.alarms;
  }

  @override
  Future<void> acknowledgeAlarm(String alarmId) async {
    _alarmTracker.acknowledge(alarmId, at: _clock());
  }

  @override
  Future<void> clearAlarm(String alarmId) async {
    _alarmTracker.clear(alarmId, at: _clock());
  }

  @override
  Future<TelemetrySnapshot?> setMode(FanMode mode) async {
    _mode = mode;
    if (_mode == FanMode.auto) {
      _applyAutoFan();
    }
    return _buildSnapshot(_clock());
  }

  @override
  Future<TelemetrySnapshot?> setFan(bool on) async {
    if (_mode == FanMode.auto) {
      throw const SmartRoomApiException(
        'Switch to MANUAL mode before toggling the fan.',
        statusCode: 409,
      );
    }
    _setFanSpeedInternal(on ? _manualFanSpeed : 0, rememberManual: false);
    return _buildSnapshot(_clock());
  }

  @override
  Future<TelemetrySnapshot?> setFanSpeed(int speedPercent) async {
    if (_mode == FanMode.auto) {
      throw const SmartRoomApiException(
        'Switch to MANUAL mode before adjusting PWM speed.',
        statusCode: 409,
      );
    }
    if (speedPercent < 0 || speedPercent > 100) {
      throw const SmartRoomApiException(
        'Fan speed must be an integer between 0 and 100.',
        statusCode: 400,
      );
    }
    _setFanSpeedInternal(speedPercent, rememberManual: true);
    return _buildSnapshot(_clock());
  }

  /// Simulates a High Temperature (>30 C) spike for UI & notification verification.
  Future<TelemetrySnapshot> triggerHighTemperatureSpike() async {
    final now = _clock();
    _spikeActive = true;
    _temperature = 32.45;
    _humidity = 54.80;
    _predTemperature5m = 33.10;
    _predHumidity5m = 53.60;
    if (_mode == FanMode.auto) {
      _applyAutoFan();
    }
    _alarmTracker.evaluateTemperature(_temperature, at: now);
    final snapshot = _buildSnapshot(now);
    final point = snapshot.toTelemetryPoint();
    if (point != null) {
      _appendHistoryPoint(point);
    }
    return snapshot;
  }

  /// Restores normal room temperature (<=29 C) so active alarms clear.
  Future<TelemetrySnapshot> normalizeTemperature() async {
    final now = _clock();
    _spikeActive = false;
    _temperature = 27.60;
    _humidity = 62.10;
    _predTemperature5m = 27.85;
    _predHumidity5m = 61.90;
    if (_mode == FanMode.auto) {
      _applyAutoFan();
    }
    _alarmTracker.evaluateTemperature(_temperature, at: now);
    final snapshot = _buildSnapshot(now);
    final point = snapshot.toTelemetryPoint();
    if (point != null) {
      _appendHistoryPoint(point);
    }
    return snapshot;
  }

  @override
  Future<ConnectionTestResult> testConnection() async {
    return const ConnectionTestResult(
      success: true,
      message: 'Mock Demo Mode ready. Simulating YoloUNO ESP32-S3 + TinyML.',
      latencyMs: 1,
    );
  }

  @override
  void dispose() {}

  void _applyAutoFan() {
    _autoStep = FanPwmPolicy.nextAutoStep(
      currentStep: _autoStep,
      temperature: _temperature,
    );
    _setFanSpeedInternal(
      FanPwmPolicy.speedForStep(_autoStep),
      rememberManual: false,
    );
  }

  void _setFanSpeedInternal(int requested, {required bool rememberManual}) {
    final applied = FanPwmPolicy.clampManualSpeed(requested);
    if (rememberManual && applied > 0) {
      _manualFanSpeed = applied;
    }
    _fanSpeed = applied;
    _fanOn = _fanSpeed > 0;
  }

  TelemetrySnapshot _buildSnapshot(DateTime now) {
    return TelemetrySnapshot(
      temperature: _temperature,
      humidity: _humidity,
      predTemperature5m: _predTemperature5m,
      predHumidity5m: _predHumidity5m,
      fanOn: _fanOn,
      fanSpeed: _fanSpeed,
      mode: _mode,
      sensorOk: true,
      deviceOnline: true,
      coreIotConnected: false,
      cloudEnabled: false,
      firmwareTitle: 'SmartRoom-YoloUNO',
      firmwareVersion: 'T14-OTA-PWM-v4 (Mock)',
      otaState: 'IDLE',
      lastUpdatedAt: now,
      sensorTimestamp: now,
    );
  }
}
