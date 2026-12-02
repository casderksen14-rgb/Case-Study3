#!/usr/bin/env bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo 'Start dit installatiescript met sudo.' >&2
    exit 1
fi

cd -- "$(dirname -- "$0")"
command -v aws >/dev/null || { echo 'Installeer eerst AWS CLI op de Ubuntu-server.' >&2; exit 1; }
rol=$(aws sts get-caller-identity --region eu-central-1 --query Arn --output text)
[[ $rol == */hr-portaal-onboarding/* ]] || { echo 'Het IAM-profiel van de portaalserver is nog niet actief.' >&2; exit 1; }

proef=$(aws ec2 run-instances --region eu-central-1 --dry-run --count 1 \
    --launch-template 'LaunchTemplateName=hr-onboarding-it,Version=1' \
    --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=hr-onboarding-proef},{Key=Functie,Value=IT},{Key=Aanvraagnummer,Value=PROEF}]' 2>&1) || {
    if [[ $proef != *'(DryRunOperation)'* ]]; then
        printf '%s\n' "$proef" >&2
        exit 1
    fi
}

install -d -m 755 /usr/local/lib/hr-onboarding
install -m 755 verwerk-it-aanvragen.sh /usr/local/lib/hr-onboarding/
install -m 644 hr-onboarding.service hr-onboarding.timer /etc/systemd/system/
if [[ ! -e /etc/hr-onboarding.env ]]; then
    laatste_id=$(k3s kubectl exec deployment/mysql -- sh -c '
        export MYSQL_PWD="$MYSQL_PASSWORD"
        exec mysql --protocol=TCP -h 127.0.0.1 -u "$MYSQL_USER" "$MYSQL_DATABASE" \
            --batch --skip-column-names -e "SELECT COALESCE(MAX(id), 0) FROM aanvragen;"
    ')
    [[ $laatste_id =~ ^[0-9]+$ ]]
    printf 'HR_VERWERK_NA_ID=%s\n' "$laatste_id" > /etc/hr-onboarding.env
fi
systemctl daemon-reload
systemctl enable --now hr-onboarding.timer
systemctl list-timers hr-onboarding.timer --no-pager
