# SmartRoom Mobile — Flutter Companion App (N05 Bonus Feature)

Custom-designed **Material 3 Flutter mobile application (Android & iOS)** for the **SmartRoom_IoT** course project, built to fulfill the **N05 bonus feature ("Custom-designed mobile app")** and integrate cleanly with the YoloUNO ESP32-S3 firmware, FastAPI Local Gateway, and CoreIOT Cloud.

> **Main Hardware / Firmware / Gateway Repository:** [PhamMinhTriet005/SmartRoom_IoT](https://github.com/PhamMinhTriet005/SmartRoom_IoT)

---

## 1. Feature Mapping to SmartRoom_IoT

| SmartRoom_IoT Scope | Mobile App Implementation |
| --- | --- |
| **T04 — On-device TinyML (+5m Forecast)** | Displays live `pred_temperature_5m` & `pred_humidity_5m` KPIs on Dashboard and overlays dashed TinyML forecast series against actual sensor curves in **Charts** (`15m` / `1h`). |
| **T07 / T08 / T10 — Local Gateway LAN** | Connects directly to `gateway/gateway.py` (`GET /api/status`, `POST /api/mode`, `POST /api/fan`, `POST /api/fan-speed`) over LAN HTTP with matching AUTO curve & MANUAL `40%` motor-stall protection. |
| **T11 — CoreIOT Dashboard & RPC** | Authenticates via `POST /api/auth/login` (with automatic JWT refresh / re-login on `401`), polls timeseries telemetry, and dispatches one-way RPCs (`setMode`, `setFan`, `setFanSpeed`). |
| **T12 / T13 — RuleChain & Alerts** | Fetches CoreIOT alarms (`GET /api/alarm/DEVICE/{deviceId}`), supports alarm acknowledgment (`POST /api/alarm/{alarmId}/ack`), shows a global high-temp (`>30 °C`) banner, **Alerts** tab badge count, and OS local push notifications. |
| **T14 — Dual-Option OTA Visibility** | Displays live `firmware_version` (or `current_fw_version`) and `ota_state` (or `fw_state`) status badges directly on the Dashboard. |

---

## 2. System Architecture

```mermaid
flowchart LR
  App["SmartRoom Mobile App\n(Flutter · Material 3)"]
  Mock["Mock Demo Mode\n(TinyML + PWM + Alarm Sim)"]
  Gateway["Local Gateway LAN\n(FastAPI :8000 · T08/T10)"]
  Cloud["CoreIOT Cloud\n(app.coreiot.io · T11–T13)"]
  Board["YoloUNO ESP32-S3\n(DHT20 · LCD · PWM Fan · T04/T07/T14)"]

  App -->|"Built-in Simulator"| Mock
  App <-->|"HTTP LAN (/api/status, /api/mode, /api/fan, /api/fan-speed)"| Gateway
  App <-->|"HTTPS REST + JWT + One-way RPC + Alarms"| Cloud
  Gateway <-->|"HTTP LAN (/api/*)"| Board
  Gateway <-->|"MQTT Telemetry & RPC"| Cloud
```

---

## 3. Screens & Navigation

The app uses a clean Material 3 light/dark **NavigationBar** with 4 screens:

1. **Dashboard:** Live cards for Temperature, Humidity, TinyML +5m Predicted Temperature, and TinyML +5m Predicted Humidity; status badges (Connection Mode, Device Online/Offline, CoreIOT status, Firmware Version & OTA state); interactive `AUTO` / `MANUAL` segmented control, Fan ON/OFF switch, and `0–100%` PWM speed slider (locked in `AUTO` mode, clamping non-zero manual values below `40%` up to `40%` to match firmware motor-stall protection).
2. **Charts:** Interactive `fl_chart` line graphs comparing Actual vs. TinyML `+5m` predicted Temperature and Humidity with `15m` and `1h` time windows and a `30 °C` alert threshold reference line.
3. **Alerts:** High Temperature (`>30 °C`) alarm history with severity, timestamp, status (`Active`, `Acknowledged`, `Cleared`), one-tap **Acknowledge**, an in-app **Alerts** tab badge, a persistent top warning banner, and local OS push notifications (`flutter_local_notifications`).
4. **Settings:** Switch between **Mock Demo Mode**, **Local Gateway LAN**, and **CoreIOT Cloud**; configure CoreIOT host/Device ID/username/password (stored encrypted via `flutter_secure_storage`, never hardcoded), Local Gateway URL, polling interval (`3s`–`60s`), theme (`System` / `Light` / `Dark`), notification toggle, and **Test Connection** diagnostics.

---

## 4. Prerequisites

- **Flutter SDK** (`>= 3.47.0`, verified on Flutter `3.50.2` / Dart `3.14.2`)
- **Android Studio / Android SDK** (with Emulator or physical Android device; `compileSdk = 37`) or **Xcode** (for iOS builds)
- *(Optional for hardware testing)* Running `SmartRoom_IoT` YoloUNO board + Python Local Gateway (`gateway/gateway.py`) and/or a CoreIOT Cloud account.

---

## 5. Running the App

### Install dependencies

```powershell
flutter pub get
```

### A. Mock Demo Mode (No Hardware Required — Default on Fresh Install)

Fresh installs start in **Mock Demo Mode** so you can verify every feature immediately on an Android Emulator or phone:

```powershell
flutter run
```

- Live Temperature, Humidity, TinyML `+5m` predictions, and 1 hour of pre-seeded chart history appear automatically.
- Use the **Mock Demo Simulator** card on the **Dashboard** (or the button on **Alerts**) to tap **Simulate >30 °C Spike** — this ramps AUTO PWM speed, displays the global warning banner, updates the **Alerts** tab badge, and triggers a local notification.
- Switch to `MANUAL` to test Fan ON/OFF and PWM slider clamping (`1–39%` automatically raised to `40%`).

### B. Local Gateway LAN Mode

1. On the PC running the `SmartRoom_IoT` gateway (`D:\Project\SmartRoom_IoT\gateway`), expose FastAPI on all LAN interfaces (`0.0.0.0`) instead of `127.0.0.1`:
   ```powershell
   .\.venv\Scripts\python.exe -m uvicorn gateway:app --host 0.0.0.0 --port 8000
   ```
   *(Or `uvicorn gateway:app --host 0.0.0.0 --port 8000` inside an activated `.venv`.)*
2. Allow inbound TCP port `8000` in Windows Defender Firewall on Private networks so your phone can reach the PC over Wi-Fi.
3. In the mobile app's **Settings** tab:
   - Select **Local Gateway LAN**.
   - Enter your PC's LAN URL, e.g. `http://<PC_LAN_IP>:8000` *(on an Android Emulator running on the same PC, use `http://10.0.2.2:8000`)*.
   - Tap **Test Connection** to verify `Gateway reachable` + `YoloUNO: ONLINE`, then tap **Save Settings**.

### C. CoreIOT Cloud Mode (Remote Control Over Any Network)

1. Log in to [app.coreiot.io](https://app.coreiot.io), open **Devices**, click your SmartRoom device, and copy its **Device ID** (UUID).
2. In the mobile app's **Settings** tab:
   - Select **CoreIOT Cloud**.
   - Keep Base URL as `https://app.coreiot.io` (or your custom CoreIOT instance).
   - Enter **Device ID**, **CoreIOT Username / Email**, and **CoreIOT Password**.
   - Tap **Test Connection** to verify JWT authentication and telemetry retrieval, then tap **Save Settings**.

> Credentials and JWTs are persisted on-device via `flutter_secure_storage` and are never committed or hardcoded in source files.

---

## 6. Verification & Building an Android Release APK

### Static analysis & automated tests

```powershell
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

### Build Android APK (Release)

```powershell
flutter build apk --release
```

The generated APK is written to:

```text
build/app/outputs/flutter-apk/app-release.apk
```

*(Note: `build/` and `*.apk` files are excluded in `.gitignore`.)*
