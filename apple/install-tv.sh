#!/bin/zsh
# Builds Lumen and installs it on your Apple TV (paired with this Mac in Xcode, Window > Devices and Simulators).
#   LUMEN_TV="Bedroom" ./install-tv.sh      the TV's name; "Living Room" when left out
# Free Apple ID installs stop opening after 7 days: run this again. Your data on the TV stays.
set -e
cd "${0:A:h}"
TV="${LUMEN_TV:-Living Room}"
ID=$(xcrun devicectl list devices 2>/dev/null | grep -F "$TV" | grep -v simulated | grep -oE '[0-9A-F]{8}-[0-9A-F]{16}' | head -1)
[ -z "$ID" ] && { echo "Can't see '$TV'. Is it on, on the same Wi-Fi, and paired?"; exit 1; }
./build.sh
# A Debug build (the only kind allowed to carry your logins), compiled with the optimizer on:
# unoptimized Swift made every remote press on the TV lag.
xcodebuild -workspace Lumen.xcworkspace -scheme LumenTV -destination "id=$ID" -derivedDataPath build/dd \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration -quiet \
  SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule GCC_OPTIMIZATION_LEVEL=s ENABLE_TESTABILITY=NO build
[ -n "$BUILD_ONLY" ] && { echo "Built, not installed."; exit 0; }
xcrun devicectl device install app --device "$ID" build/dd/Build/Products/Debug-appletvos/Lumen.app >/dev/null
xcrun devicectl device process launch --device "$ID" "$(cat .bundle-id 2>/dev/null || echo app.lumen.tv.home)" >/dev/null
echo "Lumen is on $TV."
