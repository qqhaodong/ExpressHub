#!/bin/bash
# Sourced only by the official MySQL entrypoint on first initialization.
# That entrypoint grants ALL on the new DB. Strip DDL privileges before serving.
docker_process_sql <<'GRANTS'
REVOKE ALL PRIVILEGES ON `express\_hub`.* FROM 'express_app'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON `express\_hub`.* TO 'express_app'@'%';
GRANTS
