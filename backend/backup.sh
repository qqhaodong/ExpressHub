#!/usr/bin/env bash
# Back up only this project's database. Keep 14 daily backups by default.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
directory="${1:-/opt/express-backup}"
mkdir -p "$directory"
file="$directory/express_hub_$(date +%Y%m%d_%H%M%S).sql.gz"
trap 'rm -f "$file.partial"' EXIT
docker compose -f docker-compose.with-mysql.yml exec -T mysql sh -c \
  'MYSQL_PWD="$MYSQL_PASSWORD" exec mysqldump --single-transaction --no-tablespaces --set-gtid-purged=OFF -uexpress_app express_hub' \
  | gzip > "$file.partial"
gzip -t "$file.partial"
mv "$file.partial" "$file"
find "$directory" -maxdepth 1 -name 'express_hub_????????_??????.sql.gz' -type f -mtime +13 -delete
echo "备份完成 $file"
