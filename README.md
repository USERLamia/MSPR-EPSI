# MSPR TPRE813 — CULINOVA « Mission Data Trust »

EPSI — RNCP 42317 Bloc 3 : Conduire la stratégie de mise en conformité des SI.

## Organisation du dépôt

| Dossier | Livrable | Compétences |
|---|---|---|
| `01-audit-conformite/` | Diagnostic de confiance, audit, plan de mise en maîtrise | C21, C23 |
| `02-plateforme-securisee/` | Démonstrateur technique sécurisé et supervisé (pipelines Prefect, dbt, Keycloak, monitoring, API) | C22, C27 |
| `03-gouvernance-donnees/` | Stratégie et dispositif de gouvernance des données | C25, C26, C28 |
| `04-resilience-pra/` | Dossier de résilience et test de reprise | C24, C27 |
| `05-pilotage-sobriete-ia/` | KPI, tableau de bord, Green IT, analyse PREVIA | C29, C30 |
| `06-soutenance/` | Support de soutenance | C21 à C30 |
| `preuves/` | Dossier de preuves (exports, résultats de tests, captures) | — |

## Branches

| Branche | Rôle |
|---|---|
| `main` | Version validée par l'équipe, rendue au jury |
| `audit-conformite` | Livrable 1 |
| `plateforme-securisee` | Livrable 2 |
| `gouvernance-donnees` | Livrable 3 |
| `resilience-pra` | Livrable 4 |
| `pilotage-sobriete-ia` | Livrable 5 |

Chaque membre travaille sur sa branche, puis ouvre une Pull Request vers `main`.

## Règles

- Ne **jamais** committer le fichier `.env` du labo (identifiants fictifs mais à protéger, cf. A12 §5).
- Pas de données réelles ni de secrets professionnels.
- Privilégier scripts, requêtes et configs aux captures d'écran (A12 §10 : reproductibilité).
