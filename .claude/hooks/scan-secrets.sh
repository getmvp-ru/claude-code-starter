#!/usr/bin/env bash
# PostToolUse для Edit и Write: ищет в изменённом файле то, что похоже на ключ или токен.
# Выход 2 — Claude видит сообщение (файл уже записан) и должен вынести секрет в переменную окружения.
# Сам секрет в сообщение не попадает: только файл, строка и тип ключа.
set -euo pipefail

if ! command -v jq >/dev/null 2>&1; then
  echo "scan-secrets: нужен jq (brew install jq или apt install jq)" >&2
  exit 1
fi

file=$(jq -r '.tool_input.file_path // empty')
[ -n "$file" ] && [ -f "$file" ] || exit 0
case "$file" in
  *.env.example) exit 0 ;;
esac

# Тип ключа | регулярное выражение (grep -E)
patterns=(
  'приватный ключ|-----BEGIN [A-Z ]*PRIVATE KEY-----'
  'ключ AWS|AKIA[0-9A-Z]{16}'
  'ключ Anthropic|sk-ant-[A-Za-z0-9_-]{20,}'
  'ключ OpenAI или похожий|sk-(proj-)?[A-Za-z0-9_-]{32,}'
  'токен GitHub|gh[pousr]_[A-Za-z0-9]{36}'
  'токен GitHub|github_pat_[A-Za-z0-9_]{40,}'
  'токен Slack|xox[abprs]-[A-Za-z0-9-]{10,}'
  'токен Telegram-бота|[0-9]{5,16}:A[A-Za-z0-9_-]{34}'
  'боевой ключ платёжного сервиса|live_[A-Za-z0-9_-]{30,}'
)

found=""
for entry in "${patterns[@]}"; do
  name=${entry%%|*}
  regex=${entry#*|}
  lines=$(grep -nE -- "$regex" "$file" | cut -d: -f1 | paste -sd, - || true)
  [ -n "$lines" ] && found+="  ${name}, строки: ${lines}"$'\n'
done

if [ -n "$found" ]; then
  {
    echo "scan-secrets: в $file похоже на секрет:"
    printf '%s' "$found"
    echo "Убери значение из файла, читай его из переменной окружения и добавь имя переменной в .env.example без значения."
    echo "Если это не секрет (например, тестовая строка), скажи об этом человеку."
  } >&2
  exit 2
fi

exit 0
