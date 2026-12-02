#!/usr/bin/env python3
"""Maak een eigen Windows-account en verbind het met de bestaande Guacamole-verbinding."""
import base64
import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import sys

os.umask(0o077)
nummer, instance = sys.argv[1:]
if not re.fullmatch(r"HR-\d{4}-\d{3,10}", nummer) or not re.fullmatch(r"i-[0-9a-f]{17}", instance):
    raise SystemExit("Ongeldig aanvraagnummer of instance-ID")


def run(args, data=None):
    result = subprocess.run(args, input=data, text=True, capture_output=True)
    if result.returncode:
        # Toon geen procesargumenten of SQL die een wachtwoord kunnen bevatten.
        raise RuntimeError("Opdracht mislukt bij " + args[0])
    return result.stdout.strip()


def aws(*args):
    return json.loads(run(["aws", *args, "--region", "eu-central-1", "--output", "json", "--no-cli-pager"]))


def sql(query):
    return run(["k3s", "kubectl", "-n", "guacamole-sso", "exec", "-i", "deployment/guacamole",
                "-c", "postgres", "--", "psql", "-U", "guacamole", "-d", "guacamole",
                "-v", "ON_ERROR_STOP=1", "-At"], query)


directory = Path("/var/lib/hr-onboarding/windows")
directory.mkdir(mode=0o700, parents=True, exist_ok=True)
with (directory / "inrichting.lock").open("w") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    count = sql("SELECT count(*) FROM guacamole_connection_parameter p JOIN guacamole_connection c "
                "USING(connection_id) WHERE c.connection_name='" + nummer + "' "
                "AND p.parameter_name IN ('username','password') AND p.parameter_value <> ''; ")
    if count == "2":
        print(nummer + " heeft al Windows-inloggegevens in Guacamole.")
        sys.exit(0)
    machines = aws("ec2", "describe-instances", "--instance-ids", instance)["Reservations"]
    machine = machines[0]["Instances"][0]
    tags = {tag["Key"]: tag["Value"] for tag in machine.get("Tags", [])}
    if tags.get("Aanvraagnummer") != nummer or tags.get("Functie") not in ("IT", "Financien"):
        raise SystemExit("Werkplek hoort niet bij deze medewerkersaanvraag")
    private_ip = machine["PrivateIpAddress"]
    target_ip = sql("SELECT p.parameter_value FROM guacamole_connection_parameter p "
                    "JOIN guacamole_connection c USING(connection_id) WHERE c.connection_name='" +
                    nummer + "' AND p.parameter_name='hostname';")
    if target_ip != private_ip:
        raise SystemExit("Guacamole verwijst naar een andere werkplek")
    key = directory / "overdracht.pem"
    if not key.exists():
        run(["openssl", "genpkey", "-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:3072", "-out", str(key)])
    modulus_hex = run(["openssl", "rsa", "-in", str(key), "-noout", "-modulus"]).split("=", 1)[1]
    modulus = base64.b64encode(bytes.fromhex(modulus_hex)).decode()
    public_xml = "<RSAKeyValue><Modulus>" + modulus + "</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>"
    mysql_script = 'export MYSQL_PWD="$MYSQL_PASSWORD"; exec mysql --protocol=TCP -h 127.0.0.1 -u "$MYSQL_USER" "$MYSQL_DATABASE" --batch --skip-column-names'
    user = run(["k3s", "kubectl", "exec", "-i", "deployment/mysql", "--", "sh", "-c", mysql_script],
               "SELECT medewerker_gebruikersnaam FROM aanvragen WHERE id=" + str(int(nummer.split('-')[2])) +
               " AND ec2_instance_id='" + instance + "';")
    if user == "NULL" or not user:
        user = nummer.lower()
    if not re.fullmatch(r"[a-z0-9][a-z0-9.-]{0,127}", user):
        raise SystemExit("Ongeldige opgeslagen medewerkersnaam")
    # Windows ondersteunt maximaal 20 tekens. De Cognito-aanmeldnaam mag langer zijn.
    user = user[:20].rstrip('.-')
    command_file = directory / (instance + ".command")
    if not command_file.exists():
        # Alleen de publieke sleutel gaat naar SSM. Uitvoer bevat uitsluitend het versleutelde wachtwoord.
        powershell = r'''
$ErrorActionPreference = 'Stop'
$rng = [Security.Cryptography.RandomNumberGenerator]::Create()
$bytes = New-Object byte[] 36
$rng.GetBytes($bytes)
$password = 'Aa1!' + [Convert]::ToBase64String($bytes)
$secure = ConvertTo-SecureString $password -AsPlainText -Force
$name = '__USER__'
if (Get-LocalUser -Name $name -ErrorAction SilentlyContinue) {
    Set-LocalUser -Name $name -Password $secure
    Enable-LocalUser -Name $name
} else {
    New-LocalUser -Name $name -Password $secure -Description 'Beheerde medewerkerswerkplek' | Out-Null
}
$group = Get-LocalGroup -SID 'S-1-5-32-555'
$account = Get-LocalUser -Name $name
if (-not (Get-LocalGroupMember -Group $group | Where-Object { $_.SID -eq $account.SID })) {
    Add-LocalGroupMember -Group $group -Member $name
}
$rsa = [Security.Cryptography.RSACryptoServiceProvider]::new()
$rsa.FromXmlString('__PUBLIC__')
[Convert]::ToBase64String($rsa.Encrypt([Text.Encoding]::UTF8.GetBytes($password), $true))
$rsa.Dispose()
$rng.Dispose()
'''.replace("__USER__", user).replace("__PUBLIC__", public_xml)
        command = aws("ssm", "send-command", "--instance-ids", instance,
                      "--document-name", "AWS-RunPowerShellScript", "--parameters",
                      json.dumps({"commands": [powershell]}))["Command"]["CommandId"]
        command_file.write_text(command)
    command = command_file.read_text().strip()
    invocation = aws("ssm", "get-command-invocation", "--command-id", command, "--instance-id", instance)
    status = invocation["Status"]
    if status in ("Pending", "InProgress", "Delayed"):
        print(nummer + " wacht op Windows-accountinrichting.")
        sys.exit(0)
    if status != "Success":
        command_file.unlink()
        raise SystemExit("Windows-accountinrichting mislukt. Volgende verwerking probeert opnieuw.")
    encrypted = base64.b64decode(invocation["StandardOutputContent"].strip(), validate=True)
    decrypted = subprocess.run(["openssl", "pkeyutl", "-decrypt", "-inkey", str(key),
                               "-pkeyopt", "rsa_padding_mode:oaep"], input=encrypted, capture_output=True)
    if decrypted.returncode:
        raise SystemExit("Overdrachtswachtwoord kon niet worden ontsleuteld")
    password = decrypted.stdout.decode()
    if not re.fullmatch(r"Aa1![A-Za-z0-9+/=]+", password):
        raise SystemExit("Ongeldige wachtwoorduitvoer")
    sql("BEGIN; INSERT INTO guacamole_connection_parameter(connection_id, parameter_name, parameter_value) "
        "SELECT connection_id, n, v FROM guacamole_connection CROSS JOIN (VALUES "
        "('username','" + user + "'),('password','" + password + "'),('domain','')) AS parameters(n,v) "
        "WHERE connection_name='" + nummer + "' ON CONFLICT(connection_id,parameter_name) "
        "DO UPDATE SET parameter_value=EXCLUDED.parameter_value; COMMIT;")
    print(nummer + " heeft een eigen Windows-account en opgeslagen Guacamole-aanmelding.")
