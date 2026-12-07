#!/bin/sh
# Avvio della riserva di DressIt su Render (deploy/render/Dockerfile): database interno dall'ultimo backup della VM,
# poi l'API in sola lettura. Gira a ogni avvio e a ogni risveglio del piano Free: il disco di Render non resta, quindi
# i dati sono sempre quelli dell'ultimo backup su Drive (uno al giorno, deploy/backup).
#
# Variabili (render.yaml, scritte a mano nell'Environment del servizio su Render): JWT_SECRET (la stessa della VM: chi ha fatto l'accesso sulla
# VM resta dentro), BACKUP_FERNET_KEY e RCLONE_DRIVE_TOKEN (gli stessi del backup della VM). Senza le due chiavi del
# backup, o se il ripristino non riesce, l'API parte con il database vuoto e lo scrive nel log.
set -eu

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') [riserva] $*"; }

# Sempre /tmp/pgdata, mai il PGDATA dell'immagine postgres (/var/lib/postgresql/data): quella cartella è un VOLUME
# e su Render è montata, quindi «rm -rf» fallisce con «Device or resource busy» e il servizio non parte.
PGDATA=/tmp/pgdata
UPLOAD_DIR="${UPLOAD_DIR:-/var/lib/dressit/uploads}"
export PGDATA UPLOAD_DIR

# Postgres solo su 127.0.0.1, con poca memoria (piano Free: 512 MB per tutto il container). fsync spento: è una
# copia usa e getta, ricreata a ogni avvio.
rm -rf "$PGDATA"
initdb -D "$PGDATA" -U postgres --auth=trust --encoding=UTF8 --locale=C.UTF-8 >/dev/null
pg_ctl -D "$PGDATA" -l /tmp/postgres.log -w -t 60 \
  -o "-c listen_addresses=127.0.0.1 -c port=5432 -c shared_buffers=32MB -c max_connections=20 -c fsync=off -c synchronous_commit=off -c full_page_writes=off" \
  start >/dev/null
psql -q -h 127.0.0.1 -U postgres -v ON_ERROR_STOP=1 \
  -c "CREATE ROLE dressit LOGIN" -c "CREATE DATABASE dressit OWNER dressit"
log "database interno pronto"

export PGHOST=127.0.0.1 PGPORT=5432 PGUSER=dressit PGDATABASE=dressit
export DATABASE_URL="postgres://dressit@127.0.0.1:5432/dressit"
# indirizzo pubblico della riserva: Render lo dà in RENDER_EXTERNAL_URL
PUBLIC_API_URL="${PUBLIC_API_URL:-${RENDER_EXTERNAL_URL:-}}"
export PUBLIC_API_URL

if [ -n "${BACKUP_FERNET_KEY:-}" ] && [ -n "${RCLONE_DRIVE_TOKEN:-}" ]; then
  if RESTORE_CONFIRM=yes /opt/backup/backup.sh restore-db latest; then
    log "dati dall'ultimo backup della VM"
  else
    log "ATTENZIONE: ripristino del database non riuscito: parto con il database vuoto"
  fi
  # foto: solo se sono sul disco della VM (con Cloudinary le foto non passano dal backup)
  if [ -z "${CLOUDINARY_URL:-}" ]; then
    BACKUP_UPLOADS_DIR="$UPLOAD_DIR" RESTORE_CONFIRM=yes /opt/backup/backup.sh restore-uploads latest \
      || log "nessuna foto ripristinata (nessun backup delle foto o ripristino non riuscito)"
  fi
else
  log "ATTENZIONE: mancano BACKUP_FERNET_KEY o RCLONE_DRIVE_TOKEN: parto con il database vuoto"
fi

cd /app
node dist/db/migrate.js

# Le foto salvate sulla VM hanno nel database l'indirizzo della VM: qui le serve la riserva.
if [ -n "$PUBLIC_API_URL" ]; then
  psql -q -v ON_ERROR_STOP=1 -v base="${PUBLIC_API_URL%/}" <<'SQL'
UPDATE items SET image_url = regexp_replace(image_url, '^https?://[^/]+/uploads/', :'base' || '/uploads/')
 WHERE image_url ~ '^https?://[^/]+/uploads/';
SQL
fi

# Da qui in poi niente scritture: sola lettura anche nel database, oltre che nell'API (READ_ONLY=1).
psql -q -h 127.0.0.1 -U postgres -d dressit -v ON_ERROR_STOP=1 \
  -c "ALTER ROLE dressit SET default_transaction_read_only = on"
log "avvio dell'API in sola lettura"
export READ_ONLY=1
exec node dist/server.js
