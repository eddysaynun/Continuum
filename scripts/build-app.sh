#!/bin/zsh
set -euo pipefail

project_dir=${0:A:h:h}
swift_build=(swift build --build-system native -c release)
if [[ ${1:-} == --arm64 ]]; then
  swift_build+=(--arch arm64)
  shift
fi
output_dir=${1:-"$project_dir/build"}
bundle="$output_dir/Continuum.app"
iconset="$output_dir/AppIcon.iconset"

cd "$project_dir"
"${swift_build[@]}"
bin_dir=$("${swift_build[@]}" --show-bin-path)
if (( $# == 0 )); then
  rm -rf "$bundle" "$iconset"
else
  # Packaging provides a fresh staging directory. Never remove a caller's app.
  mkdir "$bundle" "$iconset"
fi
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$bundle/Contents/Library/PrivilegedHelperTools" "$iconset"
cp packaging/Info.plist "$bundle/Contents/Info.plist"
cp LICENSE THIRD_PARTY_NOTICES.md "$bundle/Contents/Resources/"
cp -R Resources/{en,zh-Hans}.lproj "$bundle/Contents/Resources/"
plutil -lint "$bundle/Contents/Resources/"{en,zh-Hans}.lproj/Localizable.strings >/dev/null
cp .build/artifacts/sparkle/Sparkle/LICENSE "$bundle/Contents/Resources/Sparkle-LICENSE.txt"
framework="$bundle/Contents/Frameworks/Sparkle.framework"
mkdir -p "${framework:h}"
ditto "$bin_dir/Sparkle.framework" "$framework"
cp "$bin_dir/Continuum" "$bundle/Contents/MacOS/Continuum"
cp "$bin_dir/ContinuumHelper" "$bundle/Contents/Library/PrivilegedHelperTools/com.edward.continuum.helper"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" Assets/AppIcon.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" Assets/AppIcon.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$bundle/Contents/Resources/AppIcon.icns"
chmod 755 "$bundle/Contents/MacOS/Continuum" "$bundle/Contents/Library/PrivilegedHelperTools/com.edward.continuum.helper"
plutil -lint "$bundle/Contents/Info.plist" >/dev/null
sign_args=(--force --sign "${APP_SIGN_IDENTITY:--}")
if [[ -n ${APP_SIGN_IDENTITY:-} ]]; then
  sign_args+=(--options runtime --timestamp)
fi
# Sign from the inside out, including Sparkle's installer and XPC services.
for tool in "$framework"/Versions/B/{Autoupdate,Updater.app,XPCServices/*.xpc}; do
  codesign "${sign_args[@]}" "$tool"
done
codesign "${sign_args[@]}" "$framework"
codesign "${sign_args[@]}" "$bundle/Contents/Library/PrivilegedHelperTools/com.edward.continuum.helper"
codesign "${sign_args[@]}" "$bundle"
codesign --verify --deep --strict "$bundle"
codesign -dr - "$bundle" 2>&1 | sed -E -n 's/^(# )?designated => //p' > "$output_dir/client.requirement"
test -s "$output_dir/client.requirement"
codesign --verify -R="$(cat "$output_dir/client.requirement")" "$bundle"
echo "Built $bundle"
