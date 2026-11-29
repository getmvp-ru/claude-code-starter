#!/usr/bin/env bash
# PreToolUse для Bash: останавливает команды, которые трудно отменить, и чтение .env через shell.
# Выход 2 — команда не выполняется, текст из stderr видит Claude. Выход 0 — команда идёт дальше.
# Это страховка от случайностей, а не песочница: жёсткие запреты — в permissions.deny (.claude/settings.json).
set -euo pipefail

if ! command -v jq >/dev/null 2>&1; then
  echo "guard-bash: нужен jq (brew install jq или apt install jq)" >&2
  exit 1
fi

cmd=$(jq -r '.tool_input.command // empty')
[ -z "$cmd" ] && exit 0

block() {
  echo "Остановлено хуком guard-bash: $1. Если это действительно нужно, попроси человека выполнить команду самому." >&2
  exit 2
}

sep="(^|[;&|(\`[:space:]])"

# git push --force переписывает историю на сервере. --force-with-lease разрешён.
if grep -Eq "${sep}git[[:space:]]+push([[:space:]]+[^;&|]*)?[[:space:]](--force|-f)([[:space:]]|$)" <<<"$cmd"; then
  block "git push --force переписывает историю на сервере"
fi

# rm с рекурсией по корню, домашней папке, текущей папке или всему подряд.
if grep -Eq "${sep}rm[[:space:]]" <<<"$cmd" \
  && grep -Eq "${sep}rm[[:space:]]+([^;&|]*[[:space:]])?(-[a-zA-Z]*[rR][a-zA-Z]*|--recursive)([[:space:]]|$)" <<<"$cmd" \
  && grep -Eq "${sep}rm[[:space:]]+([^;&|]*[[:space:]])?(/|/\*|~|~/|~/\*|\\\$HOME|\\\$HOME/|\.|\./|\./\*|\.\.|\*)([[:space:]]|$)" <<<"$cmd"; then
  block "rm -r по корню, домашней или текущей папке"
fi

# Чтение .env с секретами через shell. .env.example читать можно.
if grep -Eq "${sep}(cat|less|more|head|tail|bat|source|grep|sed|awk)[[:space:]]+[^;&|]*\.env(\.(local|production|prod|development|dev|test|staging))?([^.a-zA-Z0-9_-]|$)" <<<"$cmd"; then
  block "команда читает .env с секретами; какие переменные есть, видно в .env.example"
fi

exit 0
