CREATE TABLE IF NOT EXISTS offboarding (
    aanvraag_id INT NOT NULL PRIMARY KEY,
    instance_id VARCHAR(32) NOT NULL,
    cognito_sub VARCHAR(36) NOT NULL,
    aangevraagd_door VARCHAR(255) NOT NULL,
    aangevraagd_op DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status VARCHAR(32) NOT NULL DEFAULT 'Aangevraagd',
    cognito_op DATETIME NULL,
    guacamole_op DATETIME NULL,
    stop_op DATETIME NULL,
    afgerond_op DATETIME NULL,
    fout VARCHAR(500) NULL
);
