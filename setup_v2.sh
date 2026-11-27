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
<html lang="fr"><head><meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>BiblioSecure</title>
<link rel="stylesheet" href="style.css"></head>
<body>
<header class="topbar">
  <div class="brand"><span class="logo">📚</span><span>BiblioSecure</span></div>
  <div id="user" class="user" hidden>
    <span id="who" class="pill"></span>
    <button id="out" class="btn ghost" type="button">Déconnexion</button>
  </div>
</header>
<main>
  <section id="auth" class="card">
    <h1>Bienvenue</h1>
    <p class="sub">Votre bibliothèque en ligne, sécurisée par conception.</p>
    <div class="tabs">
      <button id="tab-log" class="tab active" type="button">Connexion</button>
      <button id="tab-reg" class="tab" type="button">Inscription</button>
    </div>
    <form id="f">
      <label for="u">Nom d'utilisateur</label>
      <input id="u" name="username" required pattern="[A-Za-z0-9_]{3,30}" autocomplete="username" placeholder="ex. khadija_01">
      <small>3 à 30 caractères : lettres, chiffres, _</small>
      <label for="p">Mot de passe</label>
      <input id="p" name="password" type="password" required minlength="8" maxlength="72" autocomplete="current-password" placeholder="8 caractères minimum">
      <button id="go" class="btn primary" type="submit">Se connecter</button>
    </form>
    <p id="msg" class="msg" role="status" hidden></p>
  </section>
  <section id="lib" hidden>
    <div class="head"><h2>Catalogue</h2><span id="count" class="pill"></span></div>
    <div id="list" class="grid"></div>
  </section>
</main>
<footer>🔒 CSP stricte · JWT 15 min · limitation de débit · conteneurs non-root</footer>
<script src="app.js"></script>
</body></html>
EOF

cat > frontend/style.css <<'EOF'
:root{--bg:#f3f5fb;--card:#fff;--ink:#1c2340;--muted:#6b7392;--brand:#3b5bdb;--brand2:#5f3dc4;--line:#e3e7f3;--err:#c92a2a;--errbg:#fff0f0;--ok:#2b8a3e;--okbg:#ebfbee}
*{box-sizing:border-box}
[hidden]{display:none!important}
body{margin:0;min-height:100vh;display:flex;flex-direction:column;background:var(--bg);color:var(--ink);font-family:system-ui,-apple-system,"Segoe UI",Roboto,Helvetica,Arial,sans-serif}
.topbar{display:flex;justify-content:space-between;align-items:center;padding:14px 28px;background:linear-gradient(90deg,var(--brand),var(--brand2));color:#fff;box-shadow:0 2px 10px rgba(30,40,100,.25)}
.brand{display:flex;align-items:center;gap:10px;font-size:1.25rem;font-weight:700;letter-spacing:.3px}
.logo{font-size:1.6rem}
.user{display:flex;align-items:center;gap:12px}
main{flex:1;width:100%;max-width:960px;margin:0 auto;padding:36px 20px}
.card{max-width:440px;margin:30px auto;background:var(--card);border-radius:16px;padding:32px;box-shadow:0 10px 30px rgba(40,50,120,.12)}
h1{margin:0 0 6px;font-size:1.7rem}
h2{margin:0;font-size:1.5rem}
.sub{margin:0 0 22px;color:var(--muted)}
.tabs{display:flex;background:var(--bg);border-radius:10px;padding:4px;margin-bottom:20px}
.tab{flex:1;border:0;background:transparent;padding:10px;border-radius:8px;font-size:.95rem;font-weight:600;color:var(--muted);cursor:pointer}
.tab.active{background:#fff;color:var(--brand);box-shadow:0 1px 4px rgba(0,0,0,.12)}
label{display:block;margin:14px 0 6px;font-weight:600;font-size:.9rem}
input{width:100%;padding:12px 14px;border:1.5px solid var(--line);border-radius:10px;font-size:1rem;background:#fff;color:var(--ink)}
input:focus{outline:none;border-color:var(--brand);box-shadow:0 0 0 3px rgba(59,91,219,.18)}
small{display:block;margin-top:5px;color:var(--muted);font-size:.78rem}
.btn{border:0;border-radius:10px;padding:11px 18px;font-size:1rem;font-weight:600;cursor:pointer;transition:transform .08s,opacity .2s}
.btn:hover{opacity:.92}.btn:active{transform:scale(.98)}.btn:disabled{opacity:.6;cursor:wait}
.primary{width:100%;margin-top:22px;color:#fff;background:linear-gradient(90deg,var(--brand),var(--brand2))}
.ghost{background:rgba(255,255,255,.18);color:#fff;padding:8px 14px;font-size:.9rem}
.msg{margin:18px 0 0;padding:11px 14px;border-radius:10px;font-size:.92rem;font-weight:500}
.msg.error{background:var(--errbg);color:var(--err);border:1px solid #ffc9c9}
.msg.ok{background:var(--okbg);color:var(--ok);border:1px solid #b2f2bb}
.pill{background:rgba(255,255,255,.2);color:#fff;padding:6px 12px;border-radius:999px;font-size:.85rem;font-weight:600}
.head .pill{background:var(--brand)}
.head{display:flex;align-items:center;gap:14px;margin-bottom:22px}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(250px,1fr));gap:18px}
.book{display:flex;gap:16px;align-items:center;background:var(--card);border-radius:14px;padding:16px;box-shadow:0 4px 14px rgba(40,50,120,.1);transition:transform .15s,box-shadow .15s}
.book:hover{transform:translateY(-3px);box-shadow:0 10px 24px rgba(40,50,120,.18)}
.cover{flex:none;width:52px;height:68px;border-radius:6px 10px 10px 6px;display:flex;align-items:center;justify-content:center;color:#fff;font-size:1.5rem;font-weight:700}
.c0{background:#3b5bdb}.c1{background:#5f3dc4}.c2{background:#0b7285}.c3{background:#c2255c}.c4{background:#e8590c}
.book h3{margin:0 0 4px;font-size:1.02rem}
.book p{margin:0;color:var(--muted);font-size:.9rem}
footer{text-align:center;padding:18px;color:var(--muted);font-size:.82rem}
@media(max-width:520px){.card{padding:24px}.topbar{padding:12px 16px}}
EOF

cat > frontend/app.js <<'EOF'
let token = null, mode = 'login';
const $ = id => document.getElementById(id);

function show(text, kind) {
  const m = $('msg');
  m.textContent = text;
  m.className = 'msg ' + kind;
  m.hidden = !text;
}
function setMode(m) {
  mode = m;
  $('tab-log').classList.toggle('active', m === 'login');
  $('tab-reg').classList.toggle('active', m === 'register');
  $('go').textContent = m === 'login' ? 'Se connecter' : "S'inscrire";
  $('p').autocomplete = m === 'login' ? 'current-password' : 'new-password';
  show('', 'ok');
}
function whoami(t) {
  try { return JSON.parse(atob(t.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))).sub; }
  catch (e) { return ''; }
}
async function submit(ev) {
  ev.preventDefault();
  const btn = $('go'); btn.disabled = true;
  try {
    const r = await fetch('/api/' + (mode === 'login' ? 'login' : 'register'), {
      method: 'POST', headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({username: $('u').value, password: $('p').value})});
    const d = await r.json().catch(() => ({}));
    if (r.status === 429) return show('Trop de tentatives, patientez une minute.', 'error');
    if (!r.ok) return show(d.error || 'Erreur', 'error');
    if (d.token) { token = d.token; $('p').value = ''; return load(); }
    show((d.message || 'Compte créé') + ' : vous pouvez vous connecter.', 'ok');
    setMode('login');
  } catch (e) { show('Erreur réseau', 'error'); }
  finally { btn.disabled = false; }
}
async function load() {
  const r = await fetch('/api/books', {headers: {Authorization: 'Bearer ' + token}});
  if (!r.ok) return show('Accès refusé', 'error');
  const books = await r.json();
  const list = $('list'); list.textContent = '';
  for (const b of books) {
    const card = document.createElement('div'); card.className = 'book';
    const cover = document.createElement('div');
    cover.className = 'cover c' + (b.id % 5); cover.textContent = b.title.charAt(0);
    const info = document.createElement('div');
    const h = document.createElement('h3'); h.textContent = b.title;
    const a = document.createElement('p'); a.textContent = b.author;
    info.append(h, a); card.append(cover, info); list.appendChild(card);
  }
  $('count').textContent = books.length + ' livres';
  $('who').textContent = '👤 ' + whoami(token);
  $('auth').hidden = true; $('lib').hidden = false; $('user').hidden = false;
}
$('f').addEventListener('submit', submit);
$('tab-log').addEventListener('click', () => setMode('login'));
$('tab-reg').addEventListener('click', () => setMode('register'));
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
