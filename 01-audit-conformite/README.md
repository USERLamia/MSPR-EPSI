# Carte 1.4 – Architecture, flux et supervision (Lamia)

Scripts de vérification des constats sur le labo. Ils sont en **lecture seule** : ils ne modifient rien.
Chaque script écrit sa preuve, datée, dans `preuves/audit/<ID>/`. Les mots de passe y sont masqués (`****`).

## Lancer

```bash
cd ~/Bureau/mspr/01-audit-conformite/scripts
./lancer_tous.sh                 # tous les constats + résumé
./L-01_flux_incomplet_succes.sh  # un seul constat
```

Pour une preuve complète, démarrer avant : `./scripts/start-observability.sh` (Prometheus) et le profil orchestration (Prefect).

## Constat → script → preuve

| Constat | Ce qu'on vérifie sur le labo | Script | Preuve | Résultat (16/11/2026, vérifié en direct par Lamia) |
|---|---|---|---|---|
| C-04 | Une alerte prévient-elle d'un reporting en retard ? | `C-04_supervision_fraicheur.sh` | `preuves/audit/C-04/` | Confirmé |
| L-01 | Un flux s'arrête-t-il quand des données manquent ? | `L-01_flux_incomplet_succes.sh` | `preuves/audit/L-01/` | Confirmé |
| L-02 | Taux de réussite des jobs, relances, alerte d'échec | `L-02_taux_reussite_jobs.sh` | `preuves/audit/L-02/` | Confirmé (50 % sur 2 exécutions, 1 échec 401 sans alerte) |
| L-03 | La fraîcheur du reporting est-elle mesurée ? | `L-03_fraicheur_reporting.sh` | `preuves/audit/L-03/` | Confirmé (mesure absente) |
| L-04 | Durée maximale et alerte sur la durée des traitements | `L-04_duree_traitements.sh` | `preuves/audit/L-04/` | Confirmé (contrôle absent) |
| L-05 | Un identifiant suit-il la donnée de la source à la BI ? | `L-05_identifiant_bout_en_bout.sh` | `preuves/audit/L-05/` | Confirmé |
| L-06 | Un rejeu crée-t-il des doublons ? | `L-06_rejeu_idempotent.sh` | `preuves/audit/L-06/` | Non reproduit |
| L-07 | Les alertes disent-elles quel flux est touché ? | `L-07_contexte_alertes.sh` | `preuves/audit/L-07/` | Confirmé |
| L-08 | Durées de conservation des journaux | `L-08_retention_journaux.sh` | `preuves/audit/L-08/` | Confirmé |
| L-09 | Les alertes sont-elles envoyées et prises en charge ? | `L-09_prise_en_charge_alertes.sh` | `preuves/audit/L-09/` | Confirmé (circuit absent) |
| L-10 | La documentation décrit-elle tous les services ? | `L-10_cartographie_a_jour.sh` | `preuves/audit/L-10/` | Confirmé |
| L-12 | Un écart de volume arrête-t-il le traitement ? | `L-12_controle_volumetrie.sh` | `preuves/audit/L-12/` | Confirmé (contrôle absent) |

## Lire une conclusion

- **CONFIRMÉ SUR LE LABO** : le problème se voit directement sur le labo.
- **CONFIRMÉ (moyen absent)** : le labo n'a même pas l'outil pour mesurer ou empêcher le problème ; le chiffre vient de l'annexe.
- **À INTERPRÉTER** : le script a trouvé quelque chose ; relire les lignes affichées avant de décider.
- **NON REPRODUIT / NON MESURABLE** : à noter tel quel ; le constat reste appuyé sur l'annexe citée.

Le labo est une copie simplifiée : chaque conclusion est à lire avec l'annexe citée en tête du script.
