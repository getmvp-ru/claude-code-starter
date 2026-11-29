#!/usr/bin/env bash
# Stop: перед тем как Claude закончит ответ, прогоняет scripts/check.sh, если в рабочей копии есть изменения.
# Проверка упала — выход 2: Claude не заканчивает, а видит последние строки вывода и чинит.
# Второй раз подряд не останавливает (stop_hook_active), чтобы не крутиться по кругу.
# Отключить на одну сессию: SKIP_STOP_CHECK=1 claude
set -uo pipefail

input=$(cat)
[ "${SKIP_STOP_CHECK:-}" = "1" ] && exit 0
command -v jq >/dev/null 2>&1 || exit 0
[ "$(jq -r '.stop_hook_active // false' <<<"$input")" = "true" ] && exit 0

cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
[ -x scripts/check.sh ] || exit 0

# Нет изменений с последнего коммита — проверять нечего.
if git rev-parse --is-inside-work-tree >/dev/null 2>&1 && [ -z "$(git status --porcelain)" ]; then
  exit 0
fi

if out=$(scripts/check.sh 2>&1); then
  exit 0
fi

{
  echo "scripts/check.sh не прошёл. Последние строки вывода:"
  tail -n 30 <<<"$out"
  echo
  echo "Почини и запусти scripts/check.sh снова. Если причина не в твоих правках, скажи об этом человеку."
} >&2
exit 2
