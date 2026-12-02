#!/usr/bin/env bash
set -euo pipefail

[[ ${HR_VERWERK_NA_ID:-} =~ ^[0-9]+$ ]] || exit 2
template=hr-onboarding-it

mysql_query() {
    printf "SET time_zone = '+00:00';\n%s\n" "$1" |
        k3s kubectl exec -i deployment/mysql -- sh -c '
            export MYSQL_PWD="$MYSQL_PASSWORD"
            exec mysql --protocol=TCP -h 127.0.0.1 -u "$MYSQL_USER" "$MYSQL_DATABASE" --batch --skip-column-names
        '
}

kandidaten=$(mysql_query "
    SELECT id, YEAR(aangemaakt_op) FROM aanvragen
    WHERE id > $HR_VERWERK_NA_ID AND functie = 'IT medewerker'
      AND status IN ('Aangevraagd', 'In behandeling') AND ec2_instance_id IS NULL
    ORDER BY id;
")
[[ -n $kandidaten ]] || exit 0

verwerk() (
    set -e
    local id="$1" jaar="$2" nummer status instance
    [[ $id =~ ^[0-9]+$ && $jaar =~ ^[0-9]{4}$ ]] || exit 2
    printf -v nummer 'HR-%s-%03d' "$jaar" "$id"

    status=$(mysql_query "
        UPDATE aanvragen SET status = 'In behandeling'
        WHERE id = $id AND ec2_instance_id IS NULL AND status = 'Aangevraagd';
        SELECT status FROM aanvragen WHERE id = $id AND ec2_instance_id IS NULL;
    ") || exit 1
    [[ $status == 'In behandeling' ]] || exit 0

    instance=$(aws ec2 describe-instances --filters "Name=tag:Aanvraagnummer,Values=$nummer" \
        'Name=tag:Functie,Values=IT' 'Name=instance-state-name,Values=pending,running,stopping,stopped' \
        --query 'Reservations[].Instances[].InstanceId' --output text) || exit 1

    if [[ -z $instance || $instance == None ]]; then
        instance=$(aws ec2 run-instances --count 1 --launch-template "LaunchTemplateName=$template,Version=1" \
            --client-token "hr-portaal-it-$nummer" \
            --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=hr-werkplek-it-$nummer},{Key=Functie,Value=IT},{Key=Aanvraagnummer,Value=$nummer}]" \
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

mislukt=0
while IFS=$'\t' read -r id jaar; do
    if ! verwerk "$id" "$jaar"; then
        printf 'Verwerking mislukt voor aanvraag-ID %s.\n' "$id" >&2
        mislukt=1
    fi
done <<< "$kandidaten"
exit "$mislukt"
