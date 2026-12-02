#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
bash -n verwerk-it-aanvragen.sh
sudo flock -w 180 /run/hr-medewerkers.lock install -m 755 verwerk-it-aanvragen.sh /usr/local/lib/hr-onboarding/
sudo systemctl is-active hr-onboarding.timer
printf 'Nieuwe financiele aanvragen wachten nu op een geslaagde Calc-installatie.\n'
