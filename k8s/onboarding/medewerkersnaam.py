#!/usr/bin/env python3
"""Reserveer een naam en maak een herhaalbaar Cognito-account met uitnodiging."""
import json
import os
import re
import subprocess
import sys
import unicodedata


def naamdeel(value):
    ascii_name = unicodedata.normalize('NFKD', value).encode('ascii', 'ignore').decode().lower()
    return re.sub(r'[^a-z0-9]+', '.', ascii_name).strip('.')


def basisnaam(first, last):
    return '.'.join(part for part in (naamdeel(first), naamdeel(last)) if part)[:100].rstrip('.') or 'medewerker'


def query(sql, allow_duplicate=False):
    command = 'export MYSQL_PWD="$MYSQL_PASSWORD"; exec mysql --protocol=TCP -h 127.0.0.1 -u "$MYSQL_USER" "$MYSQL_DATABASE" --batch --skip-column-names'
    result = subprocess.run(['k3s', 'kubectl', 'exec', '-i', 'deployment/mysql', '--', 'sh', '-c', command],
                            input=sql, text=True, capture_output=True)
    if result.returncode:
        if allow_duplicate and 'ERROR 1062' in result.stderr:
            return None
        raise RuntimeError('Databasecontrole van medewerkersnaam mislukt')
    return result.stdout.strip()


def cognito(pool, action, *options):
    result = subprocess.run(['aws', 'cognito-idp', action, '--user-pool-id', pool, *options,
                             '--region', 'eu-central-1', '--output', 'json', '--no-cli-pager'],
                            text=True, capture_output=True)
    if result.returncode:
        if 'UserNotFoundException' in result.stderr:
            return None
        if 'UsernameExistsException' in result.stderr:
            return {'collision': True}
        raise RuntimeError('Cognito-opdracht mislukt bij ' + action)
    return json.loads(result.stdout)


def main():
    number = sys.argv[1]
    if not re.fullmatch(r'HR-\d{4}-\d{3,10}', number):
        raise SystemExit('Ongeldig aanvraagnummer')
    year, raw_id = number.split('-')[1:]
    employee_id = int(raw_id)
    pool = os.environ['HR_MEDEWERKERS_POOL_ID']
    if not re.fullmatch(r'eu-central-1_[A-Za-z0-9]+', pool):
        raise SystemExit('Ongeldige medewerkerspool')
    row = query("SELECT JSON_OBJECT('voornaam',voornaam,'achternaam',achternaam,'email',email,"
                "'naam',medewerker_gebruikersnaam) FROM aanvragen WHERE id=" + str(employee_id) +
                " AND YEAR(aangemaakt_op)=" + year + " AND functie IN ('IT medewerker','Financieel medewerker') AND status='Afgerond';")
    employee = json.loads(row)
    email = employee['email']
    if not email or '@' not in email or '\n' in email or '\r' in email:
        raise SystemExit('E-mailadres ontbreekt')
    base = basisnaam(employee['voornaam'], employee['achternaam'])
    # Een vaste marker onderscheidt een retry van een account voor iemand anders.
    marker = 'https://hr.internal/aanvragen/' + number
    candidates = [employee['naam'], base] + [base + '.' + str(employee_id) + '.' + year +
                  ('.' + str(i) if i else '') for i in range(10)]
    for name in dict.fromkeys(candidate for candidate in candidates if candidate):
        if not re.fullmatch(r'[a-z0-9][a-z0-9.-]{0,127}', name):
            raise SystemExit('Ongeldige opgeslagen gebruikersnaam')
        account = cognito(pool, 'admin-get-user', '--username', name)
        if account:
            attributes = {a['Name']: a['Value'] for a in account['UserAttributes']}
            if attributes.get('profile') != marker:
                continue
        reserved = query("UPDATE aanvragen SET medewerker_gebruikersnaam='" + name + "' WHERE id=" +
                         str(employee_id) + " AND medewerker_cognito_sub IS NULL;", allow_duplicate=True)
        if reserved is None:
            continue
        if account is None:
            attributes = [{'Name': 'email', 'Value': email}, {'Name': 'profile', 'Value': marker}]
            created = cognito(pool, 'admin-create-user', '--username', name, '--desired-delivery-mediums',
                              'EMAIL', '--user-attributes', json.dumps(attributes))
            if created.get('collision'):
                account = cognito(pool, 'admin-get-user', '--username', name)
                attributes = {a['Name']: a['Value'] for a in account['UserAttributes']}
                if attributes.get('profile') != marker:
                    continue
            else:
                attributes = {a['Name']: a['Value'] for a in created['User']['Attributes']}
        sub = attributes['sub']
        if not re.fullmatch(r'[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}', sub):
            raise SystemExit('Ongeldig Cognito-subject')
        print(name + '\t' + sub)
        return
    raise SystemExit('Geen vrije medewerkersnaam gevonden')


if __name__ == '__main__':
    main()
