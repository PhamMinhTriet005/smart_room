import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/services.dart';
import '../state/smart_room_controller.dart';

/// Connection mode, credentials, polling interval, and diagnostics screen.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
    required this.onShowMessage,
  });

  final SmartRoomController controller;
  final void Function(String message, {bool isError}) onShowMessage;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const List<int> _pollOptions = <int>[3, 5, 10, 15, 30, 60];

  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _coreIotUrlController;
  late final TextEditingController _coreIotDeviceIdController;
  late final TextEditingController _coreIotUsernameController;
  late final TextEditingController _coreIotPasswordController;
  late final TextEditingController _gatewayUrlController;

  late ConnectionMode _mode;
  late int _pollSeconds;
  late bool _notificationsEnabled;
  late AppThemePreference _themePreference;

  bool _obscurePassword = true;
  bool _isTesting = false;
  bool _isSaving = false;
  bool _hydratedFromStorage = false;
  bool _hasUserEdited = false;
  int _testEpoch = 0;
  ConnectionTestResult? _testResult;

  @override
  void initState() {
    super.initState();
    _coreIotUrlController = TextEditingController();
    _coreIotDeviceIdController = TextEditingController();
    _coreIotUsernameController = TextEditingController();
    _coreIotPasswordController = TextEditingController();
    _gatewayUrlController = TextEditingController();
    _loadFromSettings(widget.controller.settings);
    _hydratedFromStorage = widget.controller.initialized;
    widget.controller.addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    if (!_hydratedFromStorage &&
        widget.controller.initialized &&
        !_hasUserEdited &&
        mounted) {
      setState(() {
        _hydratedFromStorage = true;
        _loadFromSettings(widget.controller.settings);
      });
    }
  }

  void _loadFromSettings(AppSettings s) {
    _mode = s.connectionMode;
    _pollSeconds = _pollOptions.contains(s.pollIntervalSeconds)
        ? s.pollIntervalSeconds
        : AppSettings.defaultPollIntervalSeconds;
    _notificationsEnabled = s.notificationsEnabled;
    _themePreference = s.themePreference;
    _coreIotUrlController.text = s.coreIotBaseUrl;
    _coreIotDeviceIdController.text = s.coreIotDeviceId;
    _coreIotUsernameController.text = s.coreIotUsername;
    _coreIotPasswordController.text = s.coreIotPassword;
    _gatewayUrlController.text = s.gatewayBaseUrl;
  }

  void _markDirty() {
    _hasUserEdited = true;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _coreIotUrlController.dispose();
    _coreIotDeviceIdController.dispose();
    _coreIotUsernameController.dispose();
    _coreIotPasswordController.dispose();
    _gatewayUrlController.dispose();
    super.dispose();
  }

  AppSettings _buildDraftSettings() {
    return AppSettings(
      connectionMode: _mode,
      coreIotBaseUrl: _coreIotUrlController.text.trim(),
      coreIotDeviceId: _coreIotDeviceIdController.text.trim(),
      coreIotUsername: _coreIotUsernameController.text.trim(),
      coreIotPassword: _coreIotPasswordController.text,
      gatewayBaseUrl: _gatewayUrlController.text.trim(),
      pollIntervalSeconds: _pollSeconds,
      notificationsEnabled: _notificationsEnabled,
      themePreference: _themePreference,
    );
  }

  bool _validateForm() {
    if (_mode == ConnectionMode.mockDemo) {
      return true;
    }
    return _formKey.currentState?.validate() ?? true;
  }

  Future<void> _runTestConnection() async {
    if (_isTesting || _isSaving) return;
    if (!_validateForm()) return;

    final epoch = ++_testEpoch;
    setState(() {
      _isTesting = true;
      _testResult = null;
    });
    try {
      final result = await widget.controller.testConnection(
        _buildDraftSettings(),
      );
      if (!mounted || epoch != _testEpoch) return;
      setState(() => _testResult = result);
    } catch (e) {
      if (!mounted || epoch != _testEpoch) return;
      setState(
        () => _testResult = ConnectionTestResult(
          success: false,
          message: 'Connection test failed: $e',
        ),
      );
    } finally {
      if (mounted && epoch == _testEpoch) {
        setState(() => _isTesting = false);
      }
    }
  }

  Future<void> _saveSettings() async {
    if (_isSaving || _isTesting) return;
    if (!_validateForm()) return;

    setState(() => _isSaving = true);
    try {
      final draft = _buildDraftSettings();
      await widget.controller.updateSettings(draft);
      if (!mounted) return;
      _hasUserEdited = false;
      _loadFromSettings(widget.controller.settings);
      widget.onShowMessage('Settings saved (${_mode.label}).');
    } on SmartRoomApiException catch (e) {
      if (!mounted) return;
      widget.onShowMessage(e.message, isError: true);
    } catch (e) {
      if (!mounted) return;
      widget.onShowMessage('Failed to save settings: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final actionsDisabled = _isTesting || _isSaving;

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Connection Mode',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  RadioGroup<ConnectionMode>(
                    groupValue: _mode,
                    onChanged: (value) {
                      if (value != null && value != _mode) {
                        setState(() {
                          _testEpoch++;
                          _isTesting = false;
                          _mode = value;
                          _testResult = null;
                          _markDirty();
                        });
                      }
                    },
                    child: Column(
                      children: [
                        for (final mode in ConnectionMode.values)
                          RadioListTile<ConnectionMode>(
                            contentPadding: EdgeInsets.zero,
                            value: mode,
                            title: Row(
                              children: [
                                Flexible(child: Text(mode.label)),
                                if (mode == ConnectionMode.coreIotCloud) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scheme.primaryContainer,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      'Remote',
                                      style: textTheme.labelSmall?.copyWith(
                                        color: scheme.onPrimaryContainer,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            subtitle: Text(mode.description),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_mode == ConnectionMode.coreIotCloud) _buildCoreIotCard(context),
          if (_mode == ConnectionMode.localGateway) _buildGatewayCard(context),
          if (_mode != ConnectionMode.mockDemo) const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'App Preferences',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    key: ValueKey<int>(_pollSeconds),
                    initialValue: _pollSeconds,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Polling Interval',
                      border: OutlineInputBorder(),
                    ),
                    items: const <DropdownMenuItem<int>>[
                      DropdownMenuItem(
                        value: 3,
                        child: Text('Every 3 seconds'),
                      ),
                      DropdownMenuItem(
                        value: 5,
                        child: Text('Every 5 seconds (default)'),
                      ),
                      DropdownMenuItem(
                        value: 10,
                        child: Text('Every 10 seconds'),
                      ),
                      DropdownMenuItem(
                        value: 15,
                        child: Text('Every 15 seconds'),
                      ),
                      DropdownMenuItem(
                        value: 30,
                        child: Text('Every 30 seconds'),
                      ),
                      DropdownMenuItem(
                        value: 60,
                        child: Text('Every 60 seconds'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() {
                          _pollSeconds = value;
                          _markDirty();
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<AppThemePreference>(
                    key: ValueKey<AppThemePreference>(_themePreference),
                    initialValue: _themePreference,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Theme',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final pref in AppThemePreference.values)
                        DropdownMenuItem(value: pref, child: Text(pref.label)),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() {
                          _themePreference = value;
                          _markDirty();
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Local Push Notifications'),
                    subtitle: const Text(
                      'Notify when room temperature exceeds 30 °C',
                    ),
                    value: _notificationsEnabled,
                    onChanged: (val) => setState(() {
                      _notificationsEnabled = val;
                      _markDirty();
                    }),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_testResult != null) ...[
            _ConnectionTestBanner(result: _testResult!),
            const SizedBox(height: 14),
          ],
          LayoutBuilder(
            builder: (context, constraints) {
              final testButton = OutlinedButton.icon(
                onPressed: actionsDisabled ? null : _runTestConnection,
                icon: _isTesting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.network_check_outlined),
                label: Text(_isTesting ? 'Testing...' : 'Test Connection'),
              );
              final saveButton = FilledButton.icon(
                onPressed: actionsDisabled ? null : _saveSettings,
                icon: const Icon(Icons.save_outlined),
                label: Text(_isSaving ? 'Saving...' : 'Save Settings'),
              );

              if (constraints.maxWidth < 360) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    testButton,
                    const SizedBox(height: 10),
                    saveButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: testButton),
                  const SizedBox(width: 12),
                  Expanded(child: saveButton),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildCoreIotCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'CoreIOT Cloud Configuration',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _coreIotUrlController,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) => _markDirty(),
              validator: (v) =>
                  AppSettings.validateHttpUrl(v ?? '', requireHttps: true),
              decoration: const InputDecoration(
                labelText: 'CoreIOT Base URL',
                hintText: AppSettings.defaultCoreIotBaseUrl,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _coreIotDeviceIdController,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) => _markDirty(),
              validator: (v) => AppSettings.validateDeviceId(v ?? ''),
              decoration: const InputDecoration(
                labelText: 'Device ID (UUID)',
                hintText: 'Copy from CoreIOT Devices -> Device details',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _coreIotUsernameController,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) => _markDirty(),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Username / email is required.'
                  : null,
              decoration: const InputDecoration(
                labelText: 'CoreIOT Username / Email',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _coreIotPasswordController,
              obscureText: _obscurePassword,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              onChanged: (_) => _markDirty(),
              validator: (v) =>
                  (v == null || v.isEmpty) ? 'Password is required.' : null,
              decoration: InputDecoration(
                labelText: 'CoreIOT Password',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Credentials and JWTs are stored encrypted on this device and never hardcoded.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGatewayCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Local Gateway LAN Configuration',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _gatewayUrlController,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) => _markDirty(),
              validator: (v) => AppSettings.validateHttpUrl(v ?? ''),
              decoration: const InputDecoration(
                labelText: 'Gateway Base URL',
                hintText: AppSettings.defaultGatewayBaseUrl,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Run gateway on PC with: uvicorn gateway:app --host 0.0.0.0 --port 8000. On Android Emulator, use http://10.0.2.2:8000.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectionTestBanner extends StatelessWidget {
  const _ConnectionTestBanner({required this.result});

  final ConnectionTestResult result;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = result.success ? scheme.primary : scheme.error;
    final bg = result.success
        ? scheme.primaryContainer.withValues(alpha: 0.45)
        : scheme.errorContainer.withValues(alpha: 0.45);

    return Card(
      color: bg,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(
              result.success ? Icons.check_circle_outline : Icons.error_outline,
              color: color,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                result.message,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
