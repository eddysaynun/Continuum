#!/bin/zsh
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run through: make install" >&2; exit 1; }
project_dir=${0:A:h:h}
source_bundle="$project_dir/build/Continuum.app"
requirement="$project_dir/build/client.requirement"
daemon_source="$project_dir/packaging/com.edward.continuum.helper.plist"
daemon_target=/Library/LaunchDaemons/com.edward.continuum.helper.plist
helper_target=/Library/PrivilegedHelperTools/com.edward.continuum.helper
state_dir="/Library/Application Support/Continuum"
stage=/Applications/.Continuum.app.new

trap 'rm -rf "$stage"' EXIT

[[ -d $source_bundle && -s $requirement ]] || { echo "Run make build first." >&2; exit 1; }
plutil -lint "$daemon_source" "$source_bundle/Contents/Info.plist" >/dev/null
/bin/launchctl bootout system "$daemon_target" 2>/dev/null || true
/usr/bin/pkill -f '^/Applications/Continuum.app/Contents/MacOS/Continuum$' 2>/dev/null || true
/usr/bin/pkill -f "^$source_bundle/Contents/MacOS/Continuum$" 2>/dev/null || true
/usr/bin/pmset -a disablesleep 0

/bin/rm -rf "$stage"
/usr/bin/ditto "$source_bundle" "$stage"
/usr/sbin/chown -R root:wheel "$stage"
/bin/chmod -R go-w "$stage"
/usr/bin/codesign --verify --deep --strict "$stage"
/bin/rm -rf /Applications/Continuum.app
/bin/mv "$stage" /Applications/Continuum.app
/usr/bin/install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools
/usr/bin/install -o root -g wheel -m 755 "$source_bundle/Contents/Library/PrivilegedHelperTools/com.edward.continuum.helper" "$helper_target"
/usr/bin/install -d -o root -g wheel -m 700 "$state_dir"
/usr/bin/install -o root -g wheel -m 600 "$requirement" "$state_dir/client.requirement"
/usr/bin/install -o root -g wheel -m 644 "$daemon_source" "$daemon_target"
/usr/bin/codesign --verify --deep --strict /Applications/Continuum.app
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$source_bundle" 2>/dev/null || true
/bin/launchctl bootstrap system "$daemon_target"
echo "Installed Continuum. SleepDisabled was restored to 0 before startup."
