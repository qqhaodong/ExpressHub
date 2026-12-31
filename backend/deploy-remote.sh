#!/usr/bin/env bash
# Upload source and the canonical schema only. Never send a workstation .env or private key.
set -euo pipefail
cd "$(dirname "$0")/.."
host="${1:?请指定已配置的 SSH 主机别名或用户名@IP}"
[[ "$host" != -* ]] || { echo "无效 SSH 主机" >&2; exit 2; }
ip="${TLS_IP:-$(ssh -G "$host" | awk '$1 == "hostname" {print $2}')}"
ip=$(python3 -c 'import ipaddress,sys;print(ipaddress.IPv4Address(sys.argv[1]))' "$ip")
ssh_args=(-o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=12)
session_dir=$(mktemp -d)
socket="${EXPRESS_SSH_SOCKET:-$session_dir/control}"
ssh_args+=(-o ControlMaster=auto -o ControlPath="$socket" -o ControlPersist=90)
cleanup() {
  if [[ "$socket" == "$session_dir/control" && -S "$socket" ]]; then
    ssh -S "$socket" -O exit "$host" >/dev/null 2>&1 || true
  fi
  rmdir "$session_dir" || true
}
trap cleanup EXIT
remote() { ssh "${ssh_args[@]}" "$host" "$@"; }
remote 'set -eu; command -v docker >/dev/null; docker compose version; if [ -d /opt/express-hub ] && [ ! -f /opt/express-hub/.express-managed ]; then echo "unmanaged directory" >&2; exit 1; fi; install -m 700 -d /opt/express-hub; touch /opt/express-hub/.express-managed'
COPYFILE_DISABLE=1 tar --exclude='__pycache__' --exclude='*.pyc' -cf - \
  backend/api backend/db/02-grants.sh backend/deploy.sh backend/Dockerfile \
  backend/.dockerignore backend/requirements*.txt backend/docker-compose*.yml \
  backend/backup.sh docs/database/schema.sql \
  | remote 'cd /opt/express-hub && tar -xf -'
remote "cd /opt/express-hub/backend && TLS_IP=$ip API_BIND=0.0.0.0 ./deploy.sh && curl --fail --silent --show-error http://127.0.0.1:8080/api/v1/health"
umask 077
config="${HOME}/.config/expresshub"
mkdir -p "$config"
chmod 700 "$config"
remote 'cd /opt/express-hub/backend && cat pki/ca.crt' > "$config/remote.crt.new"
remote 'cd /opt/express-hub/backend && cat ssl/server.crt' > "$config/server.crt.new"
remote 'cd /opt/express-hub/backend && sed -n "s/^API_SECRET_KEY=//p" .env' > "$config/api-key.new"
test -s "$config/api-key.new" && openssl x509 -in "$config/remote.crt.new" -noout -checkend 0
openssl verify -CAfile "$config/remote.crt.new" -verify_ip "$ip" "$config/server.crt.new"
mv "$config/server.crt.new" "$config/server.crt"
mv "$config/remote.crt.new" "$config/remote.crt"
mv "$config/api-key.new" "$config/api-key"
curl -fsS --noproxy '*' --max-time 15 --cacert "$config/remote.crt" "https://$ip:8443/api/v1/health"
echo "API 密钥仅保存在服务器配置和 $config/api-key。公开客户端使用系统信任的 HTTPS 证书，部署后请配置受信任的 HTTPS 入口。"
