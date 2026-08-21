#!/bin/zsh
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run through: make uninstall" >&2; exit 1; }
daemon=/Library/LaunchDaemons/com.edward.continuum.helper.plist

/bin/launchctl bootout system "$daemon" 2>/dev/null || true
/usr/bin/pkill -f '^/Applications/Continuum.app/Contents/MacOS/Continuum$' 2>/dev/null || true
/usr/bin/pmset -a disablesleep 0
rm -f /Library/PrivilegedHelperTools/com.edward.continuum.helper "$daemon"
rm -rf "/Library/Application Support/Continuum" /Applications/Continuum.app
echo "Removed Continuum and restored SleepDisabled to 0."
