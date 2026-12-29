"""L5 : action de sobriété testée (test T-06).

Archive l'historique LegacyBuy du labo en Parquet compressé (ZSTD), puis rejoue
20 fois la même analyse sur le CSV d'origine et sur le Parquet, en mesurant la
place, le temps et une estimation des émissions avec CodeCarbon (mode hors
ligne, facteur d'émission de la France).

Lancement, depuis le dossier du labo :
  docker compose --profile tools run --rm toolbox python preuves/L5/l5_sobriete.py
"""
import csv
import hashlib
import logging
import os
import time
import warnings
from datetime import datetime
from pathlib import Path

import duckdb
from codecarbon import OfflineEmissionsTracker

logging.getLogger("codecarbon").setLevel(logging.ERROR)
warnings.filterwarnings("ignore")


def fr(x, d=2):
    """Nombre au format français : 229 635 231,56"""
    return f"{x:,.{d}f}".replace(",", " ").replace(".", ",")

RACINE = Path(os.environ.get("RACINE_LABO", "/workspace"))
CSV = RACINE / "datasets" / "source" / "legacybuy_history.csv"
SORTIE = RACINE / "preuves" / "L5" / "resultats"
TRAVAIL = RACINE / "preuves" / "L5" / "travail"
PARQUET = TRAVAIL / "legacybuy_history.parquet"
REPETITIONS = 20
CON = duckdb.connect()

ANALYSE = """
SELECT legacy_supplier_id, year(CAST(transaction_date AS DATE)) AS annee,
       count(*) AS lignes, round(sum(amount), 2) AS montant
FROM {source}
GROUP BY 1, 2 ORDER BY 1, 2
"""


def mesurer(nom, source):
    """Rejoue l'analyse REPETITIONS fois et renvoie durée, émissions et résultat."""
    tracker = OfflineEmissionsTracker(
        country_iso_code="FRA", project_name=f"l5-{nom}", save_to_file=False,
        log_level="error", measure_power_secs=1,
    )
    tracker.start()
    debut = time.perf_counter()
    for _ in range(REPETITIONS):
        lignes = CON.execute(ANALYSE.format(source=source)).fetchall()
    duree = time.perf_counter() - debut
    emissions_kg = tracker.stop() or 0.0
    return duree, emissions_kg, lignes


def empreinte(lignes):
    return hashlib.sha256(repr(lignes).encode()).hexdigest()[:16]


def gain(avant, apres):
    return 100 * (avant - apres) / avant if avant else 0.0


def main():
    SORTIE.mkdir(parents=True, exist_ok=True)
    TRAVAIL.mkdir(parents=True, exist_ok=True)
    if PARQUET.exists():
        PARQUET.unlink()

    # 1. Archivage en Parquet compressé
    debut = time.perf_counter()
    CON.execute(f"COPY (SELECT * FROM read_csv_auto('{CSV}', header=true)) "
               f"TO '{PARQUET}' (FORMAT PARQUET, COMPRESSION ZSTD)")
    duree_conversion = time.perf_counter() - debut
    taille_csv = CSV.stat().st_size
    taille_parquet = PARQUET.stat().st_size
    nb_lignes = CON.execute(f"SELECT count(*) FROM '{PARQUET}'").fetchall()[0][0]

    # 2. Même analyse, avant et après
    t_csv, e_csv, r_csv = mesurer("csv", f"read_csv_auto('{CSV}', header=true)")
    t_pq, e_pq, r_pq = mesurer("parquet", f"'{PARQUET}'")

    total_csv = sum(l[3] for l in r_csv)
    total_pq = sum(l[3] for l in r_pq)
    identique = r_csv == r_pq

    lignes_resultat = [
        ("Taille de l'historique LegacyBuy", f"{fr(taille_csv/1e6)} Mo", f"{fr(taille_parquet/1e6)} Mo",
         f"{fr(gain(taille_csv, taille_parquet), 1)} %"),
        (f"Même analyse rejouée {REPETITIONS} fois", f"{fr(t_csv)} s", f"{fr(t_pq)} s",
         f"{fr(gain(t_csv, t_pq), 1)} %"),
        (f"Émissions estimées de ces {REPETITIONS} analyses", f"{fr(e_csv*1e6, 3)} mg CO2e",
         f"{fr(e_pq*1e6, 3)} mg CO2e", f"{fr(gain(e_csv, e_pq), 1)} %"),
        ("Résultat de l'analyse", f"{len(r_csv)} groupes ; total {fr(total_csv)}",
         f"{len(r_pq)} groupes ; total {fr(total_pq)}", "Identique" if identique else "DIFFÉRENT"),
    ]

    rapport = [
        f"== Test de sobriété du {datetime.now():%d/%m/%Y %H:%M:%S} ==",
        f"Fichier : datasets/source/legacybuy_history.csv ({nb_lignes} lignes)",
        f"Conversion en Parquet ZSTD : {fr(duree_conversion)} s",
        "",
        f"{'Mesure':<44} | {'Avant (CSV)':<32} | {'Après (Parquet)':<32} | Gain",
    ]
    for m, a, b, g in lignes_resultat:
        rapport.append(f"{m:<44} | {a:<32} | {b:<32} | {g}")
    rapport += [
        "",
        f"Empreinte du résultat CSV     : {empreinte(r_csv)}",
        f"Empreinte du résultat Parquet : {empreinte(r_pq)}",
        "Émissions : estimation CodeCarbon hors ligne (France), utile pour comparer avant et après,",
        "pas pour faire un bilan carbone.",
    ]
    texte = "\n".join(rapport)
    print(texte)
    (SORTIE / "sobriete.txt").write_text(texte + "\n", encoding="utf-8")

    with open(SORTIE / "sobriete.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["mesure", "avant", "apres", "gain"])
        w.writerows(lignes_resultat)

    if not identique:
        raise SystemExit("ATTENTION : les résultats avant et après sont différents.")


if __name__ == "__main__":
    os.environ.setdefault("CODECARBON_LOG_LEVEL", "error")
    main()
