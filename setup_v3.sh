#!/bin/bash
# setup_v3.sh : ajoute TLS à la v2 (à lancer après setup_v1.sh et setup_v2.sh)
set -e
cd ~/bibliosecure
[ -f secrets/tls.key ] || openssl req -x509 -newkey rsa:2048 -nodes -keyout secrets/tls.key -out secrets/tls.crt -days 365 -subj "/CN=localhost" 2>/dev/null
chmod 644 secrets/tls.*
sed 's|listen 8080;|listen 8080;\n    listen 8443 ssl;\n    ssl_certificate /run/secrets/tls_cert;\n    ssl_certificate_key /run/secrets/tls_key;\n    ssl_protocols TLSv1.2 TLSv1.3;\n    add_header Strict-Transport-Security "max-age=63072000" always;|' frontend/nginx.conf > frontend/nginx-tls.conf
chmod 644 frontend/nginx-tls.conf
cat > docker-compose.tls.yml <<'EOF'
services:
  frontend:
    ports: !override ["443:8443"]
    volumes:
      - ./frontend/nginx-tls.conf:/etc/nginx/conf.d/default.conf:ro
    secrets: [tls_cert, tls_key]
secrets:
  tls_cert: {file: ./secrets/tls.crt}
  tls_key:  {file: ./secrets/tls.key}
EOF
echo "OK : TLS prêt (docker compose -f docker-compose.v2.yml -f docker-compose.tls.yml up -d)"
