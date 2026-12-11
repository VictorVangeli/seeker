#!/bin/sh
# Снимок макета HUD: sh concept/hud/shot.sh → concept/hud/hud.png
D=$(cd "$(dirname "$0")" && pwd)
"${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}" --headless=new --disable-gpu --hide-scrollbars --allow-file-access-from-files --window-size=1512,870 --screenshot="$D/hud.png" "file://$D/hud.html" 2>/dev/null
echo "$D/hud.png"
