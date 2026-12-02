#!/usr/bin/env python3
"""Maandelijkse werkpleksnapshots en dagelijkse controle op 90 dagen retentie."""
from datetime import datetime, timedelta, timezone
import json
import os
import re
import subprocess
import sys

MARKER = 'hr-portaal-maand'


def aws(action, **parameters):
    result = subprocess.run(['aws', 'ec2', action, '--region', 'eu-central-1', '--cli-input-json',
                             json.dumps(parameters), '--output', 'json', '--no-cli-pager'],
                            capture_output=True, text=True)
    if result.returncode:
        if parameters.get('DryRun') and '(DryRunOperation)' in result.stderr:
            return {'Snapshots': []}
        code = re.search(r'\(([A-Za-z0-9.]+)\)', result.stderr)
        raise RuntimeError(action + ' mislukt' + (' ' + code.group(1) if code else ''))
    return json.loads(result.stdout) if result.stdout.strip() else {}


def tags(item):
    return {entry['Key']: entry['Value'] for entry in item.get('Tags', [])}


def managed_snapshots():
    return aws('describe-snapshots', OwnerIds=['self'], Filters=[
        {'Name': 'tag:HRBackupManaged', 'Values': [MARKER]},
        {'Name': 'tag:Project', 'Values': ['hr-portaal']},
    ])['Snapshots']


def create(now, dry_run=False):
    vpc = os.environ.get('HR_BACKUP_VPC', '')
    if not re.fullmatch(r'vpc-[0-9a-f]{8,17}', vpc):
        raise RuntimeError('Backup-VPC ontbreekt of is ongeldig')
    reservations = aws('describe-instances', Filters=[
        {'Name': 'vpc-id', 'Values': [vpc]},
        {'Name': 'tag:Functie', 'Values': ['IT', 'HR', 'Financien']},
        {'Name': 'instance-state-name', 'Values': ['running', 'stopped']},
    ])['Reservations']
    month = now.strftime('%Y-%m')
    snapshots = managed_snapshots()
    errors = []
    for machine in (item for group in reservations for item in group['Instances']):
        instance = machine['InstanceId']
        try:
            mappings = [item for item in machine.get('BlockDeviceMappings', []) if 'Ebs' in item]
            volumes = {item['Ebs']['VolumeId'] for item in mappings}
            root = next((item['Ebs']['VolumeId'] for item in mappings if item['DeviceName'] == machine.get('RootDeviceName')), None)
            if not volumes:
                raise RuntimeError('Geen EBS-schijven gevonden')
            existing = [snapshot for snapshot in snapshots if tags(snapshot).get('BronInstance') == instance
                        and tags(snapshot).get('BackupMaand') == month and snapshot['State'] in ('pending', 'completed')]
            covered = {snapshot['VolumeId'] for snapshot in existing}
            missing = volumes if dry_run else volumes - covered
            if not missing:
                print(instance + ' heeft al een snapshotset voor ' + month)
                continue
            specification = {'InstanceId': instance, 'ExcludeBootVolume': root not in missing}
            excluded_data = sorted((volumes - missing) - {root})
            if excluded_data:
                specification['ExcludeDataVolumeIds'] = excluded_data
            attributes = {
                'Project': 'hr-portaal', 'HRBackupManaged': MARKER,
                'BronInstance': instance, 'BackupMaand': month, 'Bewaartermijn': '90 dagen',
                'BronAanvraag': tags(machine).get('Aanvraagnummer', 'testwerkplek'),
            }
            result = aws('create-snapshots', InstanceSpecification=specification,
                         DryRun=dry_run,
                         Description='HR werkplekschijven ' + instance + ' ' + month,
                         TagSpecifications=[{'ResourceType': 'snapshot', 'Tags':
                                             [{'Key': key, 'Value': value} for key, value in attributes.items()]}])
            for snapshot in result['Snapshots']:
                print(instance + ' ' + snapshot['VolumeId'] + ' ' + snapshot['SnapshotId'] + ' ' + snapshot['State'])
            if dry_run:
                print(instance + ' snapshotmachtiging voor de serverrol gecontroleerd.')
        except (RuntimeError, KeyError) as error:
            errors.append(instance + ' ' + str(error))
    if errors:
        raise RuntimeError('; '.join(errors))


def cleanup(now):
    cutoff = now - timedelta(days=90)
    errors = []
    for snapshot in managed_snapshots():
        attributes = tags(snapshot)
        if not re.fullmatch(r'i-[0-9a-f]{8,17}', attributes.get('BronInstance', '')):
            continue
        if snapshot['State'] == 'pending':
            continue
        started = datetime.fromisoformat(snapshot['StartTime'].replace('Z', '+00:00'))
        if started >= cutoff:
            continue
        try:
            aws('delete-snapshot', SnapshotId=snapshot['SnapshotId'])
            print('Verlopen snapshot verwijderd ' + snapshot['SnapshotId'])
        except RuntimeError as error:
            errors.append(str(error))
    if errors:
        raise RuntimeError('; '.join(errors))


if __name__ == '__main__':
    mode = sys.argv[1] if len(sys.argv) > 1 else ''
    if mode not in ('maken', 'opruimen', 'proef'):
        raise SystemExit('Gebruik snapshots.py maken, opruimen of proef')
    try:
        now = datetime.now(timezone.utc)
        if mode == 'opruimen':
            cleanup(now)
        else:
            create(now, dry_run=mode == 'proef')
    except (RuntimeError, KeyError, ValueError) as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
