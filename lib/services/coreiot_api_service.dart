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

const int _maxEpochMs = 8640000000000000;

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
      'fan,fan_speed,mode,firmware_title,firmware_version,ota_state,'
      'ota_error,current_fw_title,current_fw_version,fw_state,fw_error';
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
  Future<void>? _authInFlight;

  static String _normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  String _encodedDeviceId() => Uri.encodeComponent(_deviceId);

  Uri _uri(String path, [Map<String, String>? queryParameters]) {
    final validationError = AppSettings.validateHttpUrl(
      _baseUrl,
      requireHttps: true,
    );
    if (validationError != null) {
      throw SmartRoomApiException('Invalid CoreIOT URL: $validationError');
    }
    try {
      final parsed = Uri.parse('$_baseUrl$path');
      if (queryParameters == null || queryParameters.isEmpty) {
        return parsed;
      }
      return parsed.replace(queryParameters: queryParameters);
    } catch (e) {
      throw SmartRoomApiException('Invalid CoreIOT endpoint URL: $e');
    }
  }

  void _requireConfigured() {
    final urlError = AppSettings.validateHttpUrl(_baseUrl, requireHttps: true);
    if (urlError != null) {
      throw SmartRoomApiException('Invalid CoreIOT URL: $urlError');
    }
    final deviceError = AppSettings.validateDeviceId(_deviceId);
    if (deviceError != null) {
      throw SmartRoomApiException(deviceError);
    }
    if (_username.isEmpty || _password.isEmpty) {
      throw const SmartRoomApiException(
        'Configure CoreIOT Username and Password in Settings.',
      );
    }
  }

  @override
  Future<TelemetrySnapshot> fetchLatest() async {
    _requireConfigured();
    final response = await _authorizedRequest(
      'GET',
      _uri(
        '/api/plugins/telemetry/DEVICE/${_encodedDeviceId()}/values/timeseries',
        {'keys': _latestKeys, 'useStrictDataTypes': 'true'},
      ),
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
      _uri(
        '/api/plugins/telemetry/DEVICE/${_encodedDeviceId()}/values/timeseries',
        {
          'keys': _historyKeys,
          'startTs': '$startMs',
          'endTs': '$endMs',
          'limit': '800',
          'agg': 'NONE',
          'orderBy': 'ASC',
          'useStrictDataTypes': 'true',
        },
      ),
    );
    final jsonMap = _decodeJsonMap(
      response,
      errorPrefix: 'Failed to load CoreIOT chart history',
    );

    // Align keys written within the same second so minor publish jitter merges.
    final bySecondTs = SplayTreeMap<int, _PointAccumulator>();
    void collect(String key, void Function(_PointAccumulator, double) assign) {
      final rawList = jsonMap[key];
      if (rawList is! List) return;
      for (final item in rawList) {
        if (item is! Map<String, dynamic>) continue;
        final ts = _parseInt(item['ts']);
        final value = _parseDouble(item['value']);
        if (ts == null || ts <= 0 || ts > _maxEpochMs || value == null) {
          continue;
        }
        final bucketTs = (ts ~/ 1000) * 1000;
        final acc = bySecondTs.putIfAbsent(
          bucketTs,
          () => _PointAccumulator(bucketTs),
        );
        assign(acc, value);
      }
    }

    collect('temperature', (acc, v) => acc.temperature = v);
    collect('humidity', (acc, v) => acc.humidity = v);
    collect('pred_temperature_5m', (acc, v) => acc.predTemp = v);
    collect('pred_humidity_5m', (acc, v) => acc.predHum = v);

    return bySecondTs.values
        .map((acc) => acc.toPoint())
        .where((p) => p.hasAnyMetric)
        .toList(growable: false);
  }

  @override
  Future<List<AlarmItem>> fetchAlarms() async {
    _requireConfigured();
    final response = await _authorizedRequest(
      'GET',
      _uri('/api/alarm/DEVICE/${_encodedDeviceId()}', const {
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
    final trimmed = alarmId.trim();
    if (trimmed.isEmpty) {
      throw const SmartRoomApiException('Invalid alarm ID.');
    }
    final response = await _authorizedRequest(
      'POST',
      _uri('/api/alarm/${Uri.encodeComponent(trimmed)}/ack'),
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
  Future<void> clearAlarm(String alarmId) async {
    _requireConfigured();
    final trimmed = alarmId.trim();
    if (trimmed.isEmpty) {
      throw const SmartRoomApiException('Invalid alarm ID.');
    }
    final response = await _authorizedRequest(
      'POST',
      _uri('/api/alarm/${Uri.encodeComponent(trimmed)}/clear'),
    );
    if (response.statusCode == 403) {
      throw const SmartRoomApiException(
        'Your CoreIOT account does not have permission to clear alarms.',
        statusCode: 403,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SmartRoomApiException(
        _extractErrorMessage(response, 'Failed to clear alarm'),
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
      await _runSingleFlightAuth(() => _login());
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
      _uri('/api/plugins/rpc/oneway/${_encodedDeviceId()}'),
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
          '/api/plugins/telemetry/DEVICE/${_encodedDeviceId()}/values/attributes/SERVER_SCOPE',
          const {'keys': 'active,lastActivityTime'},
        ),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! List) return null;

      int? lastActivityMs;
      for (final item in decoded) {
        if (item is! Map<String, dynamic>) continue;
        final key = item['key'];
        final val = item['value'];
        if (key == 'active') {
          if (val is bool) return val;
          if (val is num) return val != 0;
          if (val is String) {
            final lower = val.trim().toLowerCase();
            if (lower == 'true' || lower == '1') return true;
            if (lower == 'false' || lower == '0') return false;
          }
        } else if (key == 'lastActivityTime') {
          lastActivityMs = _parseInt(val);
        }
      }

      if (lastActivityMs != null &&
          lastActivityMs > 0 &&
          lastActivityMs <= _maxEpochMs) {
        final lastActivity = DateTime.fromMillisecondsSinceEpoch(
          lastActivityMs,
        );
        return DateTime.now().difference(lastActivity).abs() <=
            const Duration(seconds: 60);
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
      await _runSingleFlightAuth(() => _login());
    }

    var response = await _sendRaw(method, uri, body: body);
    if (response.statusCode == 401) {
      await _runSingleFlightAuth(() => _tryRefreshOrRelogin());
      response = await _sendRaw(method, uri, body: body);
    }
    return response;
  }

  Future<void> _runSingleFlightAuth(Future<void> Function() action) async {
    final existing = _authInFlight;
    if (existing != null) {
      return existing;
    }
    final completer = Completer<void>();
    _authInFlight = completer.future;
    try {
      await action();
      completer.complete();
    } catch (e, st) {
      completer.completeError(e, st);
      rethrow;
    } finally {
      _authInFlight = null;
    }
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

  Future<void> _tryRefreshOrRelogin() async {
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
            return;
          }
        }
      } catch (_) {
        // Fall back to full re-login below.
      }
    }

    try {
      await _login();
    } catch (_) {
      // Clear stale tokens so subsequent requests don't repeat doomed 401s.
      _token = null;
      _refreshToken = null;
      await _onTokensUpdated?.call(null, null);
      rethrow;
    }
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
    } on SmartRoomApiException {
      rethrow;
    } catch (e) {
      throw SmartRoomApiException('CoreIOT login network error: $e');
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
  double? parsed;
  if (value is num) {
    parsed = value.toDouble();
  } else if (value is String) {
    parsed = double.tryParse(value.trim());
  }
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
}

int? _parseInt(dynamic value) {
  if (value is int) return value;
  if (value is num) {
    if (!value.isFinite) return null;
    return value.round();
  }
  if (value is String) {
    final trimmed = value.trim();
    final direct = int.tryParse(trimmed);
    if (direct != null) return direct;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) return null;
    return parsed.round();
  }
  return null;
}
