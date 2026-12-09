#!/usr/bin/env bash
# Printed when an iOS build fails: an unresolved xcconfig #include is
# silent, and an empty PODS_ROOT tells "pods missing" apart from "include
# did not resolve". FLAVOR picks the Release-<flavor> configuration.
set -u
echo "================ CocoaPods wiring diagnostics ================"
support="ios/Pods/Target Support Files/Pods-Runner"
echo "--- generated Pods-Runner xcconfigs ---"
ls -1 "$support"/*.xcconfig 2> /dev/null || echo "NONE: pod install produced no xcconfigs"
echo "--- ios/Flutter/Release-$FLAVOR.xcconfig ---"
cat "ios/Flutter/Release-$FLAVOR.xcconfig" 2> /dev/null || echo "MISSING"
echo "--- resolved PODS_ROOT / SRCROOT ---"
xcodebuild -showBuildSettings \
  -workspace ios/Runner.xcworkspace -scheme "$FLAVOR" -configuration "Release-$FLAVOR" 2> /dev/null |
  grep -E "^ *(PODS_ROOT|SRCROOT|PODS_PODFILE_DIR_PATH) " ||
  echo "xcodebuild -showBuildSettings produced nothing"
echo "=============================================================="
