#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
python3 -m py_compile medewerkersnaam.py windows-account.py offboarding.py snapshots.py
bash -n verwerk-it-aanvragen.sh
bash -n koppel-testwerkplek.sh
sudo k3s kubectl exec -i deployment/hr-portaal -- php -l < index.php
sudo k3s kubectl exec -i deployment/hr-portaal -- php -l < offboarding.php

# Controleer de nieuwe launch-template en servermachtigingen zonder een werkplek te maken.
proef=$(sudo aws ec2 run-instances --region eu-central-1 --dry-run --count 1 \
    --launch-template 'LaunchTemplateName=hr-onboarding-financien,Version=1' \
    --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=hr-financien-proef},{Key=Functie,Value=Financien},{Key=Aanvraagnummer,Value=PROEF}]' 2>&1) || {
    [[ $proef == *'(DryRunOperation)'* ]] || { printf '%s\n' "$proef" >&2; exit 1; }
}
sudo flock -w 180 /run/hr-medewerkers.lock install -m 755 verwerk-it-aanvragen.sh medewerkersnaam.py windows-account.py offboarding.py snapshots.py koppel-testwerkplek.sh /usr/local/lib/hr-onboarding/
python3 -c 'import json; print(json.dumps({"data":{p:open(p,encoding="utf-8-sig").read() for p in ("index.php","offboarding.php")}}))' |
    sudo k3s kubectl patch configmap hr-portaal-login --type merge --patch-file /dev/stdin
sudo systemctl is-active hr-onboarding.timer hr-offboarding.timer
printf 'Financiele werkplekken en accounts kunnen nu automatisch worden verwerkt.\n'
