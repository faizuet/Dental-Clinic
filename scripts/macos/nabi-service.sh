#!/bin/bash
# Starts and stops the clinic database and API for the macOS app.
# Clinic files stay in ~/Library/Application Support/NabiDental.
set -u
umask 077

SUPPORT="${NABI_SUPPORT_DIR:-$HOME/Library/Application Support/NabiDental}"
CONFIG="$SUPPORT/config.env"
PGDATA="$SUPPORT/postgres/data"
UPLOADS="$SUPPORT/uploads"
BACKUPS="$SUPPORT/backups"
LOGS="$SUPPORT/logs"
RUN="$SUPPORT/run"
API_PORT=8001
DB_PORT=5433

mkdir -p "$SUPPORT" "$UPLOADS/xrays" "$UPLOADS/avatars" "$BACKUPS" "$LOGS" "$RUN" "$SUPPORT/postgres"
chmod 700 "$SUPPORT" "$UPLOADS" "$UPLOADS/xrays" "$UPLOADS/avatars" "$BACKUPS" "$LOGS" "$RUN" "$SUPPORT/postgres" 2>/dev/null || true
STATUS="$RUN/status.txt"

say() {
  printf '%s\n' "$1" > "$STATUS"
  printf '%s\n' "$1"
}

fail() {
  say "$1"
  exit 1
}

resolve_paths() {
  local here repo
  here="$(cd "$(dirname "$0")" && pwd)"
  if [[ -n "${NABI_RUNTIME_DIR:-}" ]]; then
    RUNTIME="$NABI_RUNTIME_DIR"
  elif [[ -x "$here/runtime/postgres/bin/postgres" ]]; then
    RUNTIME="$here/runtime"
  else
    repo="$(cd "$here/../.." && pwd)"
    RUNTIME="$repo/dist/macos-runtime"
  fi
  if [[ -n "${NABI_BACKEND_DIR:-}" ]]; then
    BACKEND="$NABI_BACKEND_DIR"
  elif [[ -d "$here/backend/app" ]]; then
    BACKEND="$here/backend"
  else
    repo="$(cd "$here/../.." && pwd)"
    BACKEND="$repo/nabi-dental-backend"
  fi
  PYTHON="$RUNTIME/python/bin/python3"
  PGBIN="$RUNTIME/postgres/bin"
  [[ -x "$PYTHON" && -x "$PGBIN/postgres" && -x "$PGBIN/psql" && -x "$PGBIN/pg_dump" && -x "$PGBIN/pg_restore" ]]
}

use_runtime() {
  export PATH="$PGBIN:$PATH"
  export DYLD_LIBRARY_PATH="$RUNTIME/postgres/lib${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}"
}

ready() {
  curl --silent --fail --max-time 2 "http://127.0.0.1:${API_PORT}/ready" >/dev/null 2>&1
}

postgres_running() {
  [[ -x "${PGBIN:-}/pg_ctl" && -f "$PGDATA/PG_VERSION" ]] || return 1
  DYLD_LIBRARY_PATH="$RUNTIME/postgres/lib${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}" \
    "$PGBIN/pg_ctl" -D "$PGDATA" status >/dev/null 2>&1
}

process_command() {
  ps -p "$1" -o command= 2>/dev/null || true
}

api_pid_alive() {
  local pid command
  [[ -f "$RUN/api.pid" ]] || return 1
  pid="$(cat "$RUN/api.pid" 2>/dev/null || true)"
  [[ "$pid" =~ ^[0-9]+$ ]] || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  command="$(process_command "$pid")"
  [[ "$command" == *uvicorn* || "$command" == *app.main:app* ]]
}

ensure_config() {
  if [[ -f "$CONFIG" ]]; then
    return
  fi
  local password jwt
  password="$(openssl rand -hex 24)"
  jwt="$(openssl rand -hex 32)"
  umask 077
  {
    printf 'APP_ENV=production\n'
    printf 'DEBUG=false\n'
    printf 'ENV_FILE=%q\n' "$CONFIG"
    printf 'DATABASE_URL=%q\n' "postgresql+asyncpg://nabi:${password}@127.0.0.1:${DB_PORT}/nabi_dental"
    printf 'UPLOAD_DIR=%q\n' "$UPLOADS"
    printf 'BACKUP_DIR=%q\n' "$BACKUPS"
    printf 'BACKUP_RETENTION_COUNT=14\n'
    printf 'BACKUP_INTERVAL_HOURS=24\n'
    printf 'JWT_SECRET_KEY=%q\n' "$jwt"
    printf 'NABI_DB_PASSWORD=%q\n' "$password"
  } > "$CONFIG"
  chmod 600 "$CONFIG"
}

load_config() {
  set -a
  # shellcheck disable=SC1090
  source "$CONFIG"
  set +a
  if [[ "${UPLOAD_DIR:-}" != "$UPLOADS" || "${BACKUP_DIR:-}" != "$BACKUPS" || "${DATABASE_URL:-}" != *"@127.0.0.1:${DB_PORT}/nabi_dental" ]]; then
    fail "The clinic settings file could not be read. Do not delete it. It is in Library/Application Support/NabiDental."
  fi
}

data_dir_has_files() {
  [[ -d "$PGDATA" ]] || return 1
  [[ -n "$(ls -A "$PGDATA" 2>/dev/null)" ]]
}

pin_postgres_local() {
  local conf="$PGDATA/postgresql.conf"
  [[ -f "$conf" ]] || return 0
  if grep -q 'nabi-local-only' "$conf"; then
    return 0
  fi
  cat >> "$conf" <<EOF

# nabi-local-only
listen_addresses = '127.0.0.1'
port = ${DB_PORT}
EOF
  chmod 600 "$conf"
}

start_postgres() {
  if [[ ! -f "$PGDATA/PG_VERSION" ]]; then
    if data_dir_has_files; then
      fail "The clinic database was only partly created, so it was left untouched. If this Mac has never stored patient records, quit the app and move the postgres folder out of Library/Application Support/NabiDental, then open the app again. If this Mac already has patient records, do not move or delete that folder."
    fi
    say "Preparing the clinic database..."
    local pwfile
    pwfile="$RUN/db.pw"
    printf '%s\n' "$NABI_DB_PASSWORD" > "$pwfile"
    chmod 600 "$pwfile"
    if ! "$PGBIN/initdb" -D "$PGDATA" --username=nabi --pwfile="$pwfile" \
      --auth-local=scram-sha-256 --auth-host=scram-sha-256 \
      --encoding=UTF8 --locale=C >> "$LOGS/postgres.log" 2>&1; then
      rm -f "$pwfile"
      fail "The clinic database could not be created. Restart the Mac and open Nabi Dental Clinic again."
    fi
    rm -f "$pwfile"
    chmod 700 "$PGDATA" 2>/dev/null || true
  fi
  pin_postgres_local
  if postgres_running; then
    return
  fi
  abort_if_stopping
  say "Starting the clinic database..."
  "$PGBIN/pg_ctl" -D "$PGDATA" -l "$LOGS/postgres.log" -w -t 30 start \
    -o "-c listen_addresses=127.0.0.1 -c port=${DB_PORT}" \
    >> "$LOGS/postgres.log" 2>&1 \
    || fail "The clinic database did not start. Restart the Mac and open Nabi Dental Clinic again."
}

wait_for_postgres() {
  local i
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do
    abort_if_stopping
    if "$PGBIN/pg_isready" -h 127.0.0.1 -p "$DB_PORT" >/dev/null 2>&1; then
      return
    fi
    sleep 1
  done
  fail "The clinic database is taking too long to start. Restart the Mac and open Nabi Dental Clinic again."
}

psql_nabi() {
  PGPASSWORD="$NABI_DB_PASSWORD" "$PGBIN/psql" -h 127.0.0.1 -p "$DB_PORT" -U nabi -d "$1" -v ON_ERROR_STOP=1 -At -c "$2"
}

prepare_database() {
  local exists
  exists="$(psql_nabi postgres "SELECT 1 FROM pg_database WHERE datname = 'nabi_dental'")" || \
    fail "The clinic could not open its database. Restart the Mac and open Nabi Dental Clinic again."
  if [[ "$exists" != "1" ]]; then
    psql_nabi postgres "CREATE DATABASE nabi_dental OWNER nabi" >/dev/null || \
      fail "The clinic could not open its database. Restart the Mac and open Nabi Dental Clinic again."
  fi
  psql_nabi nabi_dental "CREATE EXTENSION IF NOT EXISTS citext" >/dev/null || \
    fail "The clinic database is missing a required component. Install Nabi Dental Clinic again."
}

start_api() {
  local i
  if ready; then
    return
  fi
  if ! api_pid_alive; then
    abort_if_stopping
    say "Starting the clinic..."
    load_config
    (
      cd "$BACKEND"
      export PYTHONPATH="$BACKEND"
      nohup "$PYTHON" -m uvicorn app.main:app --host 127.0.0.1 --port "$API_PORT" --no-access-log \
        >> "$LOGS/api.log" 2>&1 &
      echo $! > "$RUN/api.pid"
    )
  fi
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 \
           31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60; do
    abort_if_stopping
    if ready; then
      return
    fi
    sleep 1
  done
  fail "The clinic is taking too long to open. Restart the Mac and open Nabi Dental Clinic again."
}

migrate_and_seed() {
  abort_if_stopping
  say "Checking clinic records..."
  load_config
  (
    cd "$BACKEND"
    export PYTHONPATH="$BACKEND"
    "$PYTHON" -m alembic upgrade head >> "$LOGS/api.log" 2>&1
  ) || fail "The clinic records could not be updated. Restart the Mac and open Nabi Dental Clinic again."
  abort_if_stopping
  (
    cd "$BACKEND"
    export PYTHONPATH="$BACKEND"
    "$PYTHON" -m app.db.seed >> "$LOGS/api.log" 2>&1
  ) || fail "The clinic records could not be prepared. Restart the Mac and open Nabi Dental Clinic again."
  (
    cd "$BACKEND"
    export PYTHONPATH="$BACKEND"
    "$PYTHON" -c "import asyncio; from app.services.storage_paths import remap_stored_files; asyncio.run(remap_stored_files())" \
      >> "$LOGS/api.log" 2>&1 || true
  )
}

stop_pid() {
  local pid="$1" i
  [[ "$pid" =~ ^[0-9]+$ ]] || return 0
  kill -0 "$pid" 2>/dev/null || return 0
  kill -TERM "$pid" >/dev/null 2>&1 || true
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    kill -0 "$pid" 2>/dev/null || return 0
    sleep 0.5
  done
  kill -KILL "$pid" >/dev/null 2>&1 || true
}

stop_api() {
  local pid
  [[ -f "$RUN/api.pid" ]] || return 0
  pid="$(cat "$RUN/api.pid" 2>/dev/null || true)"
  if api_command_matches "$pid"; then
    stop_pid "$pid"
  fi
  if [[ ! "$pid" =~ ^[0-9]+$ ]] || ! kill -0 "$pid" 2>/dev/null; then
    rm -f "$RUN/api.pid"
  fi
}

api_command_matches() {
  local pid="$1" command
  [[ "$pid" =~ ^[0-9]+$ ]] || return 1
  command="$(process_command "$pid")"
  [[ "$command" == *uvicorn* || "$command" == *app.main:app* ]]
}

stop_postgres() {
  local postmaster command
  if ! postgres_running; then
    return 0
  fi
  DYLD_LIBRARY_PATH="$RUNTIME/postgres/lib${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}" \
    "$PGBIN/pg_ctl" -D "$PGDATA" -m fast -w -t 20 stop >> "$LOGS/postgres.log" 2>&1 || true
  if postgres_running; then
    DYLD_LIBRARY_PATH="$RUNTIME/postgres/lib${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}" \
      "$PGBIN/pg_ctl" -D "$PGDATA" -m immediate -w -t 10 stop >> "$LOGS/postgres.log" 2>&1 || true
  fi
  if postgres_running; then
    postmaster="$(head -n 1 "$PGDATA/postmaster.pid" 2>/dev/null || true)"
    command="$(process_command "$postmaster")"
    if [[ "$command" == *postgres* && "$command" == *"$PGDATA"* ]]; then
      stop_pid "$postmaster"
    fi
  fi
  if postgres_running; then
    return 1
  fi
  return 0
}

stop_starter() {
  local pid command
  [[ -f "$RUN/service.pid" ]] || return 0
  pid="$(cat "$RUN/service.pid" 2>/dev/null || true)"
  [[ "$pid" =~ ^[0-9]+$ && "$pid" != "$$" ]] || return 0
  command="$(process_command "$pid")"
  [[ "$command" == *nabi-service.sh* ]] || return 0
  stop_pid "$pid"
}

stop_helpers() {
  local pid command
  while read -r pid command; do
    [[ "$pid" =~ ^[0-9]+$ && "$pid" != "$$" ]] || continue
    [[ "$command" == *"$PGDATA"* ]] || continue
    if [[ "$command" == *initdb* || "$command" == *pg_ctl* ]]; then
      stop_pid "$pid"
    elif [[ "$command" == *postgres* && ! -f "$PGDATA/PG_VERSION" ]]; then
      stop_pid "$pid"
    fi
  done < <(ps -ax -o pid=,command= 2>/dev/null || true)
}

abort_if_stopping() {
  local stop_pid
  [[ -f "$RUN/stop.requested" ]] || return 0
  stop_pid="$(cat "$RUN/stop.requested" 2>/dev/null || true)"
  if [[ "$stop_pid" =~ ^[0-9]+$ ]] && kill -0 "$stop_pid" 2>/dev/null; then
    exit 1
  fi
  rm -f "$RUN/stop.requested"
}

stop_all() {
  printf '%s\n' "$$" > "$RUN/stop.requested"
  chmod 600 "$RUN/stop.requested" 2>/dev/null || true
  stop_starter
  stop_api
  stop_helpers
  if ! stop_postgres; then
    say "The clinic database did not stop. Restart the Mac, then open Nabi Dental Clinic."
    exit 1
  fi
  if api_pid_alive || postgres_running; then
    say "The clinic database did not stop. Restart the Mac, then open Nabi Dental Clinic."
    exit 1
  fi
  rm -f "$RUN/stop.requested" "$RUN/service.pid"
  say "Stopped"
}

release_lock() {
  if [[ "${owns_lock:-0}" = "1" ]]; then
    rm -f "$RUN/start.lock/pid"
    rmdir "$RUN/start.lock" 2>/dev/null || true
  fi
}

take_lock() {
  if mkdir "$RUN/start.lock" 2>/dev/null; then
    echo $$ > "$RUN/start.lock/pid"
    owns_lock=1
    return 0
  fi
  return 1
}

reclaim_stale_lock() {
  local pid
  [[ -d "$RUN/start.lock" ]] || return 1
  pid="$(cat "$RUN/start.lock/pid" 2>/dev/null || true)"
  if [[ -z "$pid" ]]; then
    sleep 2
    pid="$(cat "$RUN/start.lock/pid" 2>/dev/null || true)"
    [[ -z "$pid" ]] || return 1
  elif kill -0 "$pid" 2>/dev/null; then
    return 1
  fi
  rm -f "$RUN/start.lock/pid"
  rmdir "$RUN/start.lock" 2>/dev/null || return 1
  take_lock
}

start_all() {
  resolve_paths || fail "The clinic program is incomplete. Install Nabi Dental Clinic again."
  use_runtime
  if ready; then
    say "ready"
    exit 0
  fi
  owns_lock=0
  if ! take_lock; then
    reclaim_stale_lock || true
  fi
  if [[ "${owns_lock}" != "1" ]]; then
    local i
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 \
             31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60; do
      if ready; then
        say "ready"
        exit 0
      fi
      sleep 1
    done
    fail "Nabi Dental Clinic is already starting. Wait a moment and open it again."
  fi
  trap release_lock EXIT
  echo $$ > "$RUN/service.pid"
  abort_if_stopping
  ensure_config
  load_config
  start_postgres
  wait_for_postgres
  prepare_database
  migrate_and_seed
  start_api
  rm -f "$RUN/service.pid"
  say "ready"
}

case "${1:-start}" in
  start) start_all ;;
  stop)
    if resolve_paths; then
      use_runtime
    fi
    stop_all
    ;;
  status)
    if ready; then
      say "ready"
      exit 0
    fi
    say "stopped"
    exit 1
    ;;
  *)
    fail "Use start, stop, or status."
    ;;
esac
