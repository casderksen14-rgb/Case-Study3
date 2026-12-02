#!/usr/bin/env bash
set -euo pipefail

[[ ${HR_VERWERK_NA_ID:-} =~ ^[0-9]+$ ]] || exit 2

mysql_query() {
    printf "SET time_zone = '+00:00';\n%s\n" "$1" |
        k3s kubectl exec -i deployment/mysql -- sh -c '
            export MYSQL_PWD="$MYSQL_PASSWORD"
            exec mysql --protocol=TCP -h 127.0.0.1 -u "$MYSQL_USER" "$MYSQL_DATABASE" --batch --skip-column-names
        '
}

kandidaten=$(mysql_query "
    SELECT id, YEAR(aangemaakt_op), CASE functie WHEN 'IT medewerker' THEN 'IT' ELSE 'Financien' END FROM aanvragen
    WHERE id > $HR_VERWERK_NA_ID AND functie IN ('IT medewerker','Financieel medewerker')
      AND NOT EXISTS (SELECT 1 FROM offboarding o WHERE o.aanvraag_id=aanvragen.id)
      AND status IN ('Aangevraagd', 'In behandeling') AND ec2_instance_id IS NULL
    ORDER BY id;
")

verwerk() (
    set -e
    local id="$1" jaar="$2" rol="$3" nummer status instance template
    case "$rol" in
        IT) template=hr-onboarding-it ;;
        Financien) template=hr-onboarding-financien ;;
        *) exit 2 ;;
    esac
    [[ $id =~ ^[0-9]+$ && $jaar =~ ^[0-9]{4}$ ]] || exit 2
    printf -v nummer 'HR-%s-%03d' "$jaar" "$id"

    status=$(mysql_query "
        UPDATE aanvragen SET status = 'In behandeling'
        WHERE id = $id AND ec2_instance_id IS NULL AND status = 'Aangevraagd';
        SELECT status FROM aanvragen WHERE id = $id AND ec2_instance_id IS NULL;
    ") || exit 1
    [[ $status == 'In behandeling' ]] || exit 0

    instance=$(aws ec2 describe-instances --filters "Name=tag:Aanvraagnummer,Values=$nummer" \
        "Name=tag:Functie,Values=$rol" 'Name=instance-state-name,Values=pending,running,stopping,stopped' \
        --query 'Reservations[].Instances[].InstanceId' --output text) || exit 1

    if [[ -z $instance || $instance == None ]]; then
        instance=$(aws ec2 run-instances --count 1 --launch-template "LaunchTemplateName=$template,Version=1" \
            --client-token "hr-portaal-${rol,,}-$nummer" \
            --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=hr-werkplek-${rol,,}-$nummer},{Key=Functie,Value=$rol},{Key=Aanvraagnummer,Value=$nummer}]" \
            --query 'Instances[0].InstanceId' --output text) || exit 1
    fi
    [[ $instance =~ ^i-([0-9a-f]{8}|[0-9a-f]{17})$ ]] || exit 1

    local gekoppeld
    gekoppeld=$(mysql_query "
        UPDATE aanvragen SET ec2_instance_id = '$instance'
        WHERE id = $id AND status = 'In behandeling' AND ec2_instance_id IS NULL;
        SELECT ec2_instance_id FROM aanvragen WHERE id = $id;
    ") || exit 1
    [[ $gekoppeld == "$instance" ]] || exit 1
    printf '%s gekoppeld aan %s\n' "$nummer" "$instance"
)

afronden() {
    local id="$1" instance="$2" rol="$3" ping resultaat gewijzigd association document
    [[ $rol == IT || $rol == Financien ]] || return 1
    [[ $id =~ ^[0-9]+$ && $instance =~ ^i-([0-9a-f]{8}|[0-9a-f]{17})$ ]] || return 1
    ping=$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$instance" \
        --query 'InstanceInformationList[0].PingStatus' --output text) || return 1
    [[ $ping == Online ]] || return 0
    if [[ $rol == IT ]]; then
        association=hr-vscode-it
        document=HR-Installeer-VSCode-IT
    else
        association=hr-calc-financien
        document=HR-Installeer-Calc-Financien
    fi
    resultaat=$(aws ssm describe-instance-associations-status --instance-id "$instance" \
        --query "InstanceAssociationStatusInfos[?AssociationName=='$association' && Name=='$document'] | sort_by(@, &ExecutionDate) | [-1].Status" \
        --output text) || return 1
    [[ $resultaat == Success ]] || return 0

    gewijzigd=$(mysql_query "
        UPDATE aanvragen SET status = 'Afgerond'
        WHERE id = $id AND ec2_instance_id = '$instance'
          AND functie IN ('IT medewerker','Financieel medewerker') AND status = 'In behandeling';
        SELECT ROW_COUNT();
    ") || return 1
    if [[ $gewijzigd == 1 ]]; then
        printf 'Aanvraag-ID %s afgerond: %s is online voor functie %s.\n' "$id" "$instance" "$rol"
    fi
}

mislukt=0
if [[ -n $kandidaten ]]; then
    while IFS=$'\t' read -r id jaar rol; do
        if ! verwerk "$id" "$jaar" "$rol"; then
            printf 'Verwerking mislukt voor aanvraag-ID %s.\n' "$id" >&2
            mislukt=1
        fi
    done <<< "$kandidaten"
fi

gekoppelde_aanvragen=$(mysql_query "
    SELECT id, ec2_instance_id, CASE functie WHEN 'IT medewerker' THEN 'IT' ELSE 'Financien' END FROM aanvragen
    WHERE functie IN ('IT medewerker','Financieel medewerker') AND status = 'In behandeling' AND ec2_instance_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM offboarding o WHERE o.aanvraag_id=aanvragen.id)
    ORDER BY id;
")
if [[ -n $gekoppelde_aanvragen ]]; then
    while IFS=$'\t' read -r id instance rol; do
        if ! afronden "$id" "$instance" "$rol"; then
            printf 'Afronding voor aanvraag-ID %s kon niet worden gecontroleerd.\n' "$id" >&2
            mislukt=1
        fi
    done <<< "$gekoppelde_aanvragen"
fi

maak_medewerkersaccount() {
    local id="$1" jaar="$2" nummer naam verzoek sub bijgewerkt account
    [[ $id =~ ^[0-9]+$ && $jaar =~ ^[0-9]{4}$ ]] || return 1
    printf -v nummer 'HR-%s-%03d' "$jaar" "$id"
    account=$(python3 /usr/local/lib/hr-onboarding/medewerkersnaam.py "$nummer") || return 1
    IFS=$'\t' read -r naam sub <<< "$account"
    [[ $naam =~ ^[a-z0-9][a-z0-9.-]*$ ]] || return 1
    verzoek=(--user-pool-id "$HR_MEDEWERKERS_POOL_ID" --username "$naam")
    [[ $sub =~ ^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$ ]] || return 1
    aws cognito-idp admin-add-user-to-group "${verzoek[@]}" --group-name Medewerker || return 1

    bijgewerkt=$(mysql_query "
        UPDATE aanvragen SET medewerker_cognito_sub = '$sub'
        WHERE id = $id AND functie IN ('IT medewerker','Financieel medewerker') AND status = 'Afgerond'
          AND ec2_instance_id IS NOT NULL AND medewerker_cognito_sub IS NULL;
        SELECT medewerker_cognito_sub FROM aanvragen WHERE id = $id;
    ") || return 1
    [[ $bijgewerkt == "$sub" ]] || return 1
    printf '%s gekoppeld aan Cognito-account %s.\n' "$nummer" "$naam"
}

if [[ -n ${HR_MEDEWERKERS_POOL_ID:-} ]]; then
    [[ $HR_MEDEWERKERS_POOL_ID =~ ^eu-central-1_[[:alnum:]]+$ ]] || exit 2
    account_kandidaten=$(mysql_query "
        SELECT id, YEAR(aangemaakt_op) FROM aanvragen
        WHERE id > $HR_VERWERK_NA_ID AND functie IN ('IT medewerker','Financieel medewerker') AND status = 'Afgerond'
          AND NOT EXISTS (SELECT 1 FROM offboarding o WHERE o.aanvraag_id=aanvragen.id)
          AND ec2_instance_id IS NOT NULL AND medewerker_cognito_sub IS NULL
          AND email IS NOT NULL AND email <> ''
        ORDER BY id;
    ")
    if [[ -n $account_kandidaten ]]; then
        while IFS=$'\t' read -r id jaar; do
            if ! maak_medewerkersaccount "$id" "$jaar"; then
                printf 'Medewerkersaccount voor aanvraag-ID %s kon niet worden verwerkt.\n' "$id" >&2
                mislukt=1
            fi
        done <<< "$account_kandidaten"
    fi
fi

# Herhaal de koppeling veilig zodat een tijdelijke Guacamole-fout herstelbaar blijft.
if [[ -x /usr/local/lib/hr-onboarding/koppel-testwerkplek.sh ]]; then
    verbindingen=$(mysql_query "
        SELECT id, YEAR(aangemaakt_op) FROM aanvragen
        WHERE id > $HR_VERWERK_NA_ID AND functie IN ('IT medewerker','Financieel medewerker') AND status = 'Afgerond'
          AND NOT EXISTS (SELECT 1 FROM offboarding o WHERE o.aanvraag_id=aanvragen.id)
          AND ec2_instance_id IS NOT NULL AND medewerker_cognito_sub IS NOT NULL
        ORDER BY id;
    ") || exit 1
    if [[ -n $verbindingen ]]; then
        while IFS=$'\t' read -r id jaar; do
            printf -v nummer 'HR-%s-%03d' "$jaar" "$id"
            if ! /usr/local/lib/hr-onboarding/koppel-testwerkplek.sh "$nummer"; then
                printf 'Guacamole-koppeling mislukt voor %s.\n' "$nummer" >&2
                mislukt=1
            fi
        done <<< "$verbindingen"
    fi
fi
exit "$mislukt"
