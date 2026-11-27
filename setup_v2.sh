#!/bin/bash
# setup_v2.sh : BiblioSecure, version 2 (DURCIE)
set -e
cd ~/bibliosecure

# ---------- .gitignore / .dockerignore ----------
echo "secrets/" > .gitignore
for d in backend frontend; do
cat > $d/.dockerignore <<'EOF'
.git
.env
*.md
secrets
__pycache__
tests
EOF
done

# ---------- SECRETS (générés aléatoirement, jamais dans l'image) ----------
mkdir -p secrets
[ -f secrets/db_password ] || openssl rand -hex 24 > secrets/db_password
[ -f secrets/jwt_secret ]  || openssl rand -hex 32 > secrets/jwt_secret
chmod 644 secrets/*
chmod 700 secrets

# ---------- BACKEND ----------
cat > backend/requirements.txt <<'EOF'
flask==3.0.3
gunicorn==23.0.0
psycopg2-binary>=2.9.10
bcrypt==4.1.3
PyJWT>=2.14.0
EOF

cat > backend/Dockerfile <<'EOF'
# ---- Étape 1 : build (outils jetés après) ----
FROM python:3.12-slim AS builder
WORKDIR /build
COPY requirements.txt .
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

# ---- Étape 2 : image finale minimale ----
FROM python:3.12-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
RUN useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin appuser
WORKDIR /app
COPY --from=builder /install /usr/local
COPY --chown=root:root --chmod=644 app.py .
USER 10001
EXPOSE 5000
CMD ["gunicorn", "-b", "0.0.0.0:5000", "-w", "2", "--preload", "--worker-tmp-dir", "/dev/shm", "app:app"]
EOF

# ---------- FRONTEND (sans script inline, pour une CSP stricte) ----------
cat > frontend/index.html <<'EOF'
<!DOCTYPE html>
<html lang="fr"><head><meta charset="UTF-8"><title>BiblioSecure</title>
<link rel="stylesheet" href="style.css"></head><body>
<h1>BiblioSecure</h1>
<div id="auth">
  <input id="u" placeholder="Nom d'utilisateur" autocomplete="username">
  <input id="p" type="password" placeholder="Mot de passe (8+ car.)" autocomplete="current-password">
  <button id="reg">S'inscrire</button>
  <button id="log">Se connecter</button>
</div>
<p id="msg"></p>
<div id="lib" hidden><h2>Livres</h2><ul id="list"></ul><button id="out">Déconnexion</button></div>
<script src="app.js"></script>
</body></html>
EOF

cat > frontend/style.css <<'EOF'
body{font-family:sans-serif;max-width:520px;margin:30px auto}
input,button{display:block;margin:6px 0;padding:8px;width:100%;box-sizing:border-box}
#msg{color:#b00}
EOF

cat > frontend/app.js <<'EOF'
let token = null;
const $ = id => document.getElementById(id);
async function act(a) {
  try {
    const r = await fetch('/api/' + a, {method: 'POST',
      headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({username: $('u').value, password: $('p').value})});
    const d = await r.json().catch(() => ({}));
    $('msg').textContent = d.error || d.message ||
      (r.status === 429 ? 'Trop de tentatives, patientez' : '');
    if (d.token) { token = d.token; load(); }
  } catch (e) { $('msg').textContent = 'Erreur réseau'; }
}
async function load() {
  const r = await fetch('/api/books', {headers: {Authorization: 'Bearer ' + token}});
  if (!r.ok) { $('msg').textContent = 'Accès refusé'; return; }
  const list = $('list'); list.textContent = '';
  for (const b of await r.json()) {
    const li = document.createElement('li');
    li.textContent = b.title + ' - ' + b.author;   // textContent : pas de XSS
    list.appendChild(li);
  }
  $('auth').hidden = true; $('lib').hidden = false;
}
$('reg').addEventListener('click', () => act('register'));
$('log').addEventListener('click', () => act('login'));
$('out').addEventListener('click', () => { token = null; location.reload(); });
EOF

cat > frontend/nginx.conf <<'EOF'
limit_req_zone $binary_remote_addr zone=auth:10m rate=5r/m;
limit_req_zone $binary_remote_addr zone=api:10m rate=10r/s;
limit_req_status 429;

server {
    listen 8080;
    server_tokens off;
    client_max_body_size 10k;
    root /usr/share/nginx/html;
    index index.html;

    add_header X-Content-Type-Options "nosniff" always;
    add_header X-Frame-Options "DENY" always;
    add_header Referrer-Policy "no-referrer" always;
    add_header Content-Security-Policy "default-src 'self'; frame-ancestors 'none'" always;
    add_header Permissions-Policy "geolocation=(), camera=(), microphone=()" always;

    location = /api/login    { limit_req zone=auth burst=3 nodelay; include /etc/nginx/proxy.inc; }
    location = /api/register { limit_req zone=auth burst=3 nodelay; include /etc/nginx/proxy.inc; }
    location /api/           { limit_req zone=api burst=20 nodelay; include /etc/nginx/proxy.inc; }
}
EOF

cat > frontend/proxy.inc <<'EOF'
proxy_pass http://backend:5000;
proxy_set_header Host $host;
proxy_set_header X-Real-IP $remote_addr;
EOF

cat > frontend/Dockerfile <<'EOF'
FROM nginxinc/nginx-unprivileged:1.28-alpine
COPY index.html app.js style.css /usr/share/nginx/html/
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY proxy.inc /etc/nginx/proxy.inc
EOF

# ---------- COMPOSE v2 (DURCI) ----------
cat > docker-compose.v2.yml <<'EOF'
name: bibliosecure

services:
  db:
    image: postgres:17-alpine
    environment:
      POSTGRES_USER: biblio
      POSTGRES_DB: biblio
      POSTGRES_PASSWORD_FILE: /run/secrets/db_password
    secrets: [db_password]
    volumes: [dbdata:/var/lib/postgresql/data]
    networks: [data]                       # aucun port publié
    read_only: true
    tmpfs: [/tmp, /run/postgresql]
    security_opt: ["no-new-privileges:true"]
    cap_drop: [ALL]
    cap_add: [CHOWN, SETUID, SETGID, FOWNER, DAC_OVERRIDE]
    pids_limit: 100
    mem_limit: 256m
    cpus: 0.5
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U biblio -d biblio"]
      interval: 5s
      timeout: 3s
      retries: 10
    restart: unless-stopped

  backend:
    build: ./backend
    image: bibliosecure-backend:v2
    environment:
      DB_HOST: db
      DB_NAME: biblio
      DB_USER: biblio
      DB_PASSWORD_FILE: /run/secrets/db_password
      JWT_SECRET_FILE: /run/secrets/jwt_secret
    secrets: [db_password, jwt_secret]
    networks: [app, data]                  # pas d'accès Internet, pas de port publié
    read_only: true
    tmpfs: [/tmp]
    security_opt: ["no-new-privileges:true"]
    cap_drop: [ALL]
    pids_limit: 100
    mem_limit: 256m
    cpus: 0.5
    depends_on:
      db: {condition: service_healthy}
    healthcheck:
      test: ["CMD", "python", "-c", 'import urllib.request;urllib.request.urlopen("http://127.0.0.1:5000/api/health")']
      interval: 10s
      timeout: 3s
      retries: 5
    restart: unless-stopped

  frontend:
    build: ./frontend
    image: bibliosecure-frontend:v2
    ports: ["80:8080"]                     # seul point d'entrée
    networks: [edge, app]
    read_only: true
    tmpfs: [/tmp]
    security_opt: ["no-new-privileges:true"]
    cap_drop: [ALL]
    pids_limit: 50
    mem_limit: 128m
    cpus: 0.25
    depends_on:
      backend: {condition: service_healthy}
    healthcheck:
      test: ["CMD", "wget", "-qO-", "http://127.0.0.1:8080/"]
      interval: 10s
      timeout: 3s
      retries: 5
    restart: unless-stopped

networks:
  edge: {}                                 # exposé à l'extérieur (frontend seul)
  app:  {internal: true}                   # frontend <-> backend, sans Internet
  data: {internal: true}                   # backend <-> db, sans Internet

volumes:
  dbdata: {}

secrets:
  db_password: {file: ./secrets/db_password}
  jwt_secret:  {file: ./secrets/jwt_secret}
EOF
chmod 644 frontend/index.html frontend/app.js frontend/style.css frontend/nginx.conf frontend/proxy.inc backend/app.py backend/requirements.txt
echo "OK : version durcie prête (docker-compose.v2.yml)"
