#!/usr/bin/env bash
# Liste les ports publies par le labo : service, adresse d'ecoute, port VM -> port conteneur
cd "$(dirname "$0")/.."
echo "Ports publies - $(date '+%F %T %Z')"
docker compose --profile "*" config --format json | python3 -c "
import json, sys
d = json.load(sys.stdin)
for nom, s in sorted(d['services'].items()):
    for p in s.get('ports', []):
        print(nom, p.get('host_ip', 'TOUTES'), p.get('published'), '->', p.get('target'))
"
