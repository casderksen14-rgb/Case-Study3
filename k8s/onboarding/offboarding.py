#!/usr/bin/env python3
"""Verwerk uitdiensttredingen en bewaar voortgang per aanvraag."""
import json
import os
import re
import subprocess


def command(args, data=None):
    result = subprocess.run(args, input=data, text=True, capture_output=True)
    if result.returncode:
        code = re.search(r'\(([A-Za-z0-9.]+Exception|UnauthorizedOperation|AccessDenied)\)', result.stderr)
        detail = ' ' + code.group(1) if code else ''
        raise RuntimeError('Opdracht mislukt bij ' + args[0] + detail)
    return result.stdout.strip()


def mysql(sql):
    script = 'export MYSQL_PWD="$MYSQL_PASSWORD"; exec mysql --protocol=TCP -h 127.0.0.1 -u "$MYSQL_USER" "$MYSQL_DATABASE" --batch --raw --skip-column-names'
    return command(['k3s', 'kubectl', 'exec', '-i', 'deployment/mysql', '--', 'sh', '-c', script],
                   "SET time_zone='+00:00'; " + sql)


def aws(*args):
    output = command(['aws', *args, '--region', 'eu-central-1', '--output', 'json', '--no-cli-pager'])
    return json.loads(output) if output else {}


def save(employee_id, expression):
    mysql('UPDATE offboarding SET ' + expression + ' WHERE aanvraag_id=' + str(employee_id) + ';')


def revoke_guacamole(sub, number):
    sql = """
BEGIN;
SELECT pg_advisory_xact_lock(48083);
UPDATE guacamole_user SET disabled=true
WHERE entity_id IN (SELECT entity_id FROM guacamole_entity WHERE name='%s' AND type='USER');
DELETE FROM guacamole_connection_permission
WHERE entity_id IN (SELECT entity_id FROM guacamole_entity WHERE name='%s' AND type='USER');
DELETE FROM guacamole_connection_parameter WHERE parameter_name='password'
AND connection_id IN (SELECT connection_id FROM guacamole_connection WHERE connection_name='%s');
COMMIT;
""" % (sub, sub, number)
    command(['k3s', 'kubectl', '-n', 'guacamole-sso', 'exec', '-i', 'deployment/guacamole', '-c',
             'postgres', '--', 'psql', '-U', 'guacamole', '-d', 'guacamole', '-v', 'ON_ERROR_STOP=1'], sql)


def process(row, pool):
    employee_id = int(row['id'])
    instance, sub = row['instance'], row['sub']
    number = 'HR-%04d-%03d' % (int(row['year']), employee_id)
    if not re.fullmatch(r'i-[0-9a-f]{17}', instance) or not re.fullmatch(r'[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}', sub):
        raise RuntimeError('Ongeldige opgeslagen werkplek of accountkoppeling')
    if row['huidige_instance'] != instance or row['huidig_sub'] != sub:
        raise RuntimeError('Aanvraagkoppeling is gewijzigd en moet worden gecontroleerd')
    reservations = aws('ec2', 'describe-instances', '--instance-ids', instance)['Reservations']
    machine = reservations[0]['Instances'][0]
    tags = {tag['Key']: tag['Value'] for tag in machine.get('Tags', [])}
    if tags.get('Aanvraagnummer') != number or tags.get('Functie') not in ('IT', 'Financien'):
        raise RuntimeError('EC2-werkplek hoort niet bij deze medewerkersaanvraag')
    save(employee_id, "status='In behandeling', fout=NULL")
    errors = []
    central_done = bool(row['cognito'])
    guacamole_done = bool(row['guacamole'])
    if not central_done:
        try:
            users = aws('cognito-idp', 'list-users', '--user-pool-id', pool,
                        '--filter', 'sub="' + sub + '"')['Users']
            if len(users) > 1:
                raise RuntimeError('Meerdere Cognito-accounts bij dezelfde koppeling')
            if users:
                username = users[0]['Username']
                # Beide stappen proberen zodat een fout bij tokenintrekking het blokkeren niet overslaat.
                try:
                    aws('cognito-idp', 'admin-user-global-sign-out', '--user-pool-id', pool, '--username', username)
                finally:
                    aws('cognito-idp', 'admin-disable-user', '--user-pool-id', pool, '--username', username)
            save(employee_id, 'cognito_op=UTC_TIMESTAMP()')
            central_done = True
        except (RuntimeError, KeyError, ValueError) as error:
            errors.append('Cognito ' + str(error))
    if not guacamole_done:
        try:
            revoke_guacamole(sub, number)
            save(employee_id, 'guacamole_op=UTC_TIMESTAMP()')
            guacamole_done = True
        except RuntimeError as error:
            errors.append('Guacamole ' + str(error))
    stopped = machine['State']['Name'] == 'stopped'
    try:
        state = machine['State']['Name']
        if state == 'running':
            aws('ec2', 'stop-instances', '--instance-ids', instance)
            save(employee_id, 'stop_op=COALESCE(stop_op,UTC_TIMESTAMP())')
        elif state in ('terminated', 'shutting-down'):
            raise RuntimeError('Werkplek is verwijderd en vraagt om handmatige controle')
    except RuntimeError as error:
        errors.append('Werkplek ' + str(error))
    if errors:
        message = '; '.join(errors)[:500]
        # Een UTF-8 hexliteral voorkomt SQL-injectie via foutteksten.
        save(employee_id, "status='Fout', fout=CONVERT(0x" + message.encode().hex() + ' USING utf8mb4)')
        print(number + ' wacht op herstel ' + message)
    elif stopped and central_done and guacamole_done:
        save(employee_id, "status='Uit dienst', afgerond_op=UTC_TIMESTAMP(), fout=NULL")
        print(number + ' is uit dienst en de werkplek is gestopt.')
    else:
        print(number + ' wacht op afronding van de stopopdracht.')


def main():
    pool = os.environ.get('HR_MEDEWERKERS_POOL_ID', '')
    if not re.fullmatch(r'eu-central-1_[A-Za-z0-9]+', pool):
        raise SystemExit('Medewerkerspool ontbreekt of is ongeldig')
    rows = mysql("SELECT JSON_OBJECT('id',o.aanvraag_id,'year',YEAR(a.aangemaakt_op),"
                 "'instance',o.instance_id,'sub',o.cognito_sub,'huidige_instance',a.ec2_instance_id,"
                 "'huidig_sub',a.medewerker_cognito_sub,'cognito',o.cognito_op,'guacamole',o.guacamole_op) "
                 "FROM offboarding o JOIN aanvragen a ON a.id=o.aanvraag_id "
                 "WHERE o.status IN ('Aangevraagd','In behandeling','Fout') ORDER BY o.aanvraag_id;")
    for line in rows.splitlines():
        row = json.loads(line)
        try:
            process(row, pool)
        except (RuntimeError, KeyError, ValueError, IndexError) as error:
            message = str(error)[:500]
            save(int(row['id']), "status='Fout', fout=CONVERT(0x" + message.encode().hex() + ' USING utf8mb4)')
            print('Offboarding van aanvraag ' + str(row['id']) + ' mislukt ' + message)


if __name__ == '__main__':
    main()
