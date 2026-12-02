#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
vpc=${1:-}
[[ $vpc =~ ^vpc-[0-9a-f]{8,17}$ ]] || exit 2
python3 -m py_compile snapshots.py
sudo env HR_BACKUP_VPC="$vpc" python3 snapshots.py proef
sudo systemd-analyze verify hr-snapshots.service hr-snapshots.timer hr-snapshots-opruimen.service hr-snapshots-opruimen.timer
sudo install -m 755 snapshots.py /usr/local/lib/hr-onboarding/
printf 'HR_BACKUP_VPC=%s\n' "$vpc" | sudo tee /etc/hr-snapshots.env >/dev/null
sudo chmod 600 /etc/hr-snapshots.env
sudo install -m 644 *.service *.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now hr-snapshots.timer hr-snapshots-opruimen.timer
# Maak direct een eerste herstelpunt. De taak draait verder op de achtergrond.
sudo systemctl start --no-block hr-snapshots.service
sudo systemctl list-timers 'hr-snapshots*' --no-pager
