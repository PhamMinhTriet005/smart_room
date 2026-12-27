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

  static const int _maxHistoryPoints = 720;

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

  Uri _uri(String path) {
    final validationError = AppSettings.validateHttpUrl(_baseUrl);
    if (validationError != null) {
      throw SmartRoomApiException('Invalid Gateway URL: $validationError');
    }
    return Uri.parse('$_baseUrl$path');
  }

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
    if (_historyBuffer.isEmpty) {
      return const <TelemetryPoint>[];
    }
    final now = DateTime.now();
    final latest = _historyBuffer.last.timestamp;
    final reference = latest.isBefore(now) ? latest : now;
    final cutoff = reference.subtract(window.duration);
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
  Future<void> clearAlarm(String alarmId) async {
    _alarmTracker.clear(alarmId);
  }

  @override
  Future<TelemetrySnapshot?> setMode(FanMode mode) async {
    final device = await _postJson('/api/mode', <String, dynamic>{
      'mode': mode.apiValue,
    });
    final updated = TelemetrySnapshot.fromDeviceJson(
      device,
      previous: _lastSnapshot,
      markOnline: true,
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
      markOnline: true,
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
      markOnline: true,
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
    if (!snapshot.deviceOnline || !snapshot.sensorOk) {
      return;
    }

    final point = snapshot.toTelemetryPoint();
    if (point != null) {
      final last = _historyBuffer.isEmpty ? null : _historyBuffer.last;
      if (last != null &&
          last.timestamp.millisecondsSinceEpoch ==
              point.timestamp.millisecondsSinceEpoch) {
        _historyBuffer[_historyBuffer.length - 1] = last.mergeWith(point);
      } else {
        _historyBuffer.add(point);
        if (_historyBuffer.length > _maxHistoryPoints) {
          _historyBuffer.removeRange(
            0,
            _historyBuffer.length - _maxHistoryPoints,
          );
        }
      }
    }

    _alarmTracker.evaluateTemperature(
      snapshot.temperature,
      at: snapshot.sensorTimestamp ?? snapshot.lastUpdatedAt,
    );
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
      var detail = 'Gateway returned HTTP $status';
      if (decoded is Map<String, dynamic> && decoded['detail'] != null) {
        final rawDetail = decoded['detail'];
        if (rawDetail is List) {
          final messages = rawDetail
              .map((entry) {
                if (entry is Map<String, dynamic> && entry['msg'] != null) {
                  return entry['msg'].toString();
                }
                return entry.toString();
              })
              .where((m) => m.trim().isNotEmpty)
              .toList(growable: false);
          if (messages.isNotEmpty) {
            detail = messages.join('; ');
          }
        } else {
          detail = rawDetail.toString();
        }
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
