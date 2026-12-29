#!/bin/zsh
# Build a disposable test client using the same SwiftPM objects as the core self-check.
set -euo pipefail
cd "${0:A:h:h}"
# The integration harness consumes the native SwiftPM link file list. Swift
# Build uses a different layout, so select the same backend for both commands.
swift_build=(swift build --build-system native)
"${swift_build[@]}" --product ContinuumSelfTest
bin=$("${swift_build[@]}" --show-bin-path)
if [[ ${1:-} != --render ]]; then
  codesign --force --sign - "$bin/ContinuumSelfTest"
  "$bin/ContinuumSelfTest"
fi
mkdir -p build
work=$(mktemp -d "$PWD/build/checks.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
frameworks="$PWD/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64"
objects="$bin/ContinuumSelfTest.product/Objects.LinkFileList"
# SwiftPM quotes shell-sensitive paths. Decode each entry once and pass it
# as a single argument. A glob can also pick up obsolete incremental objects.
core_objects=()
while IFS= read -r line || [[ -n $line ]]; do
  object=${(Q)line}
  case "${object:h:t}" in
    ContinuumCore.build|CHIDSensors.build) core_objects+=("$object") ;;
  esac
done < "$objects"
(( ${#core_objects[@]} > 0 )) || { echo "Missing core objects in $objects" >&2; exit 1; }
swiftc -target "$(uname -m)-apple-macosx15.0" -swift-version 6 -warnings-as-errors -parse-as-library -I "$bin/Modules" -I "$bin/CHIDSensors.build" \
  -F "$frameworks" -Xlinker -rpath -Xlinker "$frameworks" \
  "${core_objects[@]}" \
  Sources/ContinuumApp/{AppModel,Appearance,HelperChannel,Localization,LoginItemManager,MenuBarStatus,QuitOptions,SessionControls,UpdateController}.swift \
  Sources/ContinuumApp/{ContinuumApp,Diagnostics,EventHistory,EventNotifications,HardwareHistory,HardwareTrends,MetricStrip,StatusItemController}.swift \
  Sources/ContinuumHelper/{HelperRuntime,ProtectionEngine,SessionTimer,SMCFanReader,SystemControl}.swift \
  Tests/Integration/*.swift -o "$work/Checks"
codesign --force --sign - "$work/Checks"
cp -R Resources/{en,zh-Hans}.lproj "$work/"
"$work/Checks" "$@" -AppleLanguages '(zh-Hans)'
if [[ ${1:-} == --render ]]; then
  "$work/Checks" --render "$2/en" -AppleLanguages '(en)' -AppleLocale en_US
fi
