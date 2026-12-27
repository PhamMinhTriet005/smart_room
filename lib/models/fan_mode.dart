/// Fan operating mode matching YoloUNO firmware and Gateway API strings.
enum FanMode {
  auto(apiValue: 'auto', label: 'AUTO'),
  manual(apiValue: 'manual', label: 'MANUAL');

  const FanMode({required this.apiValue, required this.label});

  final String apiValue;
  final String label;

  static FanMode fromApi(String? value) {
    final normalized = value?.trim().toLowerCase();
    if (normalized == manual.apiValue) {
      return FanMode.manual;
    }
    return FanMode.auto;
  }
}

/// Pure PWM and hysteresis policy matching `src/main.cpp` in SmartRoom_IoT.
class FanPwmPolicy {
  const FanPwmPolicy._();

  static const int minRunningPercent = 40;
  static const int defaultManualSpeed = 60;
  static const double autoHysteresisC = 0.25;
  static const List<double> autoBoundariesC = <double>[28.0, 30.0, 32.0, 35.0];
  static const List<int> autoSpeedSteps = <int>[0, 40, 60, 80, 100];

  /// Clamps manual PWM to [0, 100] and raises non-zero values below 40% to 40%
  /// to match firmware motor-stall protection.
  static int clampManualSpeed(int requested) {
    final bounded = requested.clamp(0, 100);
    if (bounded == 0) {
      return 0;
    }
    return bounded < minRunningPercent ? minRunningPercent : bounded;
  }

  /// Computes the initial AUTO speed step (0..4) without prior hysteresis state.
  /// Returns step 0 (safe OFF) for non-finite temperatures.
  static int initialAutoStep(double temperature) {
    if (!temperature.isFinite) {
      return 0;
    }
    for (var i = 0; i < autoBoundariesC.length; i++) {
      if (temperature < autoBoundariesC[i]) {
        return i;
      }
    }
    return autoSpeedSteps.length - 1;
  }

  /// Applies +/-0.25 C adjacent-step hysteresis identical to `applyAutoFan()`.
  static int nextAutoStep({
    required int currentStep,
    required double temperature,
  }) {
    var step = currentStep.clamp(0, autoSpeedSteps.length - 1);
    if (!temperature.isFinite) {
      return step;
    }
    while (step < autoBoundariesC.length &&
        temperature >= autoBoundariesC[step] + autoHysteresisC) {
      step++;
    }
    while (step > 0 &&
        temperature < autoBoundariesC[step - 1] - autoHysteresisC) {
      step--;
    }
    return step;
  }

  static int speedForStep(int step) {
    final safeStep = step.clamp(0, autoSpeedSteps.length - 1);
    return autoSpeedSteps[safeStep];
  }
}
