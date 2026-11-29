#!/usr/bin/env bash
# Одна команда для всех проверок проекта. Её запускают: вы руками, агент перед «готово» (хук Stop) и CI.
# Допишите внизу тесты и линтер своего стека, по строке на команду. Примеры:
#   npm test            pnpm lint && pnpm test
#   uv run pytest       go test ./...
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1

# Проверки самого набора: хуки, настройки, размер CLAUDE.md. Их можно оставить.
bash tests/hooks.test.sh
jq empty .claude/settings.json
lines=$(wc -l < CLAUDE.md | tr -d ' ')
if [ "$lines" -gt 200 ]; then
  echo "CLAUDE.md: $lines строк. Держите до 200: вынесите части в .claude/rules/ или .claude/skills/" >&2
  exit 1
fi
if command -v shellcheck >/dev/null 2>&1; then
  shellcheck .claude/hooks/*.sh scripts/*.sh tests/*.sh
  echo "shellcheck: ок"
else
  echo "shellcheck не установлен — пропускаю (brew install shellcheck или apt install shellcheck)"
fi

# Ваши проверки — ниже.
