#!/usr/bin/env bash
# Тесты хуков из .claude/hooks: на каждый случай — JSON на вход и ожидаемый код выхода.
# Без зависимостей, кроме bash, git и jq. Запуск: bash tests/hooks.test.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
hooks="$PWD/.claude/hooks"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
total=0

expect() { # expect <ожидаемый код> <название> <хук> <json> [переменные окружения...]
  local want=$1 name=$2 hook=$3 json=$4
  shift 4
  local got
  env "$@" "$hooks/$hook" <<<"$json" >/dev/null 2>&1
  got=$?
  total=$((total + 1))
  if [ "$got" != "$want" ]; then
    echo "НЕ ПРОШЁЛ: $name (ждали $want, получили $got)"
    fails=$((fails + 1))
  fi
}

bash_cmd() { jq -cn --arg c "$1" '{tool_name: "Bash", tool_input: {command: $c}}'; }
file_edit() { jq -cn --arg f "$1" '{tool_name: "Write", tool_input: {file_path: $f}}'; }

# guard-bash: что останавливаем
expect 2 "git push --force"            guard-bash.sh "$(bash_cmd 'git push --force origin main')"
expect 2 "git push -f"                 guard-bash.sh "$(bash_cmd 'git push -f')"
expect 2 "push --force после &&"       guard-bash.sh "$(bash_cmd 'npm test && git push origin main --force')"
expect 2 "rm -rf /"                    guard-bash.sh "$(bash_cmd 'rm -rf /')"
expect 2 "rm -rf ~"                    guard-bash.sh "$(bash_cmd 'rm -rf ~')"
expect 2 "rm -rf ."                    guard-bash.sh "$(bash_cmd 'rm -rf .')"
expect 2 "rm -r -f *"                  guard-bash.sh "$(bash_cmd 'rm -r -f *')"
# shellcheck disable=SC2016  # $HOME должен дойти до хука как текст
expect 2 "rm -rf \$HOME"               guard-bash.sh "$(bash_cmd 'rm -rf $HOME')"
expect 2 "cat .env"                    guard-bash.sh "$(bash_cmd 'cat .env')"
expect 2 "cat config/.env.local"       guard-bash.sh "$(bash_cmd 'cat config/.env.local')"
expect 2 "grep по .env"                guard-bash.sh "$(bash_cmd 'grep DATABASE_URL .env')"

# guard-bash: что пропускаем
expect 0 "обычный git push"            guard-bash.sh "$(bash_cmd 'git push origin main')"
expect 0 "--force-with-lease"          guard-bash.sh "$(bash_cmd 'git push --force-with-lease origin feature')"
expect 0 "rm -rf ./build"              guard-bash.sh "$(bash_cmd 'rm -rf ./build')"
expect 0 "rm -rf node_modules"         guard-bash.sh "$(bash_cmd 'rm -rf node_modules dist')"
expect 0 "rm файла с точкой"           guard-bash.sh "$(bash_cmd 'rm -f ./tmp.log')"
expect 0 "cat .env.example"            guard-bash.sh "$(bash_cmd 'cat .env.example')"
expect 0 "cat .venv/pyvenv.cfg"        guard-bash.sh "$(bash_cmd 'cat .venv/pyvenv.cfg')"
expect 0 "файл load.env.ts"            guard-bash.sh "$(bash_cmd 'cat src/load.env.ts')"
expect 0 "пустой ввод"                 guard-bash.sh '{}'

# scan-secrets: ключи собираем из частей, чтобы в этом файле не было «секретов» целиком
printf 'export const answer = 42;\n' > "$tmp/clean.ts"
printf 'const key = "%s%s";\n' "AKIA" "ABCDEFGHIJKLMNOP" > "$tmp/aws.ts"
printf 'TOKEN=%s%s\n' "123456789:A" "AbCdEfGhIjKlMnOpQrStUvWxYz01234567" > "$tmp/bot.py"
printf 'ANTHROPIC_API_KEY=%s%s\n' "sk-ant-" "api03-abcdefghijklmnopqrstuv" > "$tmp/.env.example"
printf '%s PRIVATE KEY-----\n' "-----BEGIN RSA" > "$tmp/id.txt"

expect 0 "чистый файл"                 scan-secrets.sh "$(file_edit "$tmp/clean.ts")"
expect 2 "ключ AWS"                    scan-secrets.sh "$(file_edit "$tmp/aws.ts")"
expect 2 "токен Telegram-бота"         scan-secrets.sh "$(file_edit "$tmp/bot.py")"
expect 2 "приватный ключ"              scan-secrets.sh "$(file_edit "$tmp/id.txt")"
expect 0 ".env.example не проверяем"   scan-secrets.sh "$(file_edit "$tmp/.env.example")"
expect 0 "файла нет"                   scan-secrets.sh "$(file_edit "$tmp/missing.ts")"

# check-before-stop: отдельный временный проект со своим scripts/check.sh.
# Проверка падает, пока снаружи проекта лежит файл-флажок: так поведение меняется без правок в репозитории.
proj="$tmp/proj"
flag="$tmp/check-fails"
mkdir -p "$proj/scripts"
git -C "$proj" init -q
printf '#!/usr/bin/env bash\n[ -e "%s" ] && exit 1\nexit 0\n' "$flag" > "$proj/scripts/check.sh"
chmod +x "$proj/scripts/check.sh"
stop_json='{"hook_event_name": "Stop", "stop_hook_active": false}'
commit() { git -C "$proj" add -A && git -C "$proj" -c user.name=test -c user.email=test@example.com commit -qm "$1"; }

touch "$flag"
expect 2 "изменения есть, проверка упала"        check-before-stop.sh "$stop_json" CLAUDE_PROJECT_DIR="$proj"
expect 0 "повторная остановка не блокирует"      check-before-stop.sh '{"stop_hook_active": true}' CLAUDE_PROJECT_DIR="$proj"
expect 0 "SKIP_STOP_CHECK=1"                     check-before-stop.sh "$stop_json" CLAUDE_PROJECT_DIR="$proj" SKIP_STOP_CHECK=1
rm -f "$flag"
expect 0 "изменения есть, проверка прошла"       check-before-stop.sh "$stop_json" CLAUDE_PROJECT_DIR="$proj"

commit init
touch "$flag"
expect 2 "всё закоммичено, коммит не проверен"   check-before-stop.sh "$stop_json" CLAUDE_PROJECT_DIR="$proj"
rm -f "$flag"
expect 0 "коммит не проверен, проверка прошла"   check-before-stop.sh "$stop_json" CLAUDE_PROJECT_DIR="$proj"
touch "$flag"
expect 0 "коммит уже проверен — не проверяем"    check-before-stop.sh "$stop_json" CLAUDE_PROJECT_DIR="$proj"
printf 'x\n' > "$proj/a.txt"
commit second
expect 2 "новый коммит после проверки"           check-before-stop.sh "$stop_json" CLAUDE_PROJECT_DIR="$proj"
rm -f "$flag"

if [ "$fails" -gt 0 ]; then
  echo "Хуки: не прошло $fails из $total"
  exit 1
fi
echo "Хуки: прошли $total из $total"
