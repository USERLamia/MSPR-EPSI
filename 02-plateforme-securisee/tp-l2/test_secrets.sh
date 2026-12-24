#!/usr/bin/env bash
# Test T-13 : les mots de passe ne sont plus ceux du dépôt public,
# et chaque service ne lit que ses propres secrets. N'affiche AUCUN mot de passe.
set -uo pipefail
source "$(dirname "$0")/config.sh"
cd "$LAB"
PGU=$(docker compose exec -T postgres sh -c 'printf %s "$POSTGRES_USER"')
DB=$(docker compose exec -T postgres sh -c 'printf %s "$POSTGRES_DB"')
ROOT=$(awk '/Initial Root Token:/ {print $4}' "$CLES/init.txt")
TOKEN=$(cat "$CLES/token-deploiement")
# On se connecte "de l'extérieur", par le port 5432 ouvert sur 127.0.0.1 (comme un vrai client).
connexion() { docker run --rm --network host -e PGPASSWORD="$1" postgres:16-alpine psql -h 127.0.0.1 -p 5432 -U "$PGU" -d "$DB" -c "select 1" > /dev/null 2>&1; }

echo "== 1. L'ancien mot de passe (celui du fichier public .env.example) est-il refusé ?"
ANCIEN=$(grep -E '^POSTGRES_PASSWORD=' .env.example | cut -d= -f2- | tr -d '"')   # À ADAPTER si le nom diffère
if connexion "$ANCIEN"; then echo "   NON : il marche encore -> test en échec"; else echo "   OUI : il est refusé"; fi

echo "== 2. Le nouveau mot de passe, lu dans OpenBao, fonctionne-t-il ?"
NOUVEAU=$(docker compose exec -T -e BAO_TOKEN="$TOKEN" openbao bao kv get -field=password culinova/postgres)
if connexion "$NOUVEAU"; then echo "   OUI"; else echo "   NON -> test en échec"; fi

echo "== 3. Nombre de mots de passe PostgreSQL encore écrits dans .env (attendu : 0)"
echo "   $(grep -cE '^POSTGRES_PASSWORD=.+' .env)"

echo "== 4. Avec le jeton de Grafana, peut-on lire le secret de PostgreSQL ? (attendu : refus)"
TG=$(docker compose exec -T -e BAO_TOKEN="$ROOT" openbao bao token create -policy=grafana -ttl=10m -field=token)
REPONSE=$(docker compose exec -T -e BAO_TOKEN="$TG" openbao bao kv get culinova/postgres 2>&1)
if echo "$REPONSE" | grep -q "permission denied"; then
  echo "   REFUSÉ par OpenBao : c'est le résultat attendu"
else
  echo "   AUTORISÉ -> test en échec"
fi
echo "   Et son propre secret ? Compte lu : $(docker compose exec -T -e BAO_TOKEN="$TG" openbao bao kv get -field=user culinova/grafana-lecture)"

echo "== 5. Les 5 dernières demandes notées dans le journal d'audit d'OpenBao"
docker compose exec -T openbao cat /openbao/logs/audit.log | grep -o '"path":"[^"]*"' | tail -n 5

echo "== 6. Mots de passe encore écrits dans keycloak/realm-export.json (étape bonus)"
echo "   $(grep -c '"type" *: *"password"' keycloak/realm-export.json 2>/dev/null || echo 'fichier non trouvé')"
