#!/bin/sh
# Builds the APK with Ubuntu's own tools:
#   apt install openjdk-21-jdk-headless aapt apksigner zipalign dalvik-exchange libandroid-23-java
# Usage: KEY=/path/poolmaster.jks KEYPASS_FILE=/path/password.txt ./build.sh 1 1.0
# Keep the key file outside this repository. Raise the first number for every new release.
set -eu
cd "$(dirname "$0")"
CODE=${1:?version number}; NAME=${2:?version name}
JAR=/usr/lib/android-sdk/platforms/android-23/android.jar
rm -rf out; mkdir -p out/gen out/cls
aapt package -f -m -J out/gen -M AndroidManifest.xml -S res -I $JAR
javac -nowarn -source 8 -target 8 -bootclasspath $JAR -d out/cls out/gen/com/harfasoft/poolmaster/R.java src/com/harfasoft/poolmaster/*.java
dalvik-exchange --dex --min-sdk-version=24 --output=out/classes.dex out/cls
aapt package -f -M AndroidManifest.xml -S res -I $JAR -0 arsc --min-sdk-version 24 --target-sdk-version 34 --version-code "$CODE" --version-name "$NAME" -F out/raw.apk
(cd out && aapt add raw.apk classes.dex)
zipalign -f -p 4 out/raw.apk out/aligned.apk
apksigner sign --ks "$KEY" --ks-pass "file:$KEYPASS_FILE" --out "out/PoolMaster-$NAME.apk" out/aligned.apk
