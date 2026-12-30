# Relancer la démonstration chez soi

Ce guide explique comment installer le démonstrateur du livrable 2 sur sa machine, puis rejouer les tests T-11 à T-14.

Il a été écrit à partir du labo de Lamia (`lamia-vm-01`). Il n'a pas encore été suivi du début à la fin sur une autre machine : si une étape bloque, notez-la pour que nous corrigions le guide.

## 1. Ce qu'il faut

- Linux, avec Docker et Docker Compose V2
- 8 Go de mémoire et 60 Go de disque libre
- `openssl` et `patch`
- Le kit du labo fourni par l'école (`culinova-mspr-lab-distribution-v1`). Il n'est pas dans ce dépôt : chacun prend sa copie.

Utilisez une copie neuve du kit. La démonstration change le mot de passe de la base et supprime des lignes pour un test.

## 2. Copier nos fichiers dans le labo

Adaptez les deux chemins, puis gardez le même terminal pour toute la suite.

```bash
DEPOT="$HOME/MSPR-EPSI"
LAB="$HOME/CULINOVA/culinova-mspr-lab-distribution-v1"

cd "$LAB"
cp -r "$DEPOT/02-plateforme-securisee/tp-l2" .
cp "$DEPOT/02-plateforme-securisee/compose.override.yaml" .
cp "$DEPOT/02-plateforme-securisee/compose.secrets.yaml" .

mkdir -p monitoring/grafana/provisioning/alerting
cp tp-l2/grafana/alerting/*.yaml monitoring/grafana/provisioning/alerting/
cp tp-l2/grafana/datasources/*.yaml monitoring/grafana/provisioning/datasources/
```

Ports fermés au réseau (test T-09) : rien à faire. Le `compose.override.yaml` copié plus haut limite les 12 ports du labo à 127.0.0.1 avec `ports: !override`, sans modifier le `compose.yaml` du kit. Il faut Docker Compose 2.24.4 ou plus récent :

```bash
docker compose version
```

Après le premier démarrage (partie 4), vérifiez les ports. Aucune ligne ne doit afficher `TOUTES` :

```bash
./tp-l2/verif_ports.sh
sudo ss -tlnp | grep docker-proxy
```

Depuis Windows, ouvrez les pages du labo par un tunnel SSH, par exemple `ssh -p <port SSH redirigé> -L 3000:127.0.0.1:3000 -L 8025:127.0.0.1:8025 <utilisateur>@127.0.0.1`. Dans VirtualBox, seule la redirection SSH reste utile.

L'ancien correctif `02_diff_compose.txt` (22/11) reste dans les preuves, mais il ne sert plus : il ne couvrait ni Grafana (3000) ni Loki (3100).

Ouvrez ensuite `tp-l2/config.sh` et adaptez les chemins `LAB` et `PREUVES`.

## 3. Préparer le fichier .env

```bash
cp .env.example .env
chmod 600 .env
echo 'COMPOSE_FILE=compose.yaml:compose.override.yaml:compose.secrets.yaml' >> .env
echo 'COMPOSE_PROFILES=core,observability' >> .env
```

Ce fichier reste sur votre machine. Il ne va jamais dans Git.

## 4. Premier démarrage et création du coffre

À faire une seule fois. Le labo démarre d'abord avec le mot de passe du kit.

```bash
docker compose up -d
docker compose ps
```

Attendez que `postgres` soit `healthy`, puis créez le coffre OpenBao :

```bash
source tp-l2/config.sh
mkdir -p "$CLES" && chmod 700 "$CLES"
docker compose exec -T openbao bao operator init -key-shares=1 -key-threshold=1 > "$CLES/init.txt"
chmod 600 "$CLES/init.txt"

bash tp-l2/coffre-ouvrir.sh
bash tp-l2/coffre-preparer.sh
bash tp-l2/secrets-generer.sh
```

Ne relancez pas la commande `init` : elle écraserait `init.txt`, et le coffre ne pourrait plus être ouvert. Le dossier `~/coffre-cles` ne se partage pas et ne se met pas en capture.

Retirez l'ancien mot de passe du `.env` :

```bash
sed -i 's/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=/' .env
```

Donnez à Grafana le droit de lire la table surveillée :

```bash
docker compose exec -T postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"' <<'SQL'
GRANT USAGE ON SCHEMA source TO grafana_lecture;
GRANT SELECT ON source.purchase_order_line TO grafana_lecture;
SQL
```

## 5. Démarrer le labo

C'est la commande à utiliser à chaque fois, aussi après un redémarrage de la machine :

```bash
bash tp-l2/demarrer.sh
curl -s http://localhost:8000/health
```

Résultat attendu : `{"status":"ok","database":1}`. Si l'API ne répond pas tout de suite, attendez quelques secondes.

| Service | Adresse |
|---|---|
| API | http://localhost:8000/docs |
| Grafana | http://localhost:3000 |
| Mailpit (boîte mail de test) | http://localhost:8025 |
| Prometheus | http://localhost:9090 |

Si la mémoire manque et que Keycloak tourne : `docker compose stop keycloak`.

## 6. Rejouer les tests

### T-13 : les secrets

```bash
bash tp-l2/test_secrets.sh
```

Attendu : l'ancien mot de passe est refusé, le nouveau fonctionne, 0 mot de passe PostgreSQL dans `.env`, et OpenBao refuse à Grafana le secret de PostgreSQL.

### T-14 : la restauration

```bash
bash tp-l2/sauvegarde.sh
bash tp-l2/test_restauration.sh
```

Attendu : `RÉSULTAT : 0 différence. La restauration est complète.` et `code 0` avec `echo "code $?"`. Le script renvoie 4 s'il trouve une différence. Le schéma de test `tp_test` n'est pas comparé.

Le dossier `~/sauvegardes-labo` contient une copie de la base : il ne va pas dans Git. `sauvegarde.sh` garde 7 jours de sauvegardes et n'efface les plus anciennes qu'après une nouvelle sauvegarde vérifiée.

Pour lancer la sauvegarde chaque jour à 12 h 30, ajoutez cette ligne avec `crontab -e` (le chemin doit être le même que `LAB` dans `tp-l2/config.sh`) :

```
30 12 * * * bash "$HOME/CULINOVA/culinova-mspr-lab-distribution-v1/tp-l2/sauvegarde.sh" >> "$HOME/sauvegardes-labo/cron.log" 2>&1
```

### T-14 bis : la copie hors de la VM

Copiez la dernière sauvegarde et son fichier `.sha256` hors de la VM (par exemple avec `scp` vers l'hôte), vérifiez l'empreinte de l'autre côté, puis ramenez la copie dans la VM et testez-la :

```bash
bash tp-l2/test_restauration.sh ~/depuis-hote/pg_dumpall_AAAA-MM-JJ_HHMM.sql.gz; echo "code $?"
```

Le fichier `.sha256` doit être à côté du `.sql.gz`. Attendu : `code 0`.

### T-04 : le contrôle qui bloque la publication

```bash
bash tp-l2/controle_unicite.sh && echo PUBLICATION LANCEE; echo "code $?"
```

Attendu : `PUBLICATION BLOQUÉE : 4 product_master_id en double`, `code 3`, et pas de `PUBLICATION LANCEE`.

### T-11 : l'alerte sur les données Achats

Faites une sauvegarde avant (`bash tp-l2/sauvegarde.sh`). Retirez ensuite environ 20 % des lignes, qui sont gardées dans une table à part :

```bash
docker compose exec -T postgres sh -c 'psql -v ON_ERROR_STOP=1 --single-transaction -U "$POSTGRES_USER" -d "$POSTGRES_DB"' <<'SQL'
CREATE SCHEMA IF NOT EXISTS tp_test;
CREATE TABLE tp_test.lignes_retirees (LIKE source.purchase_order_line);
WITH r AS (
  DELETE FROM source.purchase_order_line WHERE random() < 0.2 RETURNING *
)
INSERT INTO tp_test.lignes_retirees SELECT * FROM r;
SELECT count(*) FROM source.purchase_order_line;
SQL
```

Le nombre de lignes passe sous le seuil de 135 000 (150 000 lignes au départ). Après 2 à 3 minutes, un mail `FIRING` arrive dans Mailpit.

Remettez les lignes :

```bash
docker compose exec -T postgres sh -c 'psql -v ON_ERROR_STOP=1 --single-transaction -U "$POSTGRES_USER" -d "$POSTGRES_DB"' <<'SQL'
INSERT INTO source.purchase_order_line SELECT * FROM tp_test.lignes_retirees;
DROP SCHEMA tp_test CASCADE;
SELECT count(*) FROM source.purchase_order_line;
SQL
```

Attendu : 150 000 lignes, puis un mail `RESOLVED`.

### T-12 : l'alerte sur un service arrêté

```bash
docker compose stop api
```

Attendez le mail `FIRING`, puis relancez l'API et attendez le mail `RESOLVED` :

```bash
docker compose start api
```

## 7. Arrêter le labo

```bash
./scripts/stop.sh
```

N'utilisez pas `docker compose down -v` : cette commande efface la base et le coffre.

## 8. Limite connue

Le mot de passe d'origine est écrit dans le fichier `dbt/profiles.yml` du kit. Après le changement de mot de passe, `scripts/run-dbt.sh` risque donc de ne plus pouvoir se connecter. Nous ne l'avons pas testé.
