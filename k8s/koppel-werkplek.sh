#!/bin/sh
set -eu

aanvraag=${1-}
instance=${2-}

case "$aanvraag:$instance" in
    *[!A-Za-z0-9:-]*)
        echo 'Aanvraagnummer of EC2-instance-ID bevat ongeldige tekens.' >&2
        exit 2
        ;;
esac

if [ "$#" -ne 2 ] || ! printf '%s\n' "$aanvraag" | grep -Eq '^HR-[0-9]{4}-[0-9]{3,10}$' ||
    ! printf '%s\n' "$instance" | grep -Eq '^i-([0-9a-f]{8}|[0-9a-f]{17})$'; then
    echo 'Gebruik: sh koppel-werkplek.sh HR-JJJJ-NNN i-<instance-id>' >&2
    exit 2
fi

jaar=${aanvraag#HR-}
jaar=${jaar%%-*}
id=${aanvraag##*-}

resultaat=$(sudo k3s kubectl exec -i deployment/mysql -- sh -c '
    export MYSQL_PWD="$MYSQL_PASSWORD"
    exec mysql --protocol=TCP -h 127.0.0.1 -u "$MYSQL_USER" "$MYSQL_DATABASE" --batch --skip-column-names
' <<SQL
SET time_zone = '+00:00';
UPDATE aanvragen
SET ec2_instance_id = '$instance'
WHERE id = $id AND YEAR(aangemaakt_op) = $jaar AND ec2_instance_id IS NULL;
SELECT ec2_instance_id FROM aanvragen
WHERE id = $id AND YEAR(aangemaakt_op) = $jaar;
SQL
)

if [ "$resultaat" != "$instance" ]; then
    echo 'Aanvraag ontbreekt of heeft al een ander EC2-instance-ID.' >&2
    exit 1
fi

printf '%s gekoppeld aan %s\n' "$aanvraag" "$instance"
