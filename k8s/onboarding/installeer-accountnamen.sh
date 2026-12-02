#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
python3 -m py_compile medewerkersnaam.py windows-account.py
bash -n verwerk-it-aanvragen.sh
sudo k3s kubectl exec -i deployment/mysql -- sh -c '
    export MYSQL_PWD="$MYSQL_ROOT_PASSWORD"
    exec mysql -u root "$MYSQL_DATABASE"
' <<'SQL'
SET @statement = IF(
    (SELECT COUNT(*) FROM information_schema.columns WHERE table_schema=DATABASE() AND table_name='aanvragen' AND column_name='medewerker_gebruikersnaam')=0,
    'ALTER TABLE aanvragen ADD COLUMN medewerker_gebruikersnaam VARCHAR(128) NULL', 'SELECT 1');
PREPARE migration FROM @statement;
EXECUTE migration;
DEALLOCATE PREPARE migration;
SET @statement = IF(
    (SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema=DATABASE() AND table_name='aanvragen' AND index_name='unieke_medewerkersnaam')=0,
    'CREATE UNIQUE INDEX unieke_medewerkersnaam ON aanvragen (medewerker_gebruikersnaam)', 'SELECT 1');
PREPARE migration FROM @statement;
EXECUTE migration;
DEALLOCATE PREPARE migration;
SQL
sudo install -m 755 medewerkersnaam.py windows-account.py verwerk-it-aanvragen.sh /usr/local/lib/hr-onboarding/
sudo systemctl is-active hr-onboarding.timer
printf 'Nieuwe medewerkersaccounts gebruiken nu voornaam.achternaam.\n'
