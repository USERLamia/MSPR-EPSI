"""L5 : tableau de bord de pilotage, régénéré sans saisie à la main.

Lit les vues pilotage.v_kpi_labo et pilotage.v_previa_segments (créées par
l5_kpi.sql), le résultat du test de sobriété (resultats/sobriete.csv) et les
chiffres des annexes (A6, A11), puis écrit un fichier HTML autonome.

Lancement, depuis le dossier du labo :
  docker compose --profile tools run --rm toolbox python preuves/L5/l5_tableau_de_bord.py
"""
import csv
import html
import os
from datetime import datetime
from pathlib import Path

import psycopg

RACINE = Path(os.environ.get("RACINE_LABO", "/workspace"))
SORTIE = RACINE / "preuves" / "L5" / "resultats"

# Chiffres des annexes : (famille, indicateur, valeur affichée, cible, état, pour qui, source)
ANNEXES = [
    ("Qualité de service", "Jours ouvrés où le reporting Achats est disponible avant 07:30", "91 %", "95 % (à confirmer)", "Non atteint", "Achats", "A11, section 3"),
    ("Qualité de service", "Jobs critiques réussis sans relance manuelle", "96,8 %", "98 % ou plus", "Non atteint", "Exploitation SI", "A6, section 5"),
    ("Qualité de service", "Temps médian d'acquittement des alertes", "38 min", "30 min", "Non atteint", "Exploitation SI", "A6, section 5"),
    ("Coût", "Coût technique mensuel", "21 840 €", "Pas plus vite que l'activité", "À suivre", "Finance", "A11, section 1"),
    ("Coût", "Coût pour 1 000 exécutions", "1 761 € (1 615 € en avril)", "Stable ou en baisse", "Non atteint", "Finance", "Calcul sur A11, section 1"),
    ("Coût", "Part des coûts attribuée à un usage", "57 %", "80 % (hypothèse)", "Non atteint", "FinOps", "A11, section 4"),
    ("Expérience utilisateur", "Tickets « données incohérentes » par mois", "34", "En baisse chaque mois", "À suivre", "Achats", "A11, section 5"),
    ("Expérience utilisateur", "Satisfaction des utilisateurs BI", "3,6 / 5", "4 ou plus (hypothèse)", "Non atteint", "Tous les métiers", "A11, section 5"),
    ("Expérience utilisateur", "Rapports prioritaires avec revue d'accessibilité", "9 sur 25", "100 % des nouveaux (WCAG 2.1 AA)", "Non atteint", "Utilisateurs", "A11, section 5"),
    ("Sobriété", "Émissions estimées de la plateforme", "0,62 tCO2e / mois (± 40 %)", "En baisse", "Non atteint", "RSE", "A11, sections 1 et 6"),
    ("Sobriété", "Historique non relu depuis plus d'un an", "0,81 To", "Archivé sur stockage froid", "Non atteint", "RSE, FinOps", "A11, section 7"),
]

MOIS = ["avr.", "mai", "juin", "juil.", "août", "sept."]
COUT = [17600, 18100, 18900, 19800, 20700, 21840]          # A11, section 1
EXECUTIONS = [10900, 11150, 11420, 11760, 12080, 12400]     # A11, section 1

SYMBOLE = {"Atteint": "✔", "Non atteint": "✖", "À suivre": "◆"}
CLASSE = {"Atteint": "ok", "Non atteint": "ko", "À suivre": "suivi"}


def fr(x, d=0):
    return f"{x:,.{d}f}".replace(",", " ").replace(".", ",")


def lire_vues():
    with psycopg.connect(os.environ["DATABASE_URL"]) as con:
        kpi = con.execute("SELECT famille, indicateur, valeur, unite, cible, sens "
                          "FROM pilotage.v_kpi_labo ORDER BY ordre").fetchall()
        seg = con.execute("SELECT axe, segment, predictions, erreur_mediane_pct, dans_intervalle_pct, acceptees_pct "
                          "FROM pilotage.v_previa_segments ORDER BY axe, segment").fetchall()
    return kpi, seg


def etat_labo(valeur, cible, sens):
    if cible is None or sens == "info":
        return "À suivre"
    ok = valeur >= cible if sens == "max" else valeur <= cible
    return "Atteint" if ok else "Non atteint"


def svg_courbe(valeurs, etiquettes, titre):
    l, h, m = 520, 200, 40
    vmin, vmax = min(valeurs) * 0.95, max(valeurs) * 1.03
    xs = [m + i * (l - 2 * m) / (len(valeurs) - 1) for i in range(len(valeurs))]
    ys = [h - m - (v - vmin) / (vmax - vmin) * (h - 2 * m) for v in valeurs]
    pts = " ".join(f"{x:.0f},{y:.0f}" for x, y in zip(xs, ys))
    out = [f'<svg viewBox="0 0 {l} {h}" role="img" aria-label="{html.escape(titre)}">',
           f'<polyline points="{pts}" fill="none" stroke="var(--accent)" stroke-width="2.5"/>']
    for x, y, v, e in zip(xs, ys, valeurs, etiquettes):
        out.append(f'<circle cx="{x:.0f}" cy="{y:.0f}" r="4" fill="var(--accent)"/>')
        out.append(f'<text x="{x:.0f}" y="{y-10:.0f}" text-anchor="middle" class="val">{fr(v)} €</text>')
        out.append(f'<text x="{x:.0f}" y="{h-12}" text-anchor="middle" class="lab">{e}</text>')
    out.append("</svg>")
    return "".join(out)


def svg_barres(lignes, titre):
    l, hb = 520, 30
    h = 20 + hb * len(lignes)
    vmax = max(v for _, v in lignes) * 1.15
    out = [f'<svg viewBox="0 0 {l} {h}" role="img" aria-label="{html.escape(titre)}">']
    for i, (lab, v) in enumerate(lignes):
        y = 10 + i * hb
        w = (l - 220) * v / vmax
        out.append(f'<text x="160" y="{y+18}" text-anchor="end" class="lab">{html.escape(lab)}</text>')
        out.append(f'<rect x="170" y="{y+4}" width="{w:.0f}" height="{hb-10}" rx="3" fill="var(--accent)"/>')
        out.append(f'<text x="{176+w:.0f}" y="{y+18}" class="val">{fr(v, 1)} %</text>')
    out.append("</svg>")
    return "".join(out)


def main():
    kpi, seg = lire_vues()
    date = datetime.now()

    # Sauvegarde des chiffres lus, pour la preuve
    with open(SORTIE / f"kpi_labo_{date:%Y-%m-%d}.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["famille", "indicateur", "valeur", "unite", "cible", "sens"])
        w.writerows(kpi)
    with open(SORTIE / f"previa_segments_{date:%Y-%m-%d}.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["axe", "segment", "predictions", "erreur_mediane_pct", "dans_intervalle_pct", "acceptees_pct"])
        w.writerows(seg)

    sobriete = []
    if (SORTIE / "sobriete.csv").exists():
        with open(SORTIE / "sobriete.csv", encoding="utf-8") as f:
            sobriete = list(csv.reader(f))[1:]

    lignes = list(ANNEXES)
    for famille, ind, val, unite, cible, sens in kpi:
        v = float(val)
        brut = str(val).rstrip("0").rstrip(".") if "." in str(val) else str(val)
        aff = f"{brut.replace('.', ',')} {unite}"
        if cible is None:
            cib = ""
        elif sens == "max" and float(cible) == 100:
            cib = "100 %"
        elif sens == "min" and float(cible) == 0:
            cib = f"0 {unite}" if unite == "%" else "0"
        else:
            cib = f"{'au plus' if sens == 'min' else 'au moins'} {fr(float(cible))} {unite}"
        lignes.append((famille if famille == "PREVIA" else "Qualité des données (labo)", ind, aff,
                       cib or ("Information" if sens == "info" else "À fixer par type de site"),
                       etat_labo(v, None if cible is None else float(cible), sens), "Data Office" if famille != "PREVIA" else "Opérations, Data Office",
                       "Labo, vue pilotage.v_kpi_labo"))

    k = {ind: float(val) for _, ind, val, *_ in kpi}
    cartes = [
        ("Reporting Achats avant 07:30", "91 %", "Cible 95 % · A11"),
        ("Coût technique mensuel", "21 840 €", "+24 % depuis avril · A11"),
        ("Coût pour 1 000 exécutions", "1 761 €", "1 615 € en avril · A11"),
        ("Émissions estimées", "0,62 tCO2e", "par mois, ± 40 % · A11"),
        ("Identifiant produit unique (RQ-01)", f"{fr(k.get('RQ-01 Identifiant produit unique', 0), 2)} %", "Cible 100 % · labo"),
        ("Erreur médiane PREVIA", f"{fr(k.get('Erreur médiane des recommandations', 0), 1)} %", "Labo, 35 000 prédictions"),
    ]

    NOMS = {"SANTE": "Santé", "ENSEIGNEMENT": "Enseignement", "ENTREPRISE": "Entreprise"}
    seg_type = [(NOMS.get(s[1], s[1]), float(s[3])) for s in seg if s[0] == "Type de site"]
    seg_fra = [(s[1], float(s[3])) for s in seg if s[0] == "Fraîcheur des données"]

    def ligne_tableau(l):
        famille, ind, val, cib, etat, qui, src = l
        return (f"<tr><td>{html.escape(famille)}</td><th scope='row'>{html.escape(ind)}</th><td>{html.escape(val)}</td>"
                f"<td>{html.escape(cib)}</td><td class='etat {CLASSE[etat]}'>{SYMBOLE[etat]} {etat}</td>"
                f"<td>{html.escape(qui)}</td><td>{html.escape(src)}</td></tr>")

    page = f"""<!DOCTYPE html>
<html lang="fr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Tableau de bord Data Trust, CULINOVA</title>
<style>
:root {{ --fond:#FFFFFF; --texte:#222831; --doux:#5B6573; --ligne:#CFD4DA; --carte:#F6F8FA; --accent:#1E3A5F;
        --ok:#2E7D5B; --ko:#B4442F; --suivi:#8A6D1F; }}
@media (prefers-color-scheme: dark) {{
  :root {{ --fond:#14181D; --texte:#E8ECF0; --doux:#A8B1BC; --ligne:#38414B; --carte:#1D232A; --accent:#7FA7D6;
          --ok:#6CC59B; --ko:#F08C78; --suivi:#E2C46A; }} }}
body {{ font-family: Inter, Arial, sans-serif; background:var(--fond); color:var(--texte); margin:0; padding:24px; line-height:1.45; }}
main {{ max-width:1100px; margin:auto; }}
h1 {{ font-size:1.5rem; margin:0 0 4px; }} h2 {{ font-size:1.1rem; margin:28px 0 10px; }}
.sous {{ color:var(--doux); font-size:.9rem; }}
.cartes {{ display:grid; grid-template-columns:repeat(auto-fit,minmax(170px,1fr)); gap:12px; margin-top:18px; }}
.carte {{ background:var(--carte); border:1px solid var(--ligne); border-radius:8px; padding:12px; }}
.carte .t {{ font-size:.8rem; color:var(--doux); }} .carte .v {{ font-size:1.5rem; font-weight:700; margin:4px 0; }}
.carte .s {{ font-size:.75rem; color:var(--doux); }}
.graph {{ display:grid; grid-template-columns:repeat(auto-fit,minmax(320px,1fr)); gap:16px; }}
figure {{ margin:0; background:var(--carte); border:1px solid var(--ligne); border-radius:8px; padding:12px; }}
figcaption {{ font-size:.85rem; font-weight:600; margin-bottom:6px; }}
svg {{ width:100%; height:auto; }} svg .lab {{ fill:var(--doux); font-size:12px; }} svg .val {{ fill:var(--texte); font-size:12px; font-weight:600; }}
table {{ border-collapse:collapse; width:100%; font-size:.82rem; }}
th, td {{ border:1px solid var(--ligne); padding:6px 8px; text-align:left; vertical-align:top; }}
thead th {{ background:var(--carte); }} tbody th {{ font-weight:500; }}
.etat {{ font-weight:600; white-space:nowrap; }} .ok {{ color:var(--ok); }} .ko {{ color:var(--ko); }} .suivi {{ color:var(--suivi); }}
footer {{ margin-top:24px; font-size:.78rem; color:var(--doux); }}
</style></head>
<body><main>
<h1>Tableau de bord Data Trust : reporting Achats, coûts, sobriété et PREVIA</h1>
<p class="sous">Régénéré le {date:%d/%m/%Y à %H:%M} par preuves/L5/l5_tableau_de_bord.py. Chiffres du labo : données fictives du kit. Chiffres des annexes : septembre 2026.</p>

<section class="cartes" aria-label="Indicateurs clés">
{''.join(f'<div class="carte"><div class="t">{html.escape(t)}</div><div class="v">{html.escape(v)}</div><div class="s">{html.escape(s)}</div></div>' for t, v, s in cartes)}
</section>

<h2>Évolutions et PREVIA</h2>
<div class="graph">
<figure><figcaption>Coût technique mensuel, avril à septembre 2026 (A11, section 1)</figcaption>
{svg_courbe(COUT, MOIS, "Coût technique mensuel de 17 600 euros en avril à 21 840 euros en septembre 2026")}
<p class="sous">Exécutions : {fr(EXECUTIONS[0])} en avril, {fr(EXECUTIONS[-1])} en septembre (+{fr(100*(EXECUTIONS[-1]/EXECUTIONS[0]-1))} %). Le coût augmente plus vite (+{fr(100*(COUT[-1]/COUT[0]-1))} %).</p></figure>
<figure><figcaption>PREVIA : erreur médiane par type de site (labo)</figcaption>
{svg_barres(seg_type, "Erreur médiane de PREVIA par type de site")}
<figcaption>PREVIA : erreur médiane selon la fraîcheur des données (labo)</figcaption>
{svg_barres(seg_fra, "Erreur médiane de PREVIA selon la fraîcheur des données")}</figure>
</div>

<h2>Action de sobriété testée : historique LegacyBuy archivé en Parquet</h2>
<table><thead><tr><th scope="col">Mesure</th><th scope="col">Avant (CSV)</th><th scope="col">Après (Parquet)</th><th scope="col">Gain</th></tr></thead>
<tbody>{''.join(f'<tr><th scope="row">{html.escape(a)}</th><td>{html.escape(b)}</td><td>{html.escape(c)}</td><td>{html.escape(d)}</td></tr>' for a, b, c, d in sobriete) or '<tr><td colspan="4">Lancer d’abord l5_sobriete.py</td></tr>'}</tbody></table>

<h2>Tous les indicateurs ({len(lignes)})</h2>
<table><thead><tr><th scope="col">Famille</th><th scope="col">Indicateur</th><th scope="col">Valeur</th><th scope="col">Cible</th><th scope="col">État</th><th scope="col">Pour qui</th><th scope="col">Source</th></tr></thead>
<tbody>{''.join(ligne_tableau(l) for l in lignes)}</tbody></table>

<footer>L'état est écrit en toutes lettres avec un symbole (✔ atteint, ✖ non atteint, ◆ à suivre), pas seulement en couleur.
Les émissions sont des estimations (± 40 % pour la plateforme, CodeCarbon pour le labo) : elles servent à comparer, pas à faire un bilan carbone.</footer>
</main></body></html>
"""
    chemin = SORTIE / "tableau_de_bord.html"
    chemin.write_text(page, encoding="utf-8")
    print(f"Tableau de bord écrit : preuves/L5/resultats/{chemin.name} ({len(lignes)} indicateurs)")
    for famille, ind, val, unite, cible, sens in kpi:
        print(f"  {ind:<50} {val} {unite}")


if __name__ == "__main__":
    main()
