import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/smart_room_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/fan_control_card.dart';
import '../widgets/metric_card.dart';
import '../widgets/status_badge_bar.dart';

/// Primary live telemetry and fan control screen.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.controller,
    required this.onShowMessage,
  });

  final SmartRoomController controller;
  final void Function(String message, {bool isError}) onShowMessage;

  @override
  Widget build(BuildContext context) {
    final snapshot = controller.snapshot;
    final error = controller.errorMessage;

    if (controller.isLoading && snapshot == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: controller.refreshNow,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          StatusBadgeBar(
            mode: controller.settings.connectionMode,
            snapshot: snapshot,
          ),
          const SizedBox(height: 10),
          _LastUpdatedRow(lastUpdatedAt: snapshot?.lastUpdatedAt),
          if (error != null) ...[
            const SizedBox(height: 12),
            _ErrorNoticeCard(message: error, onRetry: controller.refreshNow),
          ],
          const SizedBox(height: 12),
          _TelemetryGrid(snapshot: snapshot),
          const SizedBox(height: 14),
          FanControlCard(
            snapshot: snapshot,
            isBusy: controller.isCommandBusy,
            onModeChanged: (mode) =>
                _handleCommand(() => controller.setMode(mode)),
            onFanToggled: (on) => _handleCommand(() => controller.setFan(on)),
            onSpeedChanged: (speed) =>
                _handleCommand(() => controller.setFanSpeed(speed)),
          ),
          if (controller.isMockMode) ...[
            const SizedBox(height: 14),
            _MockDemoCard(
              hasActiveAlert: controller.hasActiveHighTempAlert,
              onSimulateSpike: () async {
                await controller.triggerMockHighTempSpike();
                onShowMessage('Simulated High Temperature (>30 °C) spike.');
              },
              onResetNormal: () async {
                await controller.resetMockNormalTemperature();
                onShowMessage('Restored normal room temperature.');
              },
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _handleCommand(Future<CommandResult> Function() action) async {
    final result = await action();
    onShowMessage(result.message, isError: !result.success);
  }
}

class _LastUpdatedRow extends StatelessWidget {
  const _LastUpdatedRow({required this.lastUpdatedAt});

  final DateTime? lastUpdatedAt;

  @override
  Widget build(BuildContext context) {
    final formatted = lastUpdatedAt == null
        ? 'Waiting for first sample...'
        : 'Updated ${DateFormat('HH:mm:ss').format(lastUpdatedAt!.toLocal())}';
    return Text(
      formatted,
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    );
  }
}

class _TelemetryGrid extends StatelessWidget {
  const _TelemetryGrid({required this.snapshot});

  final TelemetrySnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final temp = snapshot?.temperature;
    final hum = snapshot?.humidity;
    final predT = snapshot?.predTemperature5m;
    final predH = snapshot?.predHumidity5m;
    final scaledLabel = MediaQuery.textScalerOf(context).scale(14);

    return LayoutBuilder(
      builder: (context, constraints) {
        final singleColumn = constraints.maxWidth < 300 || scaledLabel > 20;
        final itemWidth = singleColumn
            ? constraints.maxWidth
            : ((constraints.maxWidth - 12) / 2).clamp(0.0, double.infinity);

        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            SizedBox(
              width: itemWidth,
              child: MetricCard(
                label: 'Temperature',
                value: temp == null ? '-- °C' : '${temp.toStringAsFixed(1)} °C',
                icon: Icons.thermostat_outlined,
                accentColor: AppTheme.temperatureColor,
                subtitle: (snapshot?.sensorOk ?? false)
                    ? 'DHT20 sensor OK'
                    : 'Waiting for sensor',
              ),
            ),
            SizedBox(
              width: itemWidth,
              child: MetricCard(
                label: 'Humidity',
                value: hum == null ? '-- %' : '${hum.toStringAsFixed(1)} %',
                icon: Icons.water_drop_outlined,
                accentColor: AppTheme.humidityColor,
                subtitle: 'Relative humidity',
              ),
            ),
            SizedBox(
              width: itemWidth,
              child: MetricCard(
                label: 'TinyML +5m Temp',
                value: predT == null
                    ? 'Waiting...'
                    : '${predT.toStringAsFixed(1)} °C',
                icon: Icons.auto_graph_outlined,
                accentColor: AppTheme.predictedTempColor,
                subtitle: 'On-device MLP forecast',
              ),
            ),
            SizedBox(
              width: itemWidth,
              child: MetricCard(
                label: 'TinyML +5m Hum',
                value: predH == null
                    ? 'Waiting...'
                    : '${predH.toStringAsFixed(1)} %',
                icon: Icons.insights_outlined,
                accentColor: AppTheme.predictedHumidityColor,
                subtitle: 'On-device MLP forecast',
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ErrorNoticeCard extends StatelessWidget {
  const _ErrorNoticeCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.errorContainer.withValues(alpha: 0.45),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: scheme.error),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: scheme.onErrorContainer),
              ),
            ),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

class _MockDemoCard extends StatelessWidget {
  const _MockDemoCard({
    required this.hasActiveAlert,
    required this.onSimulateSpike,
    required this.onResetNormal,
  });

  final bool hasActiveAlert;
  final VoidCallback onSimulateSpike;
  final VoidCallback onResetNormal;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.science_outlined, color: scheme.tertiary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Mock Demo Simulator',
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Hardware-free simulation running. Trigger a >30 °C spike to test AUTO PWM ramping, alert badge, and notifications.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: onSimulateSpike,
                  icon: const Icon(Icons.local_fire_department_outlined),
                  label: const Text('Simulate >30 °C Spike'),
                ),
                if (hasActiveAlert)
                  OutlinedButton.icon(
                    onPressed: onResetNormal,
                    icon: const Icon(Icons.ac_unit_outlined),
                    label: const Text('Reset Normal Temp'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
