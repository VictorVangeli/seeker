#!/bin/sh
# Снимок кадра в фоне: окно Godot не забирает фокус (open -g), ждём, пока файл появится.
# shot.sh <файл.png> <аргументы игры: seed N as S skip N size WxH ...>
out="$1"; shift
rm -f "$out"
open -g -n -W -a /Applications/Godot.app --args --path "$(cd "$(dirname "$0")/.." && pwd)" -- shot "$out" "$@"
test -f "$out"
