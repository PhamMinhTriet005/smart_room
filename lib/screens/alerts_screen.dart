import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/smart_room_controller.dart';
import '../theme/app_theme.dart';

/// Displays High Temperature (>30 C) alarms with severity, status, and ack.
class AlertsScreen extends StatelessWidget {
  const AlertsScreen({
    super.key,
    required this.controller,
    required this.onShowMessage,
  });

  final SmartRoomController controller;
  final void Function(String message, {bool isError}) onShowMessage;

  @override
  Widget build(BuildContext context) {
    final alarms = controller.alarms;
    final activeCount = controller.activeUnacknowledgedAlarmCount;

    return RefreshIndicator(
      onRefresh: controller.refreshNow,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _AlertsHeaderCard(
            activeCount: activeCount,
            isMockMode: controller.isMockMode,
            hasActiveAlert: controller.hasActiveHighTempAlert,
            onSimulateSpike: () async {
              await controller.triggerMockHighTempSpike();
              onShowMessage('Simulated High Temperature (>30 °C) alarm.');
            },
            onCoolDown: () async {
              await controller.resetMockNormalTemperature();
              onShowMessage('Simulated temperature drop (<=29 °C).');
            },
          ),
          const SizedBox(height: 14),
          if (alarms.isEmpty)
            const _EmptyAlarmsCard()
          else
            for (final alarm in alarms) ...[
              _AlarmTileCard(
                alarm: alarm,
                onAcknowledge:
                    alarm.isActiveUnacknowledged && alarm.canAcknowledge
                    ? () async {
                        final res = await controller.acknowledgeAlarm(alarm.id);
                        onShowMessage(res.message, isError: !res.success);
                      }
                    : null,
              ),
              const SizedBox(height: 10),
            ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _AlertsHeaderCard extends StatelessWidget {
  const _AlertsHeaderCard({
    required this.activeCount,
    required this.isMockMode,
    required this.hasActiveAlert,
    required this.onSimulateSpike,
    required this.onCoolDown,
  });

  final int activeCount;
  final bool isMockMode;
  final bool hasActiveAlert;
  final VoidCallback onSimulateSpike;
  final VoidCallback onCoolDown;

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
                Icon(
                  activeCount > 0
                      ? Icons.notifications_active_outlined
                      : Icons.notifications_none_outlined,
                  color: activeCount > 0 ? scheme.error : scheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    activeCount > 0
                        ? '$activeCount Active High-Temp Alarm${activeCount == 1 ? '' : 's'}'
                        : 'All Clear · Threshold >30 °C',
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'SmartRoom T12 RuleChain triggers an alarm above 30 °C and clears below or at 29 °C.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (isMockMode) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: onSimulateSpike,
                    icon: const Icon(Icons.warning_amber_rounded),
                    label: const Text('Simulate High Temp Alarm'),
                  ),
                  if (hasActiveAlert)
                    OutlinedButton.icon(
                      onPressed: onCoolDown,
                      icon: const Icon(Icons.check_circle_outline),
                      label: const Text('Cool Down (<=29 °C)'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AlarmTileCard extends StatelessWidget {
  const _AlarmTileCard({required this.alarm, this.onAcknowledge});

  final AlarmItem alarm;
  final VoidCallback? onAcknowledge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final statusColor = switch (alarm.status) {
      AlarmStatus.active => scheme.error,
      AlarmStatus.acknowledged => AppTheme.warningColor,
      AlarmStatus.cleared => AppTheme.onlineColor,
    };

    final timeFormatted = DateFormat.yMMMd().add_Hms().format(
      alarm.createdAt.toLocal(),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  alarm.isCleared
                      ? Icons.check_circle_outline
                      : Icons.thermostat_auto_outlined,
                  color: statusColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    alarm.type,
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    alarm.status.label,
                    style: textTheme.labelSmall?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  'Severity: ${alarm.severity.label}',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (alarm.temperature != null)
                  Text(
                    'Temp: ${alarm.temperature!.toStringAsFixed(1)} °C',
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                Text(
                  timeFormatted,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (alarm.details != null) ...[
              const SizedBox(height: 6),
              Text(alarm.details!, style: textTheme.bodySmall),
            ],
            if (onAcknowledge != null) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonal(
                  onPressed: onAcknowledge,
                  child: const Text('Acknowledge'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyAlarmsCard extends StatelessWidget {
  const _EmptyAlarmsCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
        child: Column(
          children: [
            Icon(
              Icons.verified_user_outlined,
              size: 42,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              'No High Temperature alarms recorded',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(
              'Alarms appear here whenever temperature exceeds 30 °C.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
