#!/usr/bin/env bash
set -euo pipefail

[[ $# -eq 1 && $1 =~ ^HR-([0-9]{4})-([0-9]{3,10})$ ]] || {
    echo 'Gebruik: bash koppel-testwerkplek.sh HR-JJJJ-NNN' >&2
    exit 2
}
nummer=$1
jaar=${BASH_REMATCH[1]}
id=$((10#${BASH_REMATCH[2]}))
[[ $id -gt 0 ]] || exit 2

k=(sudo k3s kubectl)
gegevens=$("${k[@]}" exec -i deployment/mysql -- sh -c '
    export MYSQL_PWD="$MYSQL_PASSWORD"
    exec mysql --protocol=TCP -h 127.0.0.1 -u "$MYSQL_USER" "$MYSQL_DATABASE" --batch --skip-column-names
' <<SQL
SET time_zone = '+00:00';
SELECT medewerker_cognito_sub, ec2_instance_id, CASE functie WHEN 'IT medewerker' THEN 'IT' ELSE 'Financien' END FROM aanvragen
WHERE id = $id AND YEAR(aangemaakt_op) = $jaar AND functie IN ('IT medewerker','Financieel medewerker') AND status = 'Afgerond';
SQL
)
IFS=$'\t' read -r sub instance rol <<< "$gegevens"
[[ $rol == IT || $rol == Financien ]] || exit 1
[[ $sub =~ ^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$ &&
    $instance =~ ^i-([0-9a-f]{8}|[0-9a-f]{17})$ ]] || {
    echo 'Geen afgeronde IT-aanvraag met gekoppeld Cognito-account en EC2-werkplek gevonden.' >&2
    exit 1
}
ip=$(aws ec2 describe-instances --region eu-central-1 --instance-ids "$instance" \
    --filters "Name=tag:Aanvraagnummer,Values=$nummer" "Name=tag:Functie,Values=$rol" \
    --query 'Reservations[0].Instances[0].PrivateIpAddress' --output text)
[[ $ip =~ ^10\.30\.20\.[0-9]{1,3}$ ]] || {
    echo 'EC2 gaf geen IP terug voor de gekoppelde werkplek in het werkpleksubnet.' >&2
    exit 1
}
"${k[@]}" -n guacamole-sso exec -i deployment/guacamole -c postgres -- \
    psql -U guacamole -d guacamole -v ON_ERROR_STOP=1 \
    -v "gebruiker=$sub" -v "verbinding=$nummer" -v "ip=$ip" <<'SQL'
BEGIN;
SELECT pg_advisory_xact_lock(48083);
INSERT INTO guacamole_entity (name, type)
VALUES (:'gebruiker', 'USER')
ON CONFLICT DO NOTHING;

INSERT INTO guacamole_user (entity_id, password_hash, password_date)
SELECT entity_id, decode(replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''), 'hex'), now()
FROM guacamole_entity
WHERE name = :'gebruiker' AND type = 'USER'
ON CONFLICT DO NOTHING;

INSERT INTO guacamole_connection (connection_name, protocol)
SELECT :'verbinding', 'rdp'
WHERE NOT EXISTS (SELECT 1 FROM guacamole_connection WHERE connection_name = :'verbinding');

INSERT INTO guacamole_connection_parameter (connection_id, parameter_name, parameter_value)
SELECT connection_id, parameter_name, parameter_value
FROM guacamole_connection
CROSS JOIN (VALUES ('hostname', :'ip'), ('port', '3389'), ('security', 'nla'), ('cert-tofu', 'true'))
    AS parameters(parameter_name, parameter_value)
WHERE connection_name = :'verbinding'
ON CONFLICT (connection_id, parameter_name) DO UPDATE SET parameter_value = EXCLUDED.parameter_value;

INSERT INTO guacamole_connection_permission (entity_id, connection_id, permission)
SELECT entity_id, connection_id, 'READ' FROM guacamole_entity CROSS JOIN guacamole_connection
WHERE name = :'gebruiker' AND type = 'USER' AND connection_name = :'verbinding'
ON CONFLICT DO NOTHING;
COMMIT;
SQL
printf '%s gekoppeld aan %s in Guacamole.\n' "$nummer" "$instance"
python3 /usr/local/lib/hr-onboarding/windows-account.py "$nummer" "$instance"
