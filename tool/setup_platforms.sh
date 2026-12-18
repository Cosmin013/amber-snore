#!/usr/bin/env bash
# Generates the android/ and ios/ folders and adds the microphone permissions.
# Run once from anywhere:  ./tool/setup_platforms.sh
set -euo pipefail
cd "$(dirname "$0")/.."

flutter create --org com.example --project-name snoring_app --platforms android,ios .

# flutter create adds a sample test that refers to a class this app does not have.
if grep -q "MyApp" test/widget_test.dart 2>/dev/null; then rm test/widget_test.dart; fi

# Android: microphone + keep-awake permissions.
MANIFEST=android/app/src/main/AndroidManifest.xml
if ! grep -q RECORD_AUDIO "$MANIFEST"; then
  perl -0pi -e 's#(<manifest[^>]*>)#$1\n    <uses-permission android:name="android.permission.RECORD_AUDIO"/>\n    <uses-permission android:name="android.permission.WAKE_LOCK"/>#' "$MANIFEST"
fi
for f in android/app/build.gradle.kts android/app/build.gradle; do
  [ -f "$f" ] && perl -pi -e 's/minSdk(\s*=?\s*)flutter\.minSdkVersion/minSdk${1}24/' "$f"
done

# iOS: microphone description + keep recording when the screen locks.
PLIST=ios/Runner/Info.plist
if ! grep -q NSMicrophoneUsageDescription "$PLIST"; then
  perl -0pi -e 's#</dict>\s*</plist>\s*$#\t<key>NSMicrophoneUsageDescription</key>\n\t<string>Amber listens through the microphone while you sleep to notice snoring. Recordings stay on your phone and are never uploaded.</string>\n\t<key>UIBackgroundModes</key>\n\t<array>\n\t\t<string>audio</string>\n\t</array>\n</dict>\n</plist>\n#' "$PLIST"
fi

flutter pub get
echo "Done. Connect a phone and run: flutter run"
