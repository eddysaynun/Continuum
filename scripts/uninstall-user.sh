#!/bin/zsh
set -euo pipefail

project_dir=${0:A:h:h}
agent="$HOME/Library/LaunchAgents/com.edward.continuum.agent.plist"
development_bundle="$project_dir/build/Continuum.app"
installed_bundle=/Applications/Continuum.app
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

/bin/launchctl bootout "gui/$(id -u)" "$agent" 2>/dev/null || true
/usr/bin/pkill -f "^$development_bundle/Contents/MacOS/Continuum$" 2>/dev/null || true
"$lsregister" -u "$development_bundle" 2>/dev/null || true
"$lsregister" -u "$installed_bundle" 2>/dev/null || true
/bin/rm -rf "$development_bundle"
"$lsregister" -gc 2>/dev/null || true
rm -f "$agent"
