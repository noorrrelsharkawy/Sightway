# Sightway 1.2.0 for Android

Sightway connects to the ESP32 stick and, optionally, a network-enabled ESP32 camera. This is a supervised evaluation build. Test it while stationary with a companion. Do not rely on the app for safe travel or emergency delivery. Missing alerts or detections do not mean the path is clear.

The interface and voice prompts use English. Android permission dialogs, file pickers and Bluetooth pairing follow the system language.

## Install

Install one APK. The universal package supports ARM64, ARM32 and x86_64 on Android 7 or newer. The smaller ARM64 package requires a device with 64-bit ARM app support. Both use the package name `org.sightway.companion`. Install over the signed Sightway 1.1.0 build to keep preferences. Disconnect the stick from any other app first.

## Everyday use

- On the home screen, open **Pairing instructions** next to **Bluetooth Status**. For first pairing, open the stick's serial monitor privately at 115200 baud. Send `PAIR` with a line ending. Within 60 seconds tap **Connect Blind Stick**, allow Nearby devices, choose your stick and enter its six-digit code in Android. On Android 11 and earlier enable location services and grant location permission for scanning. If needed, repeat with a new pairing window. Keep the code private.
- The home screen displays distance, water and SOS status from recent stick data. Reconnect if the link drops. **Settings → Forget Stick** removes the saved address from Sightway. Android retains the system pairing.
- Tap **Start Assistance** to enable alerts and start a configured camera. Use **Stop Stream** for stick-only use. Keep the app in the foreground and the screen on. Speech and streaming pause in the background. In **Settings**, adjust voice and speech speed. Install an offline English (US) voice in Android if needed.
- **SOS** and **Emergency** both open the emergency status screen. The physical button on the stick initiates SOS. Firmware controls recipients and networking. An accepted request does not confirm delivery. **Get Current Location** gets the phone location on demand. **Copy Map Link** is for manual sharing. It does not send a message or change stick coordinates.

## Camera Detection

Use the network-enabled firmware from the [hardware guide](https://github.com/noorrrelsharkawy/Sightway/tree/e2b24d3c62260debaa93810714115f9adddc4b53/firmware/esp32-hardware). The default local camera check has no network stream.

1. Reserve a private IPv4 address for the camera before issuing its certificate. Connect the phone to the same private Wi-Fi.
2. Transfer only `ca.pem` and `request.header` from your camera's private configuration folder by cable. Keep the authorization file confidential. Do not share private keys, `Camera.local.h` or the authorization file in chat or source control.
3. Open **Camera Detection**. Enter the private IPv4 address alone, choose both files and tap **Save & Open Stream**. The app connects to `https://<address>:8443/stream` with certificate and address verification. It stores the configuration using Android Keystore protection. Remove temporary transfer copies after import.
4. Check left and right with known objects. Stop the stream and confirm that the last frame and live results clear. Reopen after reconnecting Wi-Fi. Check the address and certificate if the connection fails. Detection runs locally. It cannot measure depth or reliably detect steps or holes.

## Diagnostics

Stop assistance and close the live stream. Open **Settings → Diagnostics**.

- Use **Test Voice** to check speech with the selected speed and English voice. This requires Voice Assistance to be enabled.
- Use **Test YOLO on bus.jpg**. A passing check detects a person and a bus in the bundled image. **Read Result** speaks the sample. Results clear when leaving Diagnostics. A passing sample says nothing about the live stream.
- Inspect read-only stick data. Check the stick's own alerts independently. Try a fixed target at 120, 70 and 30 cm. Check loss of echo and disconnection. A held proximity warning may remain while the board reports it. Follow sensor specifications for dry, wet and dry-again checks, keeping electronics dry. Calibrate on the actual hardware.
- Test SOS only in local mode with networking disabled or with consenting test recipients. Check the request number and status. Verify all alerts on the intended phone with the physical hardware, including with TalkBack enabled.

## Build and verify

Android-only source based on [Sightway](https://github.com/noorrrelsharkawy/Sightway/tree/4e9e3d8e048cdbf47341eac8b903d2dd8406efd5/Sightway-main) and the [ESP32 BLE protocol](https://github.com/noorrrelsharkawy/Sightway/blob/e2b24d3c62260debaa93810714115f9adddc4b53/firmware/esp32-hardware/BLE.md). Use Flutter 3.50.1 at `ae9b586f34a8443573f82ef57c3bf914a908cbf7`, Dart 3.14, Android SDK 35 and 36, NDK 28.2.13676358 and a JDK compatible with Gradle 9.5.0.

```sh
flutter pub get --enforce-lockfile
flutter analyze
flutter test -j 1
flutter build apk --debug
```

For a signed release set `SIGHTWAY_KEYSTORE` and `SIGHTWAY_PASSWORD` with a private keystore using the alias `sightway`. Run `flutter build apk --release`. Add `--target-platform android-arm64` for the smaller package. Updating an existing installation requires its original signing key. Signing credentials and camera credentials are excluded from this archive.

For additional protocol tests, set `HARDWARE` to the firmware's `esp32-hardware` directory. The TLS fixture needs Python and cryptography. The image check needs OpenCV, NumPy and ONNX Runtime.

```sh
c++ -std=c++17 -I"$HARDWARE/tests" tool/packets.cpp -o /tmp/sightway-packets
/tmp/sightway-packets | diff - test/fixtures/esp32.csv
python3 -B tool/tls_fixture.py "$HARDWARE"
python3 -B tool/model_check.py
```

The model and sample image come from the original project. Check redistribution rights for the model and dependencies before a public release.
