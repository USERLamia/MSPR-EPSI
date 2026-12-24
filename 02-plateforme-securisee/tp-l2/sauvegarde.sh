#!/usr/bin/env bash
# Sauvegarde de TOUTES les bases PostgreSQL du labo vers un dossier hors de la VM.
# Action A-48, constat C-48, risque R-06.
set -euo pipefail
source "$(dirname "$0")/config.sh"
cd "$LAB"
mkdir -p "$DEST"
FICHIER="$DEST/pg_dumpall_$(date +%F_%H%M).sql.gz"
docker compose exec -T postgres sh -c 'pg_dumpall -U "$POSTGRES_USER"' | gzip > "$FICHIER"
sha256sum "$FICHIER" > "$FICHIER.sha256"
find "$DEST" -name 'pg_dumpall_*' -mtime +7 -delete   # on garde 7 jours de sauvegardes
echo "$(date '+%F %T') sauvegarde OK : $FICHIER ($(du -h "$FICHIER" | cut -f1))" | tee -a "$DEST/journal_sauvegardes.txt"
