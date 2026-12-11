# Gates: ядро правил Seeker (Godot 4)

OWNS: core/**, tests/**, game/**, project.godot, GATES.md

Scope: чистая логика партии без графики — сетка, одновременные фазы по ролям, круг-индикатор, следы, ловушки, туман войны, бой d20 с преимуществом/помехой — с проверками, запускаемыми в Godot без окна.

- [x] G1: установлен Godot 4.7
  CHECK: godot --version
  EXPECT: /^4\.7\.\d+\.stable/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=b76da437886e4b34cb26d10c6a5d0a49d1277ca6a13ac16a815cd3afe7ee950f; exit=0; EXPECT=matched; output-sha256=edff16c1721dd4ae989cadf29a01f574ae8d51b118221f664725bd6980bbba5d; output-bytes=32; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G2: сетка — границы, стены, манхэттен, достижимость и путь в обход стен
  CHECK: godot --headless --path . -s tests/run_tests.gd -- grid
  EXPECT: /^PASS grid \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=cdb63cd427a14c00fa5e0ec74e25cedeb68979c46a1633610f166fe29bd11534; exit=0; EXPECT=matched; output-sha256=e6b4cbe6afc98f1feb347b47b4a36fdc1f2bcb1d9bc193a8dedac57e6a51ecce; output-bytes=85; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G3: фазы — прятуны, затем искатели; одновременное разыгрывание; чужая фаза отклоняется; конец партии
  CHECK: godot --headless --path . -s tests/run_tests.gd -- phases
  EXPECT: /^PASS phases \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=feeebca306f227f4f74ea1b5982fae53f8d06dba6e8e19e5527b1176402f204f; exit=0; EXPECT=matched; output-sha256=0dbf4b98e4805a91e9482e2e2a56f93a4d9e4be1b9f7efb8c2eb4dd0444a7eec; output-bytes=88; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G4: информация — ступени круга, следы и их старение, ловушки и тревога
  CHECK: godot --headless --path . -s tests/run_tests.gd -- info
  EXPECT: /^PASS info \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=897cfb42760da0fb58af73b6e54a051a23febdce0b1bcee8a89dbee8595fc46e; exit=0; EXPECT=matched; output-sha256=fa279d9090ead71080c4e90a354008c14e62e0ada4d99b2fde72896f180ebe05; output-bytes=86; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G5: туман войны — искатель не получает позиций прятуна вне круга; следы гаснут с расстоянием и возрастом; прятун чует только близких
  CHECK: godot --headless --path . -s tests/run_tests.gd -- fog
  EXPECT: /^PASS fog \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=b554ec485e4b54aa18114de7dd726adc407cfa34883b0ede82183c0c1dbef452; exit=0; EXPECT=matched; output-sha256=66347e78b4e99b38e75ce4b88a2086307f9854ec7e9d6ba66a7f45e850dcd105; output-bytes=84; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G6: бой d20 — средние преимущества/помехи как в 5e, подготовка влияет на исход, все исходы достижимы, последствия применяются
  CHECK: godot --headless --path . -s tests/run_tests.gd -- combat
  EXPECT: /^PASS combat \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=3456c226e5c83d918408a3df082a37005c1d45b9141b13522a763b6983a55608; exit=0; EXPECT=matched; output-sha256=a720c5fea9369ccd790f7688a7bd58389d6124f8e48c86d07ff27eb1ae1d2b9a; output-bytes=88; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G7: детерминизм — одно зерно даёт одну партию, разные зёрна — разные
  CHECK: godot --headless --path . -s tests/run_tests.gd -- determinism
  EXPECT: /^PASS determinism \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=3d6097e586ee2ff99ab3d83713b951ee47f024619f1f4a40853c18bccb1f05c6; exit=0; EXPECT=matched; output-sha256=0ede1368e71d6c5f771a63cd5ca366bfb749c4cd450ca27cf5e45a72e9858851; output-bytes=92; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G8: контроль — раннер падает с кодом 1 на заведомо ложной проверке
  CHECK: godot --headless --path . -s tests/run_tests.gd -- __fail__ ; echo "fail-exit=$?"
  EXPECT: /FAIL __fail__:[\s\S]*fail-exit=1/
  EVIDENCE: automatic-evidence=v1; definition-sha256=9456b28b3e1e7b526fdef526c6c1d86d0da21208abf8a6d32d11de86dacd8b43; exit=0; EXPECT=matched; output-sha256=355945a10d31470900eb52ef70f9fe2fee16c5d6e974b2a4d85e6e5cb0f68afc; output-bytes=211; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G9: поле — партия целиком разыгрывается ботами через сцену игры без ошибок скриптов
  CHECK: godot --headless --path . -- autoplay
  EXPECT: /^AUTOPLAY OK turns=\d+ winner=(SEEKER|HIDER)/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=1bc0e1060d845db9414a61d582f81bc1c97cfeef8b15099a0c835ded1b039e30; exit=0; EXPECT=matched; output-sha256=888b52f59fefc95c16ecca2207acb0411a123b07bd0140881dda87f0037e0e78; output-bytes=116; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G10: окно поля — клетки, круг фонаря, достижимые клетки, туман войны и панель видны на снимке
  EVIDENCE: manual 2026-12-11 — снимок `godot --path . -- shot field.png` (896×576, Metal, M1 Pro) просмотрен: сетка 12×12 с избами, болотом, деревьями и рискованной зоной; круг фонаря радиусом 3 вокруг искателя; рамки достижимых за 3 шага клеток в обход болота; дымка за кругом; панель «Круг: далеко», ловушек 2, подсказки управления
