#!/bin/zsh
# Build a disposable test client using the same SwiftPM objects as the core self-check.
set -euo pipefail
cd "${0:A:h:h}"
bin=$(swift build --show-bin-path)
mkdir -p build
work=$(mktemp -d "$PWD/build/checks.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
frameworks="$PWD/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64"
objects="$bin/ContinuumSelfTest.product/Objects.LinkFileList"
grep -E '/(ContinuumCore|CHIDSensors)\.build/' "$objects" > "$work/core.objects"
swiftc -target "$(uname -m)-apple-macosx15.0" -swift-version 6 -warnings-as-errors -parse-as-library -I "$bin/Modules" -I "$bin/CHIDSensors.build" \
  -F "$frameworks" -Xlinker -rpath -Xlinker "$frameworks" \
  -Xlinker -filelist -Xlinker "$work/core.objects" \
  Sources/ContinuumApp/{AppModel,HelperChannel,LoginItemManager,MenuBarStatus,QuitOptions,SessionControls,UpdateController}.swift \
  Sources/ContinuumApp/{ContinuumApp,Diagnostics,EventHistory,EventNotifications,HardwareHistory,HardwareTrends,MetricStrip}.swift \
  Sources/ContinuumHelper/{HelperRuntime,ProtectionEngine,SessionTimer,SMCFanReader,SystemControl}.swift \
  Tests/Integration/*.swift -o "$work/Checks"
codesign --force --sign - "$work/Checks"
"$work/Checks" "$@"
