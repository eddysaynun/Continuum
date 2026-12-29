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
swiftc -swift-version 5 -parse-as-library -I "$bin/Modules" -I "$bin/CHIDSensors.build" \
  -F "$frameworks" -Xlinker -rpath -Xlinker "$frameworks" \
  -Xlinker -filelist -Xlinker "$work/core.objects" \
  Sources/ContinuumApp/{AppModel,EventNotifications,HelperChannel,LoginItemManager,UpdateController}.swift \
  Sources/ContinuumHelper/{ProtectionEngine,SessionTimer,SystemControl}.swift \
  Tests/Integration/*.swift -o "$work/Checks"
codesign --force --sign - "$work/Checks"
"$work/Checks" "$@"
