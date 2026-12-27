import 'package:material_ui/material_ui.dart';

import '../models/models.dart';

/// Interactive Fan Mode, ON/OFF, and PWM slider control card.
class FanControlCard extends StatefulWidget {
  const FanControlCard({
    super.key,
    required this.snapshot,
    required this.isBusy,
    required this.onModeChanged,
    required this.onFanToggled,
    required this.onSpeedChanged,
  });

  final TelemetrySnapshot? snapshot;
  final bool isBusy;
  final ValueChanged<FanMode> onModeChanged;
  final ValueChanged<bool> onFanToggled;
  final ValueChanged<int> onSpeedChanged;

  @override
  State<FanControlCard> createState() => _FanControlCardState();
}

class _FanControlCardState extends State<FanControlCard> {
  double? _draggingSpeed;
  double? _pendingSpeed;

  @override
  void didUpdateWidget(covariant FanControlCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final online = widget.snapshot?.deviceOnline ?? false;
    final mode = widget.snapshot?.mode ?? FanMode.auto;
    final manualPossible = online && mode == FanMode.manual;

    if (!manualPossible) {
      _draggingSpeed = null;
      _pendingSpeed = null;
    } else if (!widget.isBusy && oldWidget.isBusy) {
      _pendingSpeed = null;
    } else if (widget.snapshot?.fanSpeed != oldWidget.snapshot?.fanSpeed) {
      _pendingSpeed = null;
      _draggingSpeed = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    final online = snapshot?.deviceOnline ?? false;
    final mode = snapshot?.mode ?? FanMode.auto;
    final fanOn = snapshot?.fanOn ?? false;
    final currentSpeed = snapshot?.fanSpeed ?? 0;
    final manualEnabled = online && mode == FanMode.manual && !widget.isBusy;
    final sliderValue =
        (_draggingSpeed ?? _pendingSpeed ?? currentSpeed.toDouble()).clamp(
          0.0,
          100.0,
        );

    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(
                        fanOn
                            ? Icons.toys_outlined
                            : Icons.mode_fan_off_outlined,
                        color: fanOn ? scheme.primary : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Fan Control',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Chip(
                  label: Text(
                    fanOn ? 'ON · $currentSpeed%' : 'OFF · 0%',
                    style: textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: fanOn
                          ? scheme.onPrimaryContainer
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                  backgroundColor: fanOn
                      ? scheme.primaryContainer
                      : scheme.surfaceContainerHighest,
                  side: BorderSide.none,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<FanMode>(
                segments: const <ButtonSegment<FanMode>>[
                  ButtonSegment<FanMode>(
                    value: FanMode.auto,
                    label: Text('AUTO'),
                    icon: Icon(Icons.auto_mode_outlined),
                  ),
                  ButtonSegment<FanMode>(
                    value: FanMode.manual,
                    label: Text('MANUAL'),
                    icon: Icon(Icons.tune_outlined),
                  ),
                ],
                selected: <FanMode>{mode},
                onSelectionChanged: (!online || widget.isBusy)
                    ? null
                    : (selection) => widget.onModeChanged(selection.first),
              ),
            ),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Fan Power'),
              subtitle: Text(
                mode == FanMode.auto
                    ? 'Locked in AUTO mode'
                    : (fanOn ? 'Running manually' : 'Stopped'),
              ),
              value: fanOn,
              onChanged: manualEnabled ? widget.onFanToggled : null,
            ),
            const Divider(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'PWM Fan Speed',
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${sliderValue.round()}%',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: manualEnabled
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            Slider(
              value: sliderValue,
              min: 0,
              max: 100,
              divisions: 10,
              label: '${sliderValue.round()}%',
              onChanged: manualEnabled
                  ? (val) => setState(() => _draggingSpeed = val)
                  : null,
              onChangeEnd: manualEnabled
                  ? (val) {
                      final clamped = FanPwmPolicy.clampManualSpeed(val.round())
                          .toDouble();
                      setState(() {
                        _draggingSpeed = null;
                        _pendingSpeed = clamped;
                      });
                      widget.onSpeedChanged(val.round());
                    }
                  : null,
            ),
            Text(
              mode == FanMode.auto
                  ? 'AUTO curve: <28°C 0% · 28–30°C 40% · 30–32°C 60% · 32–35°C 80% · ≥35°C 100%'
                  : 'MANUAL mode: non-zero PWM below 40% is raised to 40% to prevent motor stall.',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
