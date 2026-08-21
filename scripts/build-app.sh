#!/bin/zsh
set -euo pipefail

project_dir=${0:A:h:h}
bundle="$project_dir/build/Continuum.app"
bin_dir="$project_dir/.build/release"
iconset="$project_dir/build/AppIcon.iconset"

cd "$project_dir"
swift build -c release
rm -rf "$bundle" "$iconset"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$bundle/Contents/Library/PrivilegedHelperTools" "$iconset"
cp packaging/Info.plist "$bundle/Contents/Info.plist"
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
codesign --force --sign - "$bundle/Contents/Library/PrivilegedHelperTools/com.edward.continuum.helper"
codesign --force --sign - "$bundle"
codesign --verify --deep --strict "$bundle"
codesign -dr - "$bundle" 2>&1 | sed -n 's/^# designated => //p' > "$project_dir/build/client.requirement"
test -s "$project_dir/build/client.requirement"
echo "Built $bundle"
