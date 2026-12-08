#!/bin/bash
# Crea el usuario y la base de n8n la primera vez que el volumen de
# Postgres esta vacio. Listmonk ya tiene la suya, la que crea la imagen
# oficial con POSTGRES_USER, POSTGRES_PASSWORD y POSTGRES_DB.
#
# La contrasena viaja por variables de psql y %L, no interpolada en el
# SQL, para que un caracter raro no rompa la sentencia ni se cuele en
# otro comando.

set -euo pipefail

: "${POSTGRES_USER:?Falta POSTGRES_USER}"
: "${POSTGRES_DB:?Falta POSTGRES_DB}"
: "${N8N_DB_USER:?Falta N8N_DB_USER}"
: "${N8N_DB_PASSWORD:?Falta N8N_DB_PASSWORD}"
: "${N8N_DB_NAME:?Falta N8N_DB_NAME}"

if [ "$N8N_DB_NAME" = "$POSTGRES_DB" ] || [ "$N8N_DB_USER" = "$POSTGRES_USER" ]; then
  echo "La base y el usuario de n8n tienen que ser distintos de los de Listmonk." >&2
  exit 1
fi

echo "Preparando la base de n8n (${N8N_DB_NAME})."

psql -v ON_ERROR_STOP=1 \
  --username "$POSTGRES_USER" \
  --dbname "$POSTGRES_DB" \
  -v n8n_user="$N8N_DB_USER" \
  -v n8n_password="$N8N_DB_PASSWORD" \
  -v n8n_db="$N8N_DB_NAME" <<'SQL'
SELECT format('CREATE ROLE %I WITH LOGIN PASSWORD %L', :'n8n_user', :'n8n_password') \gexec
SELECT format('CREATE DATABASE %I OWNER %I', :'n8n_db', :'n8n_user') \gexec
SQL

psql -v ON_ERROR_STOP=1 \
  --username "$POSTGRES_USER" \
  --dbname "$N8N_DB_NAME" \
  -v n8n_user="$N8N_DB_USER" <<'SQL'
SELECT format('GRANT ALL ON SCHEMA public TO %I', :'n8n_user') \gexec
SQL

echo "Base de n8n lista."
