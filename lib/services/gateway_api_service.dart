import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import 'local_alarm_tracker.dart';
import 'smart_room_service.dart';

/// Direct REST client for the FastAPI Local Gateway (`gateway/gateway.py`).
class GatewayApiService implements SmartRoomService {
  GatewayApiService({
    required String baseUrl,
    http.Client? client,
    this._timeout = const Duration(seconds: 5),
  }) : _baseUrl = _normalizeBaseUrl(baseUrl),
       _client = client ?? http.Client(),
       _ownsClient = client == null;

  final String _baseUrl;
  final http.Client _client;
  final bool _ownsClient;
  final Duration _timeout;
  final LocalAlarmTracker _alarmTracker = LocalAlarmTracker();
  final List<TelemetryPoint> _historyBuffer = <TelemetryPoint>[];
  TelemetrySnapshot? _lastSnapshot;

  static String _normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  @override
  Future<TelemetrySnapshot> fetchLatest() async {
    final jsonMap = await _getJson('/api/status');
    final snapshot = TelemetrySnapshot.fromGatewayStatusJson(jsonMap);
    _lastSnapshot = snapshot;
    _recordPointAndAlarm(snapshot);
    return snapshot;
  }

  @override
  Future<List<TelemetryPoint>> fetchHistory(ChartTimeWindow window) async {
    final cutoff = DateTime.now().subtract(window.duration);
    return _historyBuffer
        .where((p) => !p.timestamp.isBefore(cutoff))
        .toList(growable: false);
  }

  @override
  Future<List<AlarmItem>> fetchAlarms() async {
    return _alarmTracker.alarms;
  }

  @override
  Future<void> acknowledgeAlarm(String alarmId) async {
    _alarmTracker.acknowledge(alarmId);
  }

  @override
  Future<TelemetrySnapshot?> setMode(FanMode mode) async {
    final device = await _postJson('/api/mode', <String, dynamic>{
      'mode': mode.apiValue,
    });
    final updated = TelemetrySnapshot.fromDeviceJson(
      device,
      previous: _lastSnapshot,
    );
    _lastSnapshot = updated;
    return updated;
  }

  @override
  Future<TelemetrySnapshot?> setFan(bool on) async {
    final device = await _postJson('/api/fan', <String, dynamic>{'fan': on});
    final updated = TelemetrySnapshot.fromDeviceJson(
      device,
      previous: _lastSnapshot,
    );
    _lastSnapshot = updated;
    return updated;
  }

  @override
  Future<TelemetrySnapshot?> setFanSpeed(int speedPercent) async {
    final device = await _postJson('/api/fan-speed', <String, dynamic>{
      'fan_speed': speedPercent.clamp(0, 100),
    });
    final updated = TelemetrySnapshot.fromDeviceJson(
      device,
      previous: _lastSnapshot,
    );
    _lastSnapshot = updated;
    return updated;
  }

  @override
  Future<ConnectionTestResult> testConnection() async {
    final sw = Stopwatch()..start();
    try {
      final snapshot = await fetchLatest();
      sw.stop();
      final deviceText = snapshot.deviceOnline ? 'ONLINE' : 'OFFLINE';
      final cloudText = (snapshot.cloudEnabled ?? false)
          ? (snapshot.coreIotConnected == true ? 'CONNECTED' : 'OFFLINE')
          : 'TEST MODE';
      return ConnectionTestResult(
        success: true,
        latencyMs: sw.elapsedMilliseconds,
        message:
            'Gateway reachable (${sw.elapsedMilliseconds} ms). YoloUNO: $deviceText, CoreIOT: $cloudText.',
      );
    } on SmartRoomApiException catch (e) {
      sw.stop();
      return ConnectionTestResult(
        success: false,
        latencyMs: sw.elapsedMilliseconds,
        message: e.message,
      );
    } catch (e) {
      sw.stop();
      return ConnectionTestResult(
        success: false,
        latencyMs: sw.elapsedMilliseconds,
        message: 'Connection failed: $e',
      );
    }
  }

  @override
  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  void _recordPointAndAlarm(TelemetrySnapshot snapshot) {
    final point = snapshot.toTelemetryPoint();
    if (point != null) {
      final last = _historyBuffer.isEmpty ? null : _historyBuffer.last;
      if (last == null ||
          point.timestamp.difference(last.timestamp).inSeconds >= 1) {
        _historyBuffer.add(point);
        if (_historyBuffer.length > 720) {
          _historyBuffer.removeAt(0);
        }
      }
    }
    if (snapshot.deviceOnline && snapshot.sensorOk) {
      _alarmTracker.evaluateTemperature(
        snapshot.temperature,
        at: snapshot.lastUpdatedAt,
      );
    }
  }

  Future<Map<String, dynamic>> _getJson(String path) async {
    try {
      final response = await _client.get(_uri(path)).timeout(_timeout);
      return _decodeResponse(response);
    } on TimeoutException {
      throw SmartRoomApiException(
        'Gateway timed out at $_baseUrl$path. Check Wi-Fi and port 8000.',
      );
    } on SmartRoomApiException {
      rethrow;
    } catch (e) {
      throw SmartRoomApiException('Gateway request failed: $e');
    }
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _client
          .post(
            _uri(path),
            headers: const <String, String>{'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(_timeout);
      return _decodeResponse(response);
    } on TimeoutException {
      throw SmartRoomApiException(
        'Gateway command timed out at $_baseUrl$path.',
      );
    } on SmartRoomApiException {
      rethrow;
    } catch (e) {
      throw SmartRoomApiException('Gateway command failed: $e');
    }
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    final status = response.statusCode;
    final bodyText = response.body;
    dynamic decoded;
    if (bodyText.isNotEmpty) {
      try {
        decoded = jsonDecode(bodyText);
      } catch (_) {
        decoded = null;
      }
    }

    if (status < 200 || status >= 300) {
      String detail = 'Gateway returned HTTP $status';
      if (decoded is Map<String, dynamic> && decoded['detail'] != null) {
        detail = decoded['detail'].toString();
      } else if (bodyText.trim().isNotEmpty) {
        detail = bodyText.trim();
      }
      throw SmartRoomApiException(detail, statusCode: status);
    }

    if (decoded is! Map<String, dynamic>) {
      throw const SmartRoomApiException('Gateway returned non-object JSON.');
    }
    return decoded;
  }
}
