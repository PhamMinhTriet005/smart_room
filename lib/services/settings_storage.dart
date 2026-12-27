import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import 'smart_room_service.dart';

/// Cached CoreIOT JWT pair stored securely on device.
class AuthTokens {
  const AuthTokens({this.token, this.refreshToken});

  final String? token;
  final String? refreshToken;
}

/// Persistence abstraction for settings and CoreIOT credentials/tokens.
abstract class SettingsStorage {
  Future<AppSettings> loadSettings();

  Future<void> saveSettings(AppSettings settings);

  Future<AuthTokens> loadTokens();

  Future<void> saveTokens(String? token, String? refreshToken);

  Future<void> clearTokens();
}

/// Device persistence combining SharedPreferences and FlutterSecureStorage.
class DeviceSettingsStorage implements SettingsStorage {
  DeviceSettingsStorage({FlutterSecureStorage? secureStorage})
    : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  static const String _kConnectionMode = 'smartroom.connection_mode';
  static const String _kCoreIotUrl = 'smartroom.coreiot_base_url';
  static const String _kCoreIotDeviceId = 'smartroom.coreiot_device_id';
  static const String _kGatewayUrl = 'smartroom.gateway_base_url';
  static const String _kPollSeconds = 'smartroom.poll_interval_seconds';
  static const String _kNotificationsEnabled =
      'smartroom.notifications_enabled';
  static const String _kThemePreference = 'smartroom.theme_preference';

  static const String _kSecureUsername = 'smartroom.coreiot_username';
  static const String _kSecurePassword = 'smartroom.coreiot_password';
  static const String _kSecureJwt = 'smartroom.coreiot_jwt';
  static const String _kSecureRefreshJwt = 'smartroom.coreiot_refresh_jwt';

  final FlutterSecureStorage _secureStorage;

  @override
  Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final mode = ConnectionMode.fromStorageKey(
      prefs.getString(_kConnectionMode),
    );
    final coreIotUrl =
        prefs.getString(_kCoreIotUrl) ?? AppSettings.defaultCoreIotBaseUrl;
    final coreIotDeviceId = prefs.getString(_kCoreIotDeviceId) ?? '';
    final gatewayUrl =
        prefs.getString(_kGatewayUrl) ?? AppSettings.defaultGatewayBaseUrl;
    final pollSeconds =
        prefs.getInt(_kPollSeconds) ?? AppSettings.defaultPollIntervalSeconds;
    final notificationsEnabled = prefs.getBool(_kNotificationsEnabled) ?? true;
    final themePreference = AppThemePreference.fromStorageKey(
      prefs.getString(_kThemePreference),
    );

    final username = await _safeRead(_kSecureUsername);
    final password = await _safeRead(_kSecurePassword);

    return AppSettings(
      connectionMode: mode,
      coreIotBaseUrl: coreIotUrl,
      coreIotDeviceId: coreIotDeviceId,
      coreIotUsername: username ?? '',
      coreIotPassword: password ?? '',
      gatewayBaseUrl: gatewayUrl,
      pollIntervalSeconds: pollSeconds.clamp(2, 60),
      notificationsEnabled: notificationsEnabled,
      themePreference: themePreference,
    );
  }

  @override
  Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kConnectionMode, settings.connectionMode.storageKey);
    await prefs.setString(_kCoreIotUrl, settings.normalizedCoreIotBaseUrl);
    await prefs.setString(_kCoreIotDeviceId, settings.coreIotDeviceId.trim());
    await prefs.setString(_kGatewayUrl, settings.normalizedGatewayBaseUrl);
    await prefs.setInt(
      _kPollSeconds,
      settings.pollIntervalSeconds.clamp(2, 60),
    );
    await prefs.setBool(_kNotificationsEnabled, settings.notificationsEnabled);
    await prefs.setString(
      _kThemePreference,
      settings.themePreference.storageKey,
    );

    final usernameOk = await _writeOrDeleteIsolated(
      _kSecureUsername,
      settings.coreIotUsername.trim(),
    );
    final passwordOk = await _writeOrDeleteIsolated(
      _kSecurePassword,
      settings.coreIotPassword,
    );
    if (!usernameOk || !passwordOk) {
      throw const SmartRoomApiException(
        'Settings saved, but secure credential storage failed on this device.',
      );
    }
  }

  @override
  Future<AuthTokens> loadTokens() async {
    final token = await _safeRead(_kSecureJwt);
    final refresh = await _safeRead(_kSecureRefreshJwt);
    return AuthTokens(token: token, refreshToken: refresh);
  }

  @override
  Future<void> saveTokens(String? token, String? refreshToken) async {
    await _writeOrDeleteIsolated(_kSecureJwt, token);
    await _writeOrDeleteIsolated(_kSecureRefreshJwt, refreshToken);
  }

  @override
  Future<void> clearTokens() async {
    await saveTokens(null, null);
  }

  Future<String?> _safeRead(String key) async {
    try {
      return await _secureStorage.read(key: key);
    } catch (_) {
      return null;
    }
  }

  Future<bool> _writeOrDeleteIsolated(String key, String? value) async {
    try {
      if (value == null || value.isEmpty) {
        await _secureStorage.delete(key: key);
      } else {
        await _secureStorage.write(key: key, value: value);
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// Deterministic in-memory storage for unit and widget tests.
class InMemorySettingsStorage implements SettingsStorage {
  InMemorySettingsStorage([AppSettings? initial])
    : _settings = initial ?? const AppSettings();

  AppSettings _settings;
  AuthTokens _tokens = const AuthTokens();

  @override
  Future<AppSettings> loadSettings() async => _settings;

  @override
  Future<void> saveSettings(AppSettings settings) async {
    _settings = settings;
  }

  @override
  Future<AuthTokens> loadTokens() async => _tokens;

  @override
  Future<void> saveTokens(String? token, String? refreshToken) async {
    _tokens = AuthTokens(token: token, refreshToken: refreshToken);
  }

  @override
  Future<void> clearTokens() async {
    _tokens = const AuthTokens();
  }
}
