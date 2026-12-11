#!/bin/sh
# Перезапекание ассетов для Godot: фон карты и спрайты из concept/genart/topdown.html (?bake=1).
# Headless Chrome рендерит страницу, она кладёт PNG как dataURL в <pre id="bake">; python пишет файлы в assets/.
# Запуск из корня репозитория: sh concept/genart/bake.sh [hash]
# Пул карт: 1) кандидаты BAKE=maps ONLY=layouts TO=99 sh concept/genart/bake.sh → assets/maps/candidates.json
#           2) отбор по балансу godot --headless --path . -s tests/pick_maps.gd → печатает PICK=…
#           3) фоны BAKE=maps PICK=… sh concept/genart/bake.sh → assets/maps/map_N_*.webp и layouts.json
set -e
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
PROFILE=$(mktemp -d)
URL="file://$ROOT/concept/genart/topdown.html?bake=${BAKE:-1}&from=${FROM:-0}&to=${TO:-29}${PICK:+&pick=$PICK}${ONLY:+&only=$ONLY}${1:+&hash=$1}"
"$CHROME" --headless=new --disable-gpu --no-first-run --user-data-dir="$PROFILE" --virtual-time-budget=1200000 --dump-dom "$URL" > "$PROFILE/dom.html" 2>/dev/null
mkdir -p "$ROOT/assets"
python3 - "$PROFILE/dom.html" "$ROOT/assets" <<'PY'
import sys, re, json, base64, html, os
dom = open(sys.argv[1], encoding='utf-8').read()
i = dom.rfind('<pre id="bake">')  # последний: первое упоминание — в комментарии скрипта
if i < 0 or '</pre>' not in dom[i:]: sys.exit('bake: <pre id="bake"> не найден — страница не дорисовала')
body = dom[i + len('<pre id="bake">'):dom.index('</pre>', i)]
for name, url in json.loads(html.unescape(body)).items():
    ext = {'image/webp': '.webp', 'application/json': '.json'}.get(url[5:url.index(';')], '.png')
    path = os.path.join(sys.argv[2], name + ext)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, 'wb').write(base64.b64decode(url.split(',', 1)[1]))
    print(path)
PY
rm -rf "$PROFILE"
