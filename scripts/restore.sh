#!/usr/bin/env bash
# Restaura una carpeta creada por backup.sh.
# Sustituye las bases y los volumenes de n8n que hay ahora.
#
# Uso:
#   RESTORE_I_UNDERSTAND=si ./scripts/restore.sh backups/20260101T030000Z
#
# No toca .env. La carpeta trae env.copia por si restauras en otro servidor:
# copiala a mano si la clave de cifrado tiene que ser la de aquella copia.

set -euo pipefail

if [[ "${RESTORE_I_UNDERSTAND:-}" != "si" ]]; then
  echo "Esto sustituye los datos actuales de Listmonk y de n8n." >&2
  echo "Cuando estés seguro: RESTORE_I_UNDERSTAND=si $0 <carpeta-de-la-copia>" >&2
  exit 1
fi

if [[ $# -ne 1 || ! -d "$1" ]]; then
  echo "Uso: RESTORE_I_UNDERSTAND=si $0 <carpeta-de-la-copia>" >&2
  exit 1
fi

src="$(cd "$1" && pwd)"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

if [[ ! -f .env ]]; then
  echo "Falta .env en el servidor. La restauracion entra en la base que ese archivo describe." >&2
  exit 1
fi

for needed in listmonk.dump n8n.dump n8n-data.tar.gz n8n-files.tar.gz; do
  if [[ ! -s "${src}/${needed}" ]]; then
    echo "En la copia falta ${needed}, o esta vacio." >&2
    exit 1
  fi
done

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
export COMPOSE_PROJECT_NAME="$project"

echo "Parando Listmonk, n8n y Caddy."
docker compose stop caddy listmonk n8n n8n-runner

echo "Arrancando Postgres."
docker compose up -d postgres

ready=0
for _ in $(seq 1 30); do
  if docker compose exec -T postgres \
    sh -c 'pg_isready -h 127.0.0.1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
    >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 2
done

if [[ "$ready" -ne 1 ]]; then
  echo "Postgres no respondio a tiempo. Los servicios de la aplicacion siguen parados." >&2
  exit 1
fi

echo "Restaurando las bases."
docker compose exec -T postgres \
  sh -c 'pg_restore --username="$POSTGRES_USER" --dbname="$POSTGRES_DB" --clean --if-exists --no-owner --no-acl -' \
  < "${src}/listmonk.dump"

docker compose exec -T postgres \
  sh -c 'pg_restore --username="$N8N_DB_USER" --dbname="$N8N_DB_NAME" --clean --if-exists --no-owner --no-acl -' \
  < "${src}/n8n.dump"

restore_volume() {
  local volume_key="$1"
  local archive="$2"
  local volume_name=""

  case "$archive" in
    */*)
      echo "Nombre de archivo no valido." >&2
      exit 1
      ;;
  esac

  volume_name="$(docker volume ls -q \
    --filter "label=com.docker.compose.project=${project}" \
    --filter "label=com.docker.compose.volume=${volume_key}")"

  if [[ -z "$volume_name" || "$volume_name" == *$'\n'* ]]; then
    echo "No encuentro un unico volumen ${volume_key} del proyecto ${project}." >&2
    echo "Arranca la pila una vez para que Docker cree los volumenes y repite la restauracion." >&2
    exit 1
  fi

  docker run --rm \
    -e "ARCHIVE=${archive}" \
    -v "${volume_name}:/data" \
    -v "${src}:/backup:ro" \
    alpine:3 \
    sh -c 'find /data -mindepth 1 -maxdepth 1 -exec rm -rf {} + && tar -xzf "/backup/${ARCHIVE}" -C /data'
}

echo "Restaurando volumenes de n8n."
restore_volume n8n_data n8n-data.tar.gz
restore_volume n8n_files n8n-files.tar.gz

echo "Levantando la pila."
docker compose up -d

echo "Restauración hecha desde ${src}"
echo "No he tocado .env. Si esta copia es de otro servidor, revisa ${src}/env.copia y copia la clave N8N_ENCRYPTION_KEY a mano."
