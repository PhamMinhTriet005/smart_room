import 'connection_mode.dart';

/// User theme preference persisted locally.
enum AppThemePreference {
  system(storageKey: 'system', label: 'System'),
  light(storageKey: 'light', label: 'Light'),
  dark(storageKey: 'dark', label: 'Dark');

  const AppThemePreference({required this.storageKey, required this.label});

  final String storageKey;
  final String label;

  static AppThemePreference fromStorageKey(String? key) {
    for (final value in values) {
      if (value.storageKey == key) {
        return value;
      }
    }
    return AppThemePreference.system;
  }
}

/// Persisted user configuration without any hardcoded secrets.
class AppSettings {
  const AppSettings({
    this.connectionMode = ConnectionMode.mockDemo,
    this.coreIotBaseUrl = defaultCoreIotBaseUrl,
    this.coreIotDeviceId = '',
    this.coreIotUsername = '',
    this.coreIotPassword = '',
    this.gatewayBaseUrl = defaultGatewayBaseUrl,
    this.pollIntervalSeconds = defaultPollIntervalSeconds,
    this.notificationsEnabled = true,
    this.themePreference = AppThemePreference.system,
  });

  static const String defaultCoreIotBaseUrl = 'https://app.coreiot.io';
  static const String defaultGatewayBaseUrl = 'http://192.168.1.100:8000';
  static const int defaultPollIntervalSeconds = 5;

  final ConnectionMode connectionMode;
  final String coreIotBaseUrl;
  final String coreIotDeviceId;
  final String coreIotUsername;
  final String coreIotPassword;
  final String gatewayBaseUrl;
  final int pollIntervalSeconds;
  final bool notificationsEnabled;
  final AppThemePreference themePreference;

  String get normalizedCoreIotBaseUrl => _stripTrailingSlash(
    coreIotBaseUrl.trim().isEmpty
        ? defaultCoreIotBaseUrl
        : coreIotBaseUrl.trim(),
  );

  String get normalizedGatewayBaseUrl => _stripTrailingSlash(
    gatewayBaseUrl.trim().isEmpty
        ? defaultGatewayBaseUrl
        : gatewayBaseUrl.trim(),
  );

  bool get isCoreIotConfigured =>
      normalizedCoreIotBaseUrl.isNotEmpty &&
      coreIotDeviceId.trim().isNotEmpty &&
      coreIotUsername.trim().isNotEmpty &&
      coreIotPassword.isNotEmpty;

  bool get isGatewayConfigured => normalizedGatewayBaseUrl.isNotEmpty;

  AppSettings copyWith({
    ConnectionMode? connectionMode,
    String? coreIotBaseUrl,
    String? coreIotDeviceId,
    String? coreIotUsername,
    String? coreIotPassword,
    String? gatewayBaseUrl,
    int? pollIntervalSeconds,
    bool? notificationsEnabled,
    AppThemePreference? themePreference,
  }) {
    return AppSettings(
      connectionMode: connectionMode ?? this.connectionMode,
      coreIotBaseUrl: coreIotBaseUrl ?? this.coreIotBaseUrl,
      coreIotDeviceId: coreIotDeviceId ?? this.coreIotDeviceId,
      coreIotUsername: coreIotUsername ?? this.coreIotUsername,
      coreIotPassword: coreIotPassword ?? this.coreIotPassword,
      gatewayBaseUrl: gatewayBaseUrl ?? this.gatewayBaseUrl,
      pollIntervalSeconds: pollIntervalSeconds ?? this.pollIntervalSeconds,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      themePreference: themePreference ?? this.themePreference,
    );
  }

  static String _stripTrailingSlash(String url) {
    var result = url;
    while (result.endsWith('/')) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }
}
