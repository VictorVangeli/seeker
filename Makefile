GODOT ?= godot
SHOT  ?= field.png

.PHONY: help run test autoplay shot gates edit

help:  ## Список команд
	@grep -E '^[a-z]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-10s %s\n", $$1, $$2}'

run:  ## Запустить игру в окне
	$(GODOT) --path .

test:  ## Проверки ядра правил без окна
	$(GODOT) --headless --path . -s tests/run_tests.gd -- all

autoplay:  ## Партия целиком ботами без окна
	$(GODOT) --headless --path . -- autoplay

balance:  ## Статистика 500 партий ботов (N=число)
	$(GODOT) --headless --path . -s tests/balance.gd -- $(or $(N),500)

shot:  ## Снимок окна игры (SHOT=файл.png)
	$(GODOT) --path . -- shot $(abspath $(SHOT))

gates:  ## Перепроверить критерии готовности (unlazy, GATES.md)
	node $(HOME)/.claude/skills/unlazy/scripts/gate-check.mjs --reverify GATES.md

edit:  ## Открыть проект в редакторе Godot
	$(GODOT) --path . --editor
