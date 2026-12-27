import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/services.dart';
import '../state/smart_room_controller.dart';
import '../theme/app_theme.dart';

/// Interactive line charts comparing actual vs. TinyML +5m forecasts.
class ChartsScreen extends StatelessWidget {
  const ChartsScreen({super.key, required this.controller});

  final SmartRoomController controller;

  @override
  Widget build(BuildContext context) {
    final points = controller.filteredHistory;

    return RefreshIndicator(
      onRefresh: controller.refreshNow,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Telemetry Trends',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              SegmentedButton<ChartTimeWindow>(
                segments: const <ButtonSegment<ChartTimeWindow>>[
                  ButtonSegment<ChartTimeWindow>(
                    value: ChartTimeWindow.last15Minutes,
                    label: Text('15m'),
                  ),
                  ButtonSegment<ChartTimeWindow>(
                    value: ChartTimeWindow.last1Hour,
                    label: Text('1h'),
                  ),
                ],
                selected: <ChartTimeWindow>{controller.selectedWindow},
                onSelectionChanged: (selection) {
                  controller.setChartWindow(selection.first);
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (points.isEmpty)
            _EmptyChartsCard(isLoading: controller.isLoading)
          else ...[
            _TelemetryLineChartCard(
              title: 'Temperature (°C)',
              unit: '°C',
              points: points,
              actualSelector: (p) => p.temperature,
              predictedSelector: (p) => p.predTemperature5m,
              actualColor: AppTheme.temperatureColor,
              predictedColor: AppTheme.predictedTempColor,
              thresholdValue: LocalAlarmTracker.highTempTriggerC,
              thresholdLabel: '30 °C Alert Threshold',
            ),
            const SizedBox(height: 14),
            _TelemetryLineChartCard(
              title: 'Humidity (%)',
              unit: '%',
              points: points,
              actualSelector: (p) => p.humidity,
              predictedSelector: (p) => p.predHumidity5m,
              actualColor: AppTheme.humidityColor,
              predictedColor: AppTheme.predictedHumidityColor,
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _EmptyChartsCard extends StatelessWidget {
  const _EmptyChartsCard({required this.isLoading});

  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
        child: Column(
          children: [
            Icon(
              Icons.show_chart_rounded,
              size: 42,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              isLoading
                  ? 'Loading telemetry history...'
                  : 'No telemetry samples in this window yet.',
              style: Theme.of(context).textTheme.titleSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Samples appear automatically as polling runs or historical CoreIOT data is fetched.',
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

class _TelemetryLineChartCard extends StatelessWidget {
  const _TelemetryLineChartCard({
    required this.title,
    required this.unit,
    required this.points,
    required this.actualSelector,
    required this.predictedSelector,
    required this.actualColor,
    required this.predictedColor,
    this.thresholdValue,
    this.thresholdLabel,
  });

  final String title;
  final String unit;
  final List<TelemetryPoint> points;
  final double? Function(TelemetryPoint) actualSelector;
  final double? Function(TelemetryPoint) predictedSelector;
  final Color actualColor;
  final Color predictedColor;
  final double? thresholdValue;
  final String? thresholdLabel;

  @override
  Widget build(BuildContext context) {
    final baseMs = points.first.timestamp.millisecondsSinceEpoch;
    final actualSpots = <FlSpot>[];
    final predictedSpots = <FlSpot>[];

    for (final p in points) {
      final minutesFromStart =
          (p.timestamp.millisecondsSinceEpoch - baseMs) / 60000.0;
      if (!minutesFromStart.isFinite) continue;
      final actual = actualSelector(p);
      if (actual != null && actual.isFinite) {
        actualSpots.add(FlSpot(minutesFromStart, actual));
      }
      final pred = predictedSelector(p);
      if (pred != null && pred.isFinite) {
        predictedSpots.add(FlSpot(minutesFromStart, pred));
      }
    }

    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (actualSpots.isEmpty && predictedSpots.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Waiting for valid readings...',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final allY = <double>[
      for (final s in actualSpots) s.y,
      for (final s in predictedSpots) s.y,
      if (thresholdValue != null && thresholdValue!.isFinite) thresholdValue!,
    ];

    final minY = (allY.reduce(math.min) - 2.0).floorToDouble();
    var maxY = (allY.reduce(math.max) + 2.0).ceilToDouble();
    if (maxY <= minY) {
      maxY = minY + 4.0;
    }
    final yInterval = math.max(1.0, ((maxY - minY) / 4).ceilToDouble());

    final spanMinutes =
        (points.last.timestamp.millisecondsSinceEpoch - baseMs) / 60000.0;
    final hasSpan = spanMinutes.isFinite && spanMinutes > 0.05;
    final minX = hasSpan ? 0.0 : -0.5;
    final maxX = hasSpan ? spanMinutes : 0.5;
    final xInterval = hasSpan ? math.max(0.5, spanMinutes / 3) : 1.0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                _LegendItem(color: actualColor, label: 'Actual'),
                _LegendItem(
                  color: predictedColor,
                  label: 'TinyML +5m',
                  dashed: true,
                ),
                if (thresholdLabel != null)
                  _LegendItem(
                    color: scheme.error,
                    label: thresholdLabel!,
                    dashed: true,
                  ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 210,
              child: LineChart(
                LineChartData(
                  minX: minX,
                  maxX: maxX,
                  minY: minY,
                  maxY: maxY,
                  clipData: const FlClipData.all(),
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: yInterval,
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: scheme.outlineVariant.withValues(alpha: 0.45),
                      strokeWidth: 1,
                    ),
                  ),
                  borderData: FlBorderData(
                    show: true,
                    border: Border(
                      left: BorderSide(color: scheme.outlineVariant),
                      bottom: BorderSide(color: scheme.outlineVariant),
                    ),
                  ),
                  extraLinesData:
                      thresholdValue == null || !thresholdValue!.isFinite
                      ? const ExtraLinesData()
                      : ExtraLinesData(
                          horizontalLines: <HorizontalLine>[
                            HorizontalLine(
                              y: thresholdValue!,
                              color: scheme.error.withValues(alpha: 0.75),
                              strokeWidth: 1.5,
                              dashArray: <int>[6, 4],
                            ),
                          ],
                        ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 42,
                        interval: yInterval,
                        maxIncluded: false,
                        getTitlesWidget: (value, meta) => SideTitleWidget(
                          meta: meta,
                          fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                          child: Text(
                            value.toStringAsFixed(0),
                            style: textTheme.labelSmall,
                          ),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        interval: xInterval,
                        maxIncluded: false,
                        getTitlesWidget: (value, meta) {
                          final ts = DateTime.fromMillisecondsSinceEpoch(
                            baseMs + (hasSpan ? (value * 60000).round() : 0),
                          ).toLocal();
                          return SideTitleWidget(
                            meta: meta,
                            fitInside: SideTitleFitInsideData.fromTitleMeta(
                              meta,
                            ),
                            child: Text(
                              DateFormat('HH:mm').format(ts),
                              style: textTheme.labelSmall,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      getTooltipColor: (_) => scheme.inverseSurface,
                      getTooltipItems: (touchedSpots) {
                        return touchedSpots
                            .map((spot) {
                              final isPred = spot.bar.color == predictedColor;
                              return LineTooltipItem(
                                '${isPred ? 'Pred' : 'Actual'}: ${spot.y.toStringAsFixed(1)} $unit',
                                TextStyle(
                                  color: scheme.onInverseSurface,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              );
                            })
                            .toList(growable: false);
                      },
                    ),
                  ),
                  lineBarsData: <LineChartBarData>[
                    LineChartBarData(
                      spots: actualSpots,
                      isCurved: true,
                      preventCurveOverShooting: true,
                      color: actualColor,
                      barWidth: 2.5,
                      dotData: FlDotData(show: actualSpots.length == 1),
                      belowBarData: BarAreaData(
                        show: true,
                        color: actualColor.withValues(alpha: 0.12),
                      ),
                    ),
                    if (predictedSpots.isNotEmpty)
                      LineChartBarData(
                        spots: predictedSpots,
                        isCurved: true,
                        preventCurveOverShooting: true,
                        color: predictedColor,
                        barWidth: 2.2,
                        dashArray: <int>[6, 4],
                        dotData: FlDotData(show: predictedSpots.length == 1),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.label,
    this.dashed = false,
  });

  final Color color;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 3,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            dashed ? '$label (dashed)' : label,
            style: Theme.of(context).textTheme.labelSmall,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
