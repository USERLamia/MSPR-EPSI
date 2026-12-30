#!/usr/bin/env bash
# Sauvegarde de TOUTES les bases PostgreSQL du labo vers un dossier hors du labo.
# Action A-48, constat C-48, risque R-06. Lancé chaque jour à 12 h 30 par cron.
# Version combinée (équipe) : base du dépôt + durée affichée (version d'Olive)
# + effacement des vieilles sauvegardes SEULEMENT après une nouvelle sauvegarde vérifiée.
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/config.sh"
cd "$LAB"
mkdir -p "$DEST"
GARDER_JOURS=7                                   # durée de conservation
FICHIER="$DEST/pg_dumpall_$(date +%F_%H%M).sql.gz"
trap 'rm -f "$FICHIER.partiel"' EXIT              # un export raté ne laisse pas de fichier

echo "Sauvegarde PostgreSQL - $(date '+%F %T %Z')"
DEBUT=$(date +%s)
# 1. On écrit d'abord dans un fichier temporaire : si l'export échoue, on ne garde rien de faux.
docker compose exec -T postgres sh -c 'pg_dumpall -U "$POSTGRES_USER"' | gzip > "$FICHIER.partiel"
FIN=$(date +%s)
# 2. Vérifications : le fichier n'est pas vide et le gzip est lisible.
test -s "$FICHIER.partiel"
gzip -t "$FICHIER.partiel"
mv "$FICHIER.partiel" "$FICHIER"
# 3. Empreinte, puis contrôle de l'empreinte.
(cd "$DEST" && sha256sum "$(basename "$FICHIER")" > "$(basename "$FICHIER").sha256" \
             && sha256sum -c --quiet "$(basename "$FICHIER").sha256")
echo "Fichier   : $FICHIER"
echo "Taille    : $(du -h "$FICHIER" | cut -f1)"
echo "Durée     : $((FIN - DEBUT)) s"
echo "Empreinte : $(cut -d' ' -f1 "$FICHIER.sha256")"
# 4. Seulement maintenant, on efface les sauvegardes de plus de 7 jours (et leurs empreintes).
#    Si une étape plus haut a échoué, le script s'est arrêté (set -e) et rien n'est effacé.
EFFACEES=$(find "$DEST" -maxdepth 1 -name 'pg_dumpall_*' -mtime +"$GARDER_JOURS" -print -delete | wc -l)
echo "Anciennes sauvegardes effacées : $EFFACEES fichier(s) de plus de $GARDER_JOURS jours"
echo "$(date '+%F %T') sauvegarde OK : $FICHIER ($(du -h "$FICHIER" | cut -f1), $((FIN - DEBUT)) s)" | tee -a "$DEST/journal_sauvegardes.txt"
