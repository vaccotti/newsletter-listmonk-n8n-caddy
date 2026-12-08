#!/usr/bin/env bash
# Copia las dos bases, los volumenes de n8n y una copia de .env.
# Uso, desde cualquier sitio: /ruta/al/repo/scripts/backup.sh

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

if [[ ! -f .env ]]; then
  echo "Falta .env. Copia .env.example, rellena los valores y vuelve a lanzar esto." >&2
  exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "No encuentro el comando docker." >&2
  exit 1
fi

read_env() {
  local key="$1"
  local default="$2"
  local line=""
  local value=""

  line="$(grep -E "^${key}=" .env | tail -n 1 || true)"
  if [[ -z "$line" ]]; then
    printf '%s' "$default"
    return
  fi

  value="${line#*=}"
  if [[ ${#value} -ge 2 && "$value" == \"*\" ]]; then
    value="${value:1:${#value}-2}"
  elif [[ ${#value} -ge 2 && "$value" == \'*\' ]]; then
    value="${value:1:${#value}-2}"
  fi
  printf '%s' "$value"
}

project="$(read_env COMPOSE_PROJECT_NAME newsletter)"
retention="$(read_env BACKUP_RETENTION_DAYS 14)"
export COMPOSE_PROJECT_NAME="$project"

if [[ ! "$retention" =~ ^[0-9]+$ ]]; then
  echo "BACKUP_RETENTION_DAYS tiene que ser un número de días." >&2
  exit 1
fi

umask 077
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
dest="backups/${stamp}"
ok=0

cleanup() {
  if [[ "$ok" -ne 1 ]]; then
    rm -rf "$dest"
  fi
}
trap cleanup EXIT

mkdir -p "$dest"
chmod 700 backups "$dest"

echo "Volcando las bases."
docker compose exec -T postgres \
  sh -c 'pg_dump --username="$POSTGRES_USER" --format=custom --no-owner --no-acl "$POSTGRES_DB"' \
  > "${dest}/listmonk.dump"

docker compose exec -T postgres \
  sh -c 'pg_dump --username="$N8N_DB_USER" --format=custom --no-owner --no-acl "$N8N_DB_NAME"' \
  > "${dest}/n8n.dump"

backup_volume() {
  local volume_key="$1"
  local outfile="$2"
  local volume_name=""

  volume_name="$(docker volume ls -q \
    --filter "label=com.docker.compose.project=${project}" \
    --filter "label=com.docker.compose.volume=${volume_key}")"

  if [[ -z "$volume_name" || "$volume_name" == *$'\n'* ]]; then
    echo "No encuentro un unico volumen ${volume_key} del proyecto ${project}." >&2
    exit 1
  fi

  docker run --rm \
    -v "${volume_name}:/data:ro" \
    -v "${root}/${dest}:/backup" \
    alpine:3 \
    tar -czf "/backup/${outfile}" -C /data .
}

echo "Copiando volumenes de n8n."
backup_volume n8n_data n8n-data.tar.gz
backup_volume n8n_files n8n-files.tar.gz

cp .env "${dest}/env.copia"
chmod 600 \
  "${dest}/listmonk.dump" \
  "${dest}/n8n.dump" \
  "${dest}/n8n-data.tar.gz" \
  "${dest}/n8n-files.tar.gz" \
  "${dest}/env.copia"

if [[ "$retention" -gt 0 ]]; then
  find backups -mindepth 1 -maxdepth 1 -type d -mtime "+${retention}" -exec rm -rf {} +
fi

ok=1
echo "Copia lista en ${root}/${dest}"
