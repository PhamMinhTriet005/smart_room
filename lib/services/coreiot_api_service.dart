import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import 'smart_room_service.dart';

typedef TokenUpdateCallback = Future<void> Function(
  String? token,
  String? refreshToken,
);

/// REST client for CoreIOT Cloud (ThingsBoard-compatible APIs).
class CoreIotApiService implements SmartRoomService {
  CoreIotApiService({
    required String baseUrl,
    required String deviceId,
    required String username,
    required this._password,
    String? initialToken,
    String? initialRefreshToken,
    this._onTokensUpdated,
    http.Client? client,
    this._timeout = const Duration(seconds: 8),
  }) : _baseUrl = _normalizeBaseUrl(baseUrl),
       _deviceId = deviceId.trim(),
       _username = username.trim(),
       _token = initialToken,
       _refreshToken = initialRefreshToken,
       _client = client ?? http.Client(),
       _ownsClient = client == null;

  static const String _latestKeys =
      'temperature,humidity,pred_temperature_5m,pred_humidity_5m,'
      'fan,fan_speed,mode,firmware_version,ota_state,fw_state,current_fw_version';
  static const String _historyKeys =
      'temperature,humidity,pred_temperature_5m,pred_humidity_5m';

  final String _baseUrl;
  final String _deviceId;
  final String _username;
  final String _password;
  final TokenUpdateCallback? _onTokensUpdated;
  final http.Client _client;
  final bool _ownsClient;
  final Duration _timeout;

  String? _token;
  String? _refreshToken;

  static String _normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Uri _uri(String path, [Map<String, String>? queryParameters]) {
    final parsed = Uri.parse('$_baseUrl$path');
    if (queryParameters == null || queryParameters.isEmpty) {
      return parsed;
    }
    return parsed.replace(queryParameters: queryParameters);
  }

  void _requireConfigured() {
    if (_baseUrl.isEmpty ||
        _deviceId.isEmpty ||
        _username.isEmpty ||
        _password.isEmpty) {
      throw const SmartRoomApiException(
        'Configure CoreIOT URL, Device ID, Username, and Password in Settings.',
      );
    }
  }

  @override
  Future<TelemetrySnapshot> fetchLatest() async {
    _requireConfigured();
    final response = await _authorizedRequest(
      'GET',
      _uri('/api/plugins/telemetry/DEVICE/$_deviceId/values/timeseries', {
        'keys': _latestKeys,
        'useStrictDataTypes': 'true',
      }),
    );
    final telemetryJson = _decodeJsonMap(
      response,
      errorPrefix: 'Failed to load CoreIOT telemetry',
    );
    final activeOverride = await _fetchDeviceActiveBestEffort();
    return TelemetrySnapshot.fromCoreIotTimeseries(
      telemetryJson,
      activeOverride: activeOverride,
    );
  }

  @override
  Future<List<TelemetryPoint>> fetchHistory(ChartTimeWindow window) async {
    _requireConfigured();
    final endMs = DateTime.now().millisecondsSinceEpoch;
    final startMs = endMs - window.duration.inMilliseconds;

    final response = await _authorizedRequest(
      'GET',
      _uri('/api/plugins/telemetry/DEVICE/$_deviceId/values/timeseries', {
        'keys': _historyKeys,
        'startTs': '$startMs',
        'endTs': '$endMs',
        'limit': '200',
        'agg': 'NONE',
        'useStrictDataTypes': 'true',
      }),
    );
    final jsonMap = _decodeJsonMap(
      response,
      errorPrefix: 'Failed to load CoreIOT chart history',
    );

    final byTs = SplayTreeMap<int, _PointAccumulator>();
    void collect(String key, void Function(_PointAccumulator, double) assign) {
      final rawList = jsonMap[key];
      if (rawList is! List) return;
      for (final item in rawList) {
        if (item is! Map<String, dynamic>) continue;
        final ts = _parseInt(item['ts']);
        final value = _parseDouble(item['value']);
        if (ts == null || value == null) continue;
        final acc = byTs.putIfAbsent(ts, () => _PointAccumulator(ts));
        assign(acc, value);
      }
    }

    collect('temperature', (acc, v) => acc.temperature = v);
    collect('humidity', (acc, v) => acc.humidity = v);
    collect('pred_temperature_5m', (acc, v) => acc.predTemp = v);
    collect('pred_humidity_5m', (acc, v) => acc.predHum = v);

    return byTs.values
        .map((acc) => acc.toPoint())
        .where((p) => p.hasAnyMetric)
        .toList(growable: false);
  }

  @override
  Future<List<AlarmItem>> fetchAlarms() async {
    _requireConfigured();
    final response = await _authorizedRequest(
      'GET',
      _uri('/api/alarm/DEVICE/$_deviceId', const {
        'pageSize': '30',
        'page': '0',
        'sortProperty': 'createdTime',
        'sortOrder': 'DESC',
      }),
    );
    final jsonMap = _decodeJsonMap(
      response,
      errorPrefix: 'Failed to fetch CoreIOT alarms',
    );
    final data = jsonMap['data'];
    if (data is! List) {
      return const <AlarmItem>[];
    }
    return data
        .whereType<Map<String, dynamic>>()
        .map(AlarmItem.fromCoreIotJson)
        .toList(growable: false);
  }

  @override
  Future<void> acknowledgeAlarm(String alarmId) async {
    _requireConfigured();
    final response = await _authorizedRequest(
      'POST',
      _uri('/api/alarm/$alarmId/ack'),
    );
    if (response.statusCode == 403) {
      throw const SmartRoomApiException(
        'Your CoreIOT account does not have permission to acknowledge alarms.',
        statusCode: 403,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SmartRoomApiException(
        _extractErrorMessage(response, 'Failed to acknowledge alarm'),
        statusCode: response.statusCode,
      );
    }
  }

  @override
  Future<TelemetrySnapshot?> setMode(FanMode mode) async {
    await _sendOnewayRpc('setMode', mode.apiValue);
    return null;
  }

  @override
  Future<TelemetrySnapshot?> setFan(bool on) async {
    await _sendOnewayRpc('setFan', on);
    return null;
  }

  @override
  Future<TelemetrySnapshot?> setFanSpeed(int speedPercent) async {
    await _sendOnewayRpc('setFanSpeed', speedPercent.clamp(0, 100));
    return null;
  }

  @override
  Future<ConnectionTestResult> testConnection() async {
    final sw = Stopwatch()..start();
    try {
      _requireConfigured();
      await _login();
      final snapshot = await fetchLatest();
      sw.stop();
      final status = snapshot.deviceOnline ? 'Device ONLINE' : 'Device OFFLINE';
      return ConnectionTestResult(
        success: true,
        latencyMs: sw.elapsedMilliseconds,
        message:
            'CoreIOT authenticated (${sw.elapsedMilliseconds} ms). $status.',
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
        message: 'CoreIOT connection failed: $e',
      );
    }
  }

  @override
  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  Future<void> _sendOnewayRpc(String method, Object params) async {
    _requireConfigured();
    final response = await _authorizedRequest(
      'POST',
      _uri('/api/plugins/rpc/oneway/$_deviceId'),
      body: <String, dynamic>{'method': method, 'params': params},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SmartRoomApiException(
        _extractErrorMessage(response, 'CoreIOT RPC $method failed'),
        statusCode: response.statusCode,
      );
    }
  }

  Future<bool?> _fetchDeviceActiveBestEffort() async {
    try {
      final response = await _authorizedRequest(
        'GET',
        _uri(
          '/api/plugins/telemetry/DEVICE/$_deviceId/values/attributes/SERVER_SCOPE',
          const {'keys': 'active,lastActivityTime'},
        ),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! List) return null;
      for (final item in decoded) {
        if (item is Map<String, dynamic> && item['key'] == 'active') {
          final val = item['value'];
          if (val is bool) return val;
          if (val is String) return val.toLowerCase() == 'true';
        }
      }
    } catch (_) {
      // Ignore permission or missing attribute errors; telemetry recency is used as fallback.
    }
    return null;
  }

  Future<http.Response> _authorizedRequest(
    String method,
    Uri uri, {
    Map<String, dynamic>? body,
  }) async {
    if (_token == null || _token!.isEmpty) {
      await _login();
    }

    var response = await _sendRaw(method, uri, body: body);
    if (response.statusCode == 401) {
      final refreshed = await _tryRefreshOrRelogin();
      if (refreshed) {
        response = await _sendRaw(method, uri, body: body);
      }
    }
    return response;
  }

  Future<http.Response> _sendRaw(
    String method,
    Uri uri, {
    Map<String, dynamic>? body,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      if (_token != null && _token!.isNotEmpty)
        'X-Authorization': 'Bearer $_token',
      if (body != null) 'Content-Type': 'application/json',
    };

    try {
      if (method == 'GET') {
        return await _client.get(uri, headers: headers).timeout(_timeout);
      }
      if (method == 'POST') {
        return await _client
            .post(
              uri,
              headers: headers,
              body: body == null ? null : jsonEncode(body),
            )
            .timeout(_timeout);
      }
      throw SmartRoomApiException('Unsupported HTTP method: $method');
    } on TimeoutException {
      throw SmartRoomApiException('CoreIOT request timed out at ${uri.host}.');
    } on SmartRoomApiException {
      rethrow;
    } catch (e) {
      throw SmartRoomApiException('CoreIOT network error: $e');
    }
  }

  Future<bool> _tryRefreshOrRelogin() async {
    if (_refreshToken != null && _refreshToken!.isNotEmpty) {
      try {
        final response = await _client
            .post(
              _uri('/api/auth/token'),
              headers: const <String, String>{
                'Content-Type': 'application/json',
              },
              body: jsonEncode(<String, String>{
                'refreshToken': _refreshToken!,
              }),
            )
            .timeout(_timeout);
        if (response.statusCode >= 200 && response.statusCode < 300) {
          final map = _decodeJsonMap(
            response,
            errorPrefix: 'CoreIOT token refresh failed',
          );
          final newToken = map['token']?.toString();
          final newRefresh = map['refreshToken']?.toString();
          if (newToken != null && newToken.isNotEmpty) {
            _token = newToken;
            if (newRefresh != null && newRefresh.isNotEmpty) {
              _refreshToken = newRefresh;
            }
            await _onTokensUpdated?.call(_token, _refreshToken);
            return true;
          }
        }
      } catch (_) {
        // Fall back to full re-login below.
      }
    }

    await _login();
    return true;
  }

  Future<void> _login() async {
    try {
      final response = await _client
          .post(
            _uri('/api/auth/login'),
            headers: const <String, String>{'Content-Type': 'application/json'},
            body: jsonEncode(<String, String>{
              'username': _username,
              'password': _password,
            }),
          )
          .timeout(_timeout);

      final map = _decodeJsonMap(response, errorPrefix: 'CoreIOT login failed');
      final token = map['token']?.toString() ?? '';
      final refreshToken = map['refreshToken']?.toString() ?? '';
      if (token.isEmpty) {
        throw const SmartRoomApiException(
          'CoreIOT login succeeded without returning a JWT token.',
        );
      }
      _token = token;
      _refreshToken = refreshToken.isEmpty ? null : refreshToken;
      await _onTokensUpdated?.call(_token, _refreshToken);
    } on TimeoutException {
      throw SmartRoomApiException('CoreIOT login timed out at $_baseUrl.');
    }
  }

  Map<String, dynamic> _decodeJsonMap(
    http.Response response, {
    required String errorPrefix,
  }) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SmartRoomApiException(
        _extractErrorMessage(response, errorPrefix),
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (_) {
      // Handled below.
    }
    throw SmartRoomApiException('$errorPrefix: invalid JSON response.');
  }

  String _extractErrorMessage(http.Response response, String fallback) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final msg = decoded['message'] ?? decoded['detail'];
        if (msg != null && msg.toString().trim().isNotEmpty) {
          return '$fallback: ${msg.toString().trim()}';
        }
      }
    } catch (_) {
      // Ignore parse failures.
    }
    return '$fallback (HTTP ${response.statusCode})';
  }
}

class _PointAccumulator {
  _PointAccumulator(this.ts);

  final int ts;
  double? temperature;
  double? humidity;
  double? predTemp;
  double? predHum;

  TelemetryPoint toPoint() => TelemetryPoint(
    timestamp: DateTime.fromMillisecondsSinceEpoch(ts),
    temperature: temperature,
    humidity: humidity,
    predTemperature5m: predTemp,
    predHumidity5m: predHum,
  );
}

double? _parseDouble(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}

int? _parseInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value.trim());
  return null;
}
