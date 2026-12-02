# Riserva di DressIt su Render (render.yaml, piano Free), in sola lettura dall'ultimo backup (scelta del 02/12/2026).
# Un solo container: PostgreSQL 16 interno (solo 127.0.0.1) più l'API. All'avvio avvio.sh ripristina l'ultimo backup
# della VM da Google Drive (deploy/backup), poi il ruolo dell'API diventa di sola lettura e l'API parte con READ_ONLY=1.
# Niente Render Postgres: quello gratuito scade dopo 30 giorni. Contesto di build = cartella principale della repo.

# API: come apps/api/Dockerfile (Debian bookworm, come l'immagine di postgres qui sotto, per node e sharp)
FROM node:22-bookworm-slim AS build
WORKDIR /app
COPY apps/api/package*.json ./
RUN npm ci
COPY apps/api/tsconfig.json ./
COPY apps/api/src ./src
RUN npm run build && npm prune --omit=dev

FROM node:22-bookworm-slim AS node

# pg_dump della VM e psql qui hanno la stessa versione (postgres:16 in deploy/compose.yml)
FROM postgres:16-bookworm
RUN apt-get update \
 && apt-get install -y --no-install-recommends rclone python3-cryptography ca-certificates libstdc++6 \
 && rm -rf /var/lib/apt/lists/*
COPY --from=node /usr/local/bin/node /usr/local/bin/node
WORKDIR /app
ENV NODE_ENV=production PORT=4000 UPLOAD_DIR=/var/lib/dressit/uploads PGDATA=/tmp/pgdata
COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/dist ./dist
COPY apps/api/package.json ./
COPY apps/api/migrations ./migrations
# gli stessi script del backup della VM: restore-db e restore-uploads
COPY deploy/backup/backup.sh deploy/backup/fernet_stream.py /opt/backup/
COPY deploy/render/avvio.sh /opt/render/avvio.sh
RUN chmod 755 /opt/backup/backup.sh /opt/render/avvio.sh \
 && mkdir -p /var/lib/dressit/uploads \
 && chown -R postgres:postgres /var/lib/dressit
USER postgres
EXPOSE 4000
CMD ["/opt/render/avvio.sh"]
