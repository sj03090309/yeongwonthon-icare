#!/usr/bin/env bash
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
mode="${1:-}"
case "$mode" in
  "") if [ -n "${ICARE_ADMIN_USER:-}${ICARE_ADMIN_PASSWORD:-}${ICARE_PUBLIC_ORIGIN:-}" ]; then mode=--live; else mode=--local; fi ;;
  --local|--demo|--live) ;;
  *) echo "사용법: $0 [--local | --demo | --live]" >&2; exit 2 ;;
esac
if [ "${ICARE_AI_PROVIDER:-}" = "codex" ] && [ "$mode" = "--live" ]; then
  echo 'ChatGPT 계정으로 연결한 Codex는 --local 또는 --demo에서 실행해 주세요.' >&2
  exit 2
fi
flutter_bin="${FLUTTER_BIN:-flutter}"
go_bin="${GO_BIN:-go}"
dart_bin="${DART_BIN:-$(dirname "$(command -v "$flutter_bin")")/dart}"
case "$mode" in
  --local) default_db="$root/build/admin-local.sqlite3" ;;
  --demo) default_db="$root/build/admin-demo.sqlite3" ;;
  --live) default_db="$root/server/icare.sqlite3" ;;
esac
export ICARE_DB_PATH="${ICARE_DB_PATH:-$default_db}"
case "$ICARE_DB_PATH" in /*) ;; *) ICARE_DB_PATH="$PWD/$ICARE_DB_PATH" ;; esac
if [ "$mode" = "--live" ]; then : "${ICARE_ADMIN_USER:?운영자 계정을 지정해 주세요}" "${ICARE_ADMIN_PASSWORD:?운영자 암호를 지정해 주세요}"; fi
internal_port="${ICARE_ANDROID_PORT:-18081}"
console_port="${ICARE_ADMIN_PORT:-8811}"
console_host="${ICARE_ADMIN_HOST:-127.0.0.1}"
case "$console_host" in 0.0.0.0) console_host=127.0.0.1 ;; ::) console_host=::1 ;; esac
if [ "$console_port" = "$internal_port" ]; then
  echo '관리자 웹과 Android API에는 서로 다른 포트를 지정해 주세요.' >&2
  exit 1
fi
if ( : > "/dev/tcp/$console_host/$console_port" ) 2>/dev/null; then
  echo "관리자 웹 ${console_port}번 포트가 이미 사용 중입니다." >&2
  exit 1
fi
if ( : > "/dev/tcp/127.0.0.1/$internal_port" ) 2>/dev/null; then
  echo "Android API ${internal_port}번 포트가 이미 사용 중입니다." >&2
  exit 1
fi
export ICARE_ANDROID_URL="http://127.0.0.1:$internal_port"
mkdir -p "$root/build" "$(dirname "$ICARE_DB_PATH")"
if [ "$mode" = "--local" ]; then
  export ICARE_DEMO_ENABLED=true
  if [ -z "${ICARE_DEMO_ACCESS_CODE:-}" ]; then
    code_file="$root/build/parent-access-code.txt"
    if [ ! -e "$code_file" ]; then
      (umask 077
        pending=$(mktemp "$root/build/.parent-code.XXXXXX")
        trap 'rm -f "$pending"' EXIT
        openssl rand -hex 12 > "$pending"
        ln "$pending" "$code_file" 2>/dev/null || test -f "$code_file"
      )
    fi
    export ICARE_DEMO_ACCESS_CODE="$(cat "$code_file")"
    test -n "$ICARE_DEMO_ACCESS_CODE" || { echo '부모 앱 접속 코드 파일이 비어 있습니다.' >&2; exit 1; }
    echo "부모 앱 접속 코드 파일  $code_file"
  fi
elif [ "$mode" = "--live" ]; then
  unset ICARE_DEMO_ENABLED ICARE_DEMO_ACCESS_CODE
fi
(cd "$root/app"
  "$flutter_bin" pub get
  "$flutter_bin" build web --release --no-pub --no-web-resources-cdn --target=lib/main_admin.dart --output="$root/build/admin-web"
  "$flutter_bin" build web --release --no-pub --no-web-resources-cdn --base-href=/app/ --target=lib/main.dart --output="$root/build/admin-web/app"
)
cp "$root/tool/admin_web/index.html" "$root/tool/admin_web/favicon.png" "$root/build/admin-web/"
(cd "$root/admin_server" && "$dart_bin" pub get)
(cd "$root/server" && "$go_bin" build -o "$root/build/icare-android-api" ./cmd/server)
console_pid=""
android_pid=""
cleanup() {
  for pid in "$android_pid" "$console_pid"; do
    if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || true; fi
  done
  for pid in "$android_pid" "$console_pid"; do
    if [ -n "$pid" ]; then wait "$pid" 2>/dev/null || true; fi
  done
}
trap cleanup EXIT
trap 'exit 130' INT TERM
cd "$root/admin_server"
"$dart_bin" run bin/server.dart "$mode" &
console_pid=$!
# Validate the DB mode before starting Android background jobs.
case "$console_host" in *:*) console_host="[$console_host]" ;; esac
session_url="http://$console_host:$console_port/v1/admin/session"
for ((i=0;i<150;i++)); do
  kill -0 "$console_pid" 2>/dev/null || { wait "$console_pid"; exit 1; }
  if curl -fsS --max-time 1 "$session_url" >/dev/null 2>&1; then break; fi
  sleep 0.1
done
curl -fsS --max-time 2 "$session_url" >/dev/null
ICARE_LISTEN_ADDR="127.0.0.1:$internal_port" "$root/build/icare-android-api" &
android_pid=$!
for ((i=0;i<100;i++)); do
  kill -0 "$android_pid" 2>/dev/null || { wait "$android_pid"; exit 1; }
  if curl -fsS --max-time 1 "$ICARE_ANDROID_URL/health" >/dev/null 2>&1; then break; fi
  sleep 0.1
done
curl -fsS --max-time 2 "$ICARE_ANDROID_URL/health" >/dev/null
while kill -0 "$console_pid" 2>/dev/null && kill -0 "$android_pid" 2>/dev/null; do
  sleep 1
done
if ! kill -0 "$console_pid" 2>/dev/null; then
  echo '관리자 웹 서버가 종료되었습니다.' >&2
  wait "$console_pid"
else
  echo 'Android API 서버가 종료되었습니다.' >&2
  wait "$android_pid"
fi
exit 1
