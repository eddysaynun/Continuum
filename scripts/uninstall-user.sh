#!/bin/zsh
set -euo pipefail

agent="$HOME/Library/LaunchAgents/com.edward.continuum.agent.plist"
/bin/launchctl bootout "gui/$(id -u)" "$agent" 2>/dev/null || true
rm -f "$agent"
