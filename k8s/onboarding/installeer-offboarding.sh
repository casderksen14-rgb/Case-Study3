#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
python3 -m py_compile offboarding.py
bash -n verwerk-it-aanvragen.sh
sudo k3s kubectl exec -i deployment/hr-portaal -- php -l < offboarding.php
sudo k3s kubectl exec -i deployment/hr-portaal -- php -l < index.php
sudo k3s kubectl exec -i deployment/mysql -- sh -c '
    export MYSQL_PWD="$MYSQL_ROOT_PASSWORD"
    exec mysql -u root "$MYSQL_DATABASE"
' < migratie.sql
# Laat een lopende onboarding eindigen voordat de scripts worden vervangen.
sudo systemctl stop hr-onboarding.timer
trap 'sudo systemctl start hr-onboarding.timer' EXIT
deadline=$((SECONDS + 180))
while [[ $(systemctl show hr-onboarding.service -p ActiveState --value) =~ ^(active|activating|deactivating)$ ]]; do
    [[ $SECONDS -lt $deadline ]] || { echo 'Onboarding is nog bezig. Installatie later opnieuw uitvoeren.' >&2; exit 1; }
    sleep 2
done
sudo flock -w 180 /run/hr-medewerkers.lock install -m 755 verwerk-it-aanvragen.sh offboarding.py /usr/local/lib/hr-onboarding/
sudo install -m 644 hr-onboarding.service hr-offboarding.service hr-offboarding.timer /etc/systemd/system/
python3 -c 'import json; print(json.dumps({"data":{p:open(p,encoding="utf-8-sig").read() for p in ("index.php","offboarding.php")}}))' |
    sudo k3s kubectl patch configmap hr-portaal-login --type merge --patch-file /dev/stdin
sudo systemctl daemon-reload
sudo systemctl start hr-onboarding.timer
sudo systemctl enable --now hr-offboarding.timer
sudo systemctl is-active hr-onboarding.timer hr-offboarding.timer
printf 'Offboarding staat klaar. HR kan nu een uitdiensttreding aanvragen in het overzicht.\n'
