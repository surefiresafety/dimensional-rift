#!/usr/bin/env bash
# Builds the Android app without Android Studio or Gradle.
#   ANDROID_BT       the build-tools folder (has aapt2, d8, zipalign, apksigner)
#   ANDROID_JAR      platforms/android-35/android.jar
#   RIFT_KEYSTORE    the signing key (.p12), and RIFT_KEYPASS its password. Keep both safe and out of git:
#                    a tablet only accepts an update signed with the same key.
#   VERSION          a whole number, one higher for each new release
set -euo pipefail
cd "$(dirname "$0")"; : "${ANDROID_BT:?}" "${ANDROID_JAR:?}" "${RIFT_KEYSTORE:?}" "${RIFT_KEYPASS:?}"; VERSION="${VERSION:-1}"; B=build
rm -rf "$B"; mkdir -p "$B/assets/fonts" "$B/classes" "$B/dex"
node page.mjs "$B/assets"
"$ANDROID_BT/aapt2" compile --dir res -o "$B/res.zip"
"$ANDROID_BT/aapt2" link -o "$B/base.apk" -I "$ANDROID_JAR" --manifest AndroidManifest.xml -A "$B/assets" --min-sdk-version 26 --target-sdk-version 35 --version-code "$VERSION" --version-name "1.$VERSION" "$B/res.zip"
javac -nowarn --release 11 -cp "$ANDROID_JAR" -d "$B/classes" $(find src -name '*.java')
"$ANDROID_BT/d8" --release --min-api 26 --lib "$ANDROID_JAR" --output "$B/dex" $(find "$B/classes" -name '*.class')
(cd "$B/dex" && zip -q ../base.apk classes.dex)
"$ANDROID_BT/zipalign" -f -p 4 "$B/base.apk" "$B/aligned.apk"
"$ANDROID_BT/apksigner" sign --ks "$RIFT_KEYSTORE" --ks-pass env:RIFT_KEYPASS --out "$B/DimensionalRift.apk" "$B/aligned.apk"
"$ANDROID_BT/apksigner" verify "$B/DimensionalRift.apk"; echo "Built android/$B/DimensionalRift.apk"
