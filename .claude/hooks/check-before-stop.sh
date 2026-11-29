#!/usr/bin/env bash
# Stop: перед тем как Claude закончит ответ, прогоняет scripts/check.sh, если с прошлой удачной проверки
# что-то изменилось: есть незакоммиченные правки или появился коммит, который ещё не проверялся.
# Коммит, на котором проверка прошла, хранится в .git/claude-check-passed (в репозиторий не попадает).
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

in_git=false
head=""
stamp=""
clean=false
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  in_git=true
  head=$(git rev-parse -q --verify HEAD 2>/dev/null || true)
  stamp=$(git rev-parse --git-path claude-check-passed)
  [ -z "$(git status --porcelain)" ] && clean=true
fi

# Рабочая копия чистая, а этот коммит уже проходил проверку — проверять нечего.
if $in_git && $clean && [ -n "$head" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$head" ]; then
  exit 0
fi

if out=$(scripts/check.sh 2>&1); then
  # Запоминаем коммит, только если проверяли именно его, без незакоммиченных правок.
  if $in_git && $clean && [ -n "$head" ]; then
    printf '%s\n' "$head" >"$stamp"
  fi
  exit 0
fi

{
  echo "scripts/check.sh не прошёл. Последние строки вывода:"
  tail -n 30 <<<"$out"
  echo
  echo "Почини и запусти scripts/check.sh снова. Если причина не в твоих правках, скажи об этом человеку."
} >&2
exit 2
