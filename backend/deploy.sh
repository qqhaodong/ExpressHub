#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
if [[ ! -f .env ]]; then
  if [[ -z "${API_BIND:-}" ]]; then API_BIND=127.0.0.1; fi
  cat >.env <<ENV
API_SECRET_KEY=$(openssl rand -hex 24)
DB_PASSWORD=$(openssl rand -hex 24)
MYSQL_ROOT_PASSWORD=$(openssl rand -hex 32)
API_BIND=$API_BIND
HTTP_PORT=${HTTP_PORT:-8080}
HTTPS_PORT=${HTTPS_PORT:-8443}
ALLOWED_OWNER_KEYS=${ALLOWED_OWNER_KEYS:-}
ENV
fi
chmod 600 .env
mkdir -p ssl pki
chmod 700 pki
cat > pki/ip.cnf <<CONFIG
[req]
distinguished_name=dn
prompt=no
[dn]
CN=ExpressHub local CA
[issuer]
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid:always
basicConstraints=critical,CA:TRUE,pathlen:0
keyUsage=critical,keyCertSign,cRLSign
[service]
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid:always
subjectAltName=IP:${TLS_IP:-127.0.0.1},IP:127.0.0.1
CONFIG
if [[ ! -f pki/ca.key && ! -f pki/ca.crt ]]; then
  openssl req -x509 -config pki/ip.cnf -extensions issuer -newkey rsa:3072 -nodes -sha256 -days 3650 -out pki/ca.crt -keyout pki/ca.key 2>/dev/null
fi
if [[ ! -e ssl/server.key ]]; then
  openssl genrsa -out ssl/server.key 3072 2>/dev/null
fi
if [[ ! -s ssl/server.crt ]] || ! openssl verify -purpose sslserver -CAfile pki/ca.crt ssl/server.crt >/dev/null 2>&1 || ! openssl x509 -checkend 2592000 -in ssl/server.crt -noout >/dev/null; then
  openssl req -config pki/ip.cnf -new -key ssl/server.key -subj "/CN=ExpressHub" -out pki/server.csr
  openssl x509 -req -in pki/server.csr -CA pki/ca.crt -CAkey pki/ca.key -CAcreateserial -days 730 -sha256 -extfile pki/ip.cnf -extensions service -out pki/next.crt
  openssl verify -CAfile pki/ca.crt -purpose sslserver -verify_ip "${TLS_IP:-127.0.0.1}" pki/next.crt
  if [[ -f ssl/server.crt ]]; then cp ssl/server.crt pki/previous.crt; fi
  mv pki/next.crt ssl/server.crt
fi
test -s ssl/server.crt && test -s ssl/server.key
chmod 644 ssl/server.crt
if [[ "$(id -u)" == 0 ]]; then
  chgrp 10001 ssl ssl/server.key
  chmod 750 ssl
  chmod 640 ssl/server.key
else
  # Docker Desktop translates host permissions. Keep the private directory owner-only.
  chmod 700 ssl
  chmod 600 ssl/server.key
fi
if [[ "${1:-}" == "--prepare" ]]; then exit 0; fi
export TLS_REVISION=$(openssl x509 -in ssl/server.crt -noout -serial)
compose() { docker compose -f docker-compose.with-mysql.yml "$@"; }
previous=$(compose ps -q express-api)
if [[ -n "$previous" ]]; then
  previous=$(docker inspect --format '{{.Image}}' "$previous")
  docker image tag "$previous" express-hub-api:previous
fi
# Build first. A failed build leaves the running API and database untouched.
compose build express-api
if ! compose up -d --no-build --wait --wait-timeout 180; then
  if [[ -n "$previous" ]]; then
    echo "更新未就绪，正在恢复此前的 API 镜像。" >&2
    API_IMAGE=express-hub-api:previous compose up -d --no-deps --no-build --wait --wait-timeout 90 express-api
  fi
  exit 1
fi
compose ps
echo "服务就绪。请从 backend/.env 读取 API_SECRET_KEY，切勿分享数据库密钥。"
openssl x509 -in ssl/server.crt -noout -fingerprint -sha256
