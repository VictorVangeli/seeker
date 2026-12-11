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
  EVIDENCE: automatic-evidence=v1; definition-sha256=1bc0e1060d845db9414a61d582f81bc1c97cfeef8b15099a0c835ded1b039e30; exit=0; EXPECT=matched; output-sha256=b25c1b6cda474b57f987765ce8c146a10fdf196107d0781a5aba65c4d3645fda; output-bytes=124; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G10: окно поля — клетки, круг фонаря, достижимые клетки, туман войны и панель видны на снимке
  EVIDENCE: manual 2026-12-11 — снимок `godot --path . -- shot field.png` (896×576, Metal, M1 Pro) просмотрен: сетка 12×12 с избами, болотом, деревьями и рискованной зоной; круг фонаря радиусом 3 вокруг искателя; рамки достижимых за 3 шага клеток в обход болота; дымка за кругом; панель «Круг: далеко», ловушек 2, подсказки управления

- [x] G11: роли — человек получает случайную роль (искатель ≈ 1 из 4), роль можно задать явно
  CHECK: godot --headless --path . -s tests/run_tests.gd -- roles
  EXPECT: /^PASS roles \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=bcec8aef6616d4dcc66ed481d619a764f2d6648593598c29b2b99a1e3318023f; exit=0; EXPECT=matched; output-sha256=132d48086f49c49b8dda6c2c092a57141fbb0425af5eae313e147fa22e07611e; output-bytes=86; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G12: шейдер «масло» компилируется и окно отрисовывается без ошибок шейдеров и скриптов
  CHECK: godot --path . -- shot "${TMPDIR:-/tmp}/seeker_gate.png" seed 3 as S > "${TMPDIR:-/tmp}/seeker_gate.log" 2>&1; test -s "${TMPDIR:-/tmp}/seeker_gate.png" && echo "png-ok"; grep -c "ERROR" "${TMPDIR:-/tmp}/seeker_gate.log" || true
  EXPECT: /png-ok\n0\s*$/
  EVIDENCE: automatic-evidence=v1; definition-sha256=e48fe02637a42da0d33897f4ee576b37ee4d025991507e15727c6ee193577d15; exit=0; EXPECT=matched; output-sha256=57f0ab26a9fc1f217383d24bb22c6b785ecbec2fce526fcaa68bac8d8d4608aa; output-bytes=9; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G13: вид по концепту topdown.html и DESIGN Q28/Q29 (дневная палитра с туманом, круг и туман мазками кисти, избы 4×3, кроны деревьев R 26–42 крупнее клетки), адаптивная вёрстка (всё видно на 1920×1080, 1280×800, 1024×600, 800×1000, 390×844), понятные механики: кнопки с подсказками, наведение на клетку, правила, разбор встречи
  EVIDENCE: manual 2026-12-11 — снимки `seed 7 as S`, `seed 7 as H2 size 390x844`, `seed 2 as S skip 11 size 1920x1080|1024x600|800x1000` сверены с концептом (render(...,'day')): трава в круге переписана радиальными мазками от фонаря, кольцо штрихами, под избами не идёт, белёсые полосы тумана по ветру, пелена за кругом; избы 4×3 клетки; на высоких экранах панель под полем и прокручивается, поле целиком видно, текст не обрезан

- [x] G14: зона — раунды по 3 хода, сужение, перебежка, перки, прятун вне зоны выдаёт себя
  CHECK: godot --headless --path . -s tests/run_tests.gd -- zone
  EXPECT: /^PASS zone \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=712c4957670314ca098671ba89c315978a2ffb9604b4f1fa2eefd1d245b5e302; exit=0; EXPECT=matched; output-sha256=ed06afd07ec547c2ddf918f172ffde12c6b0dbac7263d482a19331d0b312dcd9; output-bytes=85; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G15: задачи — монеты, очки, шум для искателя; 3 задачи — победа прятунов; риск даёт монету
  CHECK: godot --headless --path . -s tests/run_tests.gd -- tasks
  EXPECT: /^PASS tasks \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=a96f0f68edd098e15e68e1c73e7725817acc5cf7d22e9fc23bd9114836667336; exit=0; EXPECT=matched; output-sha256=af329f25c22f188648f0696bf75ad26f6190a9f8b52e96b837e3c4c314ecc0fe; output-bytes=87; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G16: лавки и предметы — покупка только в своей лавке и на свои монеты, плащ, масло, приманка с ложным следом и голосом
  CHECK: godot --headless --path . -s tests/run_tests.gd -- shop
  EXPECT: /^PASS shop \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=edafaf0e15aba4cd123a879eca05cd2f63d2ca34ab2bb4f95701754a10a5ba3b; exit=0; EXPECT=matched; output-sha256=4767960838f2655c756cb5334642ddf1af8838dcfacdd62e0c4cb55598e19513; output-bytes=86; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G17: роли — по 3 на сторону, особенности работают (Сторож, Силач, Быстрый, Тихий)
  CHECK: godot --headless --path . -s tests/run_tests.gd -- kits
  EXPECT: /^PASS kits \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=fba35af9bdf8c272b23143fb616b0ba44f0492b4bc839a9be048ada80de49130; exit=0; EXPECT=matched; output-sha256=e3b01aa4379882b0a1f0fc24b167ea36f7f3f615f744caab1ffa0273a302e6c5; output-bytes=85; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G18: перки — 3 на выбор после раунда, по стороне, автовыбор при ходе
  CHECK: godot --headless --path . -s tests/run_tests.gd -- perks
  EXPECT: /^PASS perks \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=d535883b62b716ba8637a1c4bc8a0c477b3a161daa509b5c9620bdc0a3016c07; exit=0; EXPECT=matched; output-sha256=1f179d7197bc0e769b9b90d394257e441a54e646474bbf717f1b3d4b5a0bcb2a; output-bytes=86; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G19: голоса — уверенный голос никогда не лжёт (≥1000 голосов), неуверенные бывают, детерминизм, страх прятуна
  CHECK: godot --headless --path . -s tests/run_tests.gd -- voices
  EXPECT: /^PASS voices \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=98549b725a8ff1c9d0f4f481008fa21b32bc24561f640fbb6868a4e942e3ab02; exit=0; EXPECT=matched; output-sha256=58e13590faf9f3fe6cb17a948a83aadc51ba4c697832e48029452f640b9c54d5; output-bytes=87; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G20: души — знак виден живым прятунам и не виден искателю, душа видит искателя и не ходит
  CHECK: godot --headless --path . -s tests/run_tests.gd -- souls
  EXPECT: /^PASS souls \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=de029e74ff455627befccb45233a50a9348c1ed26a272dcf086831a6e28bd7e2; exit=0; EXPECT=matched; output-sha256=0182b9046d1cafa9dcb123697f783124eaea07bb5a5f8db8aa678c42fee9267d; output-bytes=86; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G21: предательство — только в ffa, выдаёт товарища искателю, личный победитель
  CHECK: godot --headless --path . -s tests/run_tests.gd -- betray
  EXPECT: /^PASS betray \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=bc977880433607239d06babfef9b5249a0767aa682873ab8e66c8522451e8609; exit=0; EXPECT=matched; output-sha256=69471e98307ad3aaf6617922db05ce33593141b2de59a3bc91394365bfaa88d1; output-bytes=87; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries

- [x] G22: день/ночь — днём круг и следы дальше, ночью ближе
  CHECK: godot --headless --path . -s tests/run_tests.gd -- daynight
  EXPECT: /^PASS daynight \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=7d5022b94c35896848e8743f40c13add4d1141f9b219b3c312b0196042055f5f; exit=0; EXPECT=matched; output-sha256=65abcdb03a5715283aee674eba36428cdcb5c03ae82d60d1cec39bacd78bb969; output-bytes=89; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries
- [x] G23: выносливость и рывок: +1 клетка за 2 силы, отдых восстанавливает
  CHECK: godot --headless --path . -s tests/run_tests.gd -- stamina
  EXPECT: /^PASS stamina \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=261ceaf216f84470000acf6702ec58b37f57c47f8f81faac14340e62f34eff36; exit=0; EXPECT=matched; output-sha256=362c8a38a6fe41f34c47218c1e638cdc801c53b89c601c30c036b26a59cc475a; output-bytes=88; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries
- [x] G24: стога и обыск: спрятанного не видно в свете, круг «рядом», обыск находит врасплох; спрятавшись, обряд не ведут
  CHECK: godot --headless --path . -s tests/run_tests.gd -- hiding
  EXPECT: /^PASS hiding \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=d1c6ec6f2af341f6d8cd01df80b33aa2a841c2e0a7f37cf2a3580ad6108eb025; exit=0; EXPECT=matched; output-sha256=cf10602db0c5636f5298a3057768562b5fd3412142545680b518a5495436d1b6; output-bytes=87; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries
- [x] G25: охота прятунов: невидимый силок останавливает, нападение только на уязвимого, дух 0 — искатель стал жертвой
  CHECK: godot --headless --path . -s tests/run_tests.gd -- hunt
  EXPECT: /^PASS hunt \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=e89a4678f29dad858355e47c3ea4fe287c026af043f79a1c9605b023d44fc3d1; exit=0; EXPECT=matched; output-sha256=9a4302d883acd60a60d8f47504d53c933aa2f18a1e29ed0ee2d75d561af4f877; output-bytes=85; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries
- [x] G26: встреча-решение: каждая пара тайных выборов сдвигает исход в нужную сторону
  CHECK: godot --headless --path . -s tests/run_tests.gd -- clash
  EXPECT: /^PASS clash \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=affe9457e79e137fc0eaf737d37207f4afa51a3a5b6d200998c79ee320ccef75; exit=0; EXPECT=matched; output-sha256=3775fa1448e2c72579365673f2c9af4369fc1a805e211281e634781b27d56878; output-bytes=86; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries
- [x] G27: встреча ждёт решения человека, выборы обеих сторон учтены
  CHECK: godot --headless --path . -s tests/run_tests.gd -- live
  EXPECT: /^PASS live \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=7ee4dbf2909d6b83207c8fdc2a2756d0d1437eb4257cde9b25fe7a11317aef0a; exit=0; EXPECT=matched; output-sha256=71975f12f898534057316a85f92292a484cd4f1110085f3740058381cc9da741; output-bytes=85; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries
- [x] G28: ветер: запах по ветру с верным направлением, против ветра нет, дым фонаря, смена ветра
  CHECK: godot --headless --path . -s tests/run_tests.gd -- wind
  EXPECT: /^PASS wind \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=8ca8afc95842e1e83b1e98011b1b9aecaa8411d5a8c593eef5b52191cbaf65ea; exit=0; EXPECT=matched; output-sha256=af9fefe500e208f3db9a16d6d7c036c38912385bfc0024a232cf2d5f29025428; output-bytes=85; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries
- [x] G29: условия локации: туман, дождь, листва, вороны работают и все выпадают
  CHECK: godot --headless --path . -s tests/run_tests.gd -- weather
  EXPECT: /^PASS weather \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=91a056c733087c8d42cd658a9495d310917f4160c273d8fdbfb6ec20689909e0; exit=0; EXPECT=matched; output-sha256=7bad9e0c3c87647e0516189d3adb1a09d0dc09ca9f1bdb1a0a89756fc04f5c57; output-bytes=88; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries
- [x] G30: круг близости у обеих сторон, зона — круг
  CHECK: godot --headless --path . -s tests/run_tests.gd -- proximity
  EXPECT: /^PASS proximity \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=b6be40af996e2d648e677ccd3e956483fd606379df3556afaaaf14234e5373fd; exit=0; EXPECT=matched; output-sha256=f91b18e0fa0e5d46c0a4a10bed1be97039dd98669ac6638c2a14f1578ddac919; output-bytes=90; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries
- [x] G31: по разбору: зона 6→5→5, один дух за ход, выслеживание только по следу, отметки обыска, флаги систем
  CHECK: godot --headless --path . -s tests/run_tests.gd -- review
  EXPECT: /^PASS review \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=b896e994ed2012ad77f7b733e4c7965eb0c7e4b2b167808faa8ba04934079df7; exit=0; EXPECT=matched; output-sha256=d0b03473d53a1df5545863f5bd2971bc3a2a5f2c0cb31a60388bc0b443125db2; output-bytes=87; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries
- [x] G32: обряд: явный, 2 хода стоя у камня, сброс при уходе, виден искателю сквозь туман
  CHECK: godot --headless --path . -s tests/run_tests.gd -- tasks
  EXPECT: /^PASS tasks \d+$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=a96f0f68edd098e15e68e1c73e7725817acc5cf7d22e9fc23bd9114836667336; exit=0; EXPECT=matched; output-sha256=af329f25c22f188648f0696bf75ad26f6190a9f8b52e96b837e3c4c314ecc0fe; output-bytes=87; shell=/bin/sh; cwd=/Users/Vangeli/Documents/Dev Projects/Seeker; path=e6949745633e/24 entries
- [ ] G33: свечи и огонь: свеча в тайнике, пустой тайник, освящение после HOLD ходов, тушение
  CHECK: godot --headless --path . -s tests/run_tests.gd -- stones
  EXPECT: /^PASS stones \d+$/m
- [ ] G34: местность: кроны и бурелом по 2 шага, брод 3, мост
  CHECK: godot --headless --path . -s tests/run_tests.gd -- terrain
  EXPECT: /^PASS terrain \d+$/m
- [ ] G35: по анализу: скрытые камни и лавки, время пути до огня, 3 потушенных — победа, свеча у старта, первая улика, фонарь тускнеет от освящения
  CHECK: godot --headless --path . -s tests/run_tests.gd -- analysis
  EXPECT: /^PASS analysis \d+$/m
