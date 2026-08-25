#!/bin/zsh
set -euo pipefail

project_dir=${0:A:h:h}
bundle="$project_dir/build/Continuum.app"
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

/usr/bin/pkill -f "^$bundle/Contents/MacOS/Continuum$" 2>/dev/null || true
"$lsregister" -u "$bundle" 2>/dev/null || true
/bin/rm -rf "$bundle"
"$lsregister" -gc 2>/dev/null || true
