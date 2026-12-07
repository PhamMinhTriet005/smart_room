import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';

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

    var username = '';
    var password = '';
    try {
      username = await _secureStorage.read(key: _kSecureUsername) ?? '';
      password = await _secureStorage.read(key: _kSecurePassword) ?? '';
    } catch (_) {
      // Fallback to empty credentials if secure keystore is unavailable.
    }

    return AppSettings(
      connectionMode: mode,
      coreIotBaseUrl: coreIotUrl,
      coreIotDeviceId: coreIotDeviceId,
      coreIotUsername: username,
      coreIotPassword: password,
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

    try {
      await _writeOrDelete(_kSecureUsername, settings.coreIotUsername.trim());
      await _writeOrDelete(_kSecurePassword, settings.coreIotPassword);
    } catch (_) {
      // Ignore keystore write errors on unsupported platforms.
    }
  }

  @override
  Future<AuthTokens> loadTokens() async {
    try {
      final token = await _secureStorage.read(key: _kSecureJwt);
      final refresh = await _secureStorage.read(key: _kSecureRefreshJwt);
      return AuthTokens(token: token, refreshToken: refresh);
    } catch (_) {
      return const AuthTokens();
    }
  }

  @override
  Future<void> saveTokens(String? token, String? refreshToken) async {
    try {
      await _writeOrDelete(_kSecureJwt, token);
      await _writeOrDelete(_kSecureRefreshJwt, refreshToken);
    } catch (_) {
      // Ignore keystore write errors on unsupported platforms.
    }
  }

  @override
  Future<void> clearTokens() async {
    await saveTokens(null, null);
  }

  Future<void> _writeOrDelete(String key, String? value) async {
    if (value == null || value.isEmpty) {
      await _secureStorage.delete(key: key);
    } else {
      await _secureStorage.write(key: key, value: value);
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
