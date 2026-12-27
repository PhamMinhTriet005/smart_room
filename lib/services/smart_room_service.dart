import '../models/models.dart';

/// Supported time windows for historical telemetry charts.
enum ChartTimeWindow {
  last15Minutes(duration: Duration(minutes: 15), label: '15m'),
  last1Hour(duration: Duration(hours: 1), label: '1h');

  const ChartTimeWindow({required this.duration, required this.label});

  final Duration duration;
  final String label;
}

/// Typed exception surfaced by SmartRoom services.
class SmartRoomApiException implements Exception {
  const SmartRoomApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() =>
      statusCode == null ? message : 'HTTP $statusCode: $message';
}

/// Diagnostic result returned when testing a connection configuration.
class ConnectionTestResult {
  const ConnectionTestResult({
    required this.success,
    required this.message,
    this.latencyMs,
  });

  final bool success;
  final String message;
  final int? latencyMs;
}

/// Unified backend contract implemented by CoreIOT, Local Gateway, and Mock.
abstract class SmartRoomService {
  Future<TelemetrySnapshot> fetchLatest();

  Future<List<TelemetryPoint>> fetchHistory(ChartTimeWindow window);

  Future<List<AlarmItem>> fetchAlarms();

  Future<void> acknowledgeAlarm(String alarmId);

  Future<void> clearAlarm(String alarmId);

  Future<TelemetrySnapshot?> setMode(FanMode mode);

  Future<TelemetrySnapshot?> setFan(bool on);

  Future<TelemetrySnapshot?> setFanSpeed(int speedPercent);

  Future<ConnectionTestResult> testConnection();

  void dispose();
}
