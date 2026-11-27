#!/bin/bash
# setup_v1.sh : BiblioSecure, version 1 (NON sécurisée, baseline)
set -e
mkdir -p ~/bibliosecure/{frontend,backend,tests}
cd ~/bibliosecure

# ---------------- BACKEND ----------------
cat > backend/requirements.txt <<'EOF'
flask==3.0.3
gunicorn==22.0.0
psycopg2-binary==2.9.9
bcrypt==4.1.3
PyJWT==2.8.0
EOF

cat > backend/app.py <<'EOF'
import os, re, time, datetime
import bcrypt, jwt, psycopg2
from flask import Flask, request, jsonify

app = Flask(__name__)

def secret(name):
    """Lit un secret depuis un fichier (NAME_FILE) ou une variable d'env."""
    path = os.environ.get(name + "_FILE")
    if path:
        with open(path) as f:
            return f.read().strip()
    return os.environ.get(name, "")

def db():
    return psycopg2.connect(
        host=os.environ.get("DB_HOST", "db"),
        dbname=os.environ.get("DB_NAME", "biblio"),
        user=os.environ.get("DB_USER", "biblio"),
        password=secret("DB_PASSWORD"),
    )

def init_db():
    for _ in range(30):
        try:
            conn = db(); break
        except Exception:
            time.sleep(2)
    else:
        raise SystemExit("DB indisponible")
    with conn, conn.cursor() as c:
        c.execute("""CREATE TABLE IF NOT EXISTS users(
            id SERIAL PRIMARY KEY,
            username VARCHAR(30) UNIQUE NOT NULL,
            password_hash TEXT NOT NULL)""")
        c.execute("""CREATE TABLE IF NOT EXISTS books(
            id SERIAL PRIMARY KEY,
            title TEXT NOT NULL, author TEXT NOT NULL)""")
        c.execute("SELECT COUNT(*) FROM books")
        if c.fetchone()[0] == 0:
            c.executemany("INSERT INTO books(title, author) VALUES (%s,%s)", [
                ("Le Petit Prince", "A. de Saint-Exupéry"),
                ("1984", "George Orwell"),
                ("L'Étranger", "Albert Camus"),
                ("Les Misérables", "Victor Hugo"),
                ("Clean Code", "Robert C. Martin")])
    conn.close()

USER_RE = re.compile(r"^[A-Za-z0-9_]{3,30}$")

def valid(u, p):
    return (isinstance(u, str) and isinstance(p, str)
            and USER_RE.match(u) and 8 <= len(p) <= 72)

@app.post("/api/register")
def register():
    d = request.get_json(silent=True) or {}
    u, p = d.get("username"), d.get("password")
    if not valid(u, p):
        return jsonify(error="Entrées invalides (user 3-30 car. alphanum, mdp 8-72 car.)"), 400
    h = bcrypt.hashpw(p.encode(), bcrypt.gensalt()).decode()
    try:
        with db() as conn, conn.cursor() as c:
            c.execute("INSERT INTO users(username, password_hash) VALUES (%s,%s)", (u, h))
    except psycopg2.errors.UniqueViolation:
        return jsonify(error="Utilisateur existant"), 409
    return jsonify(message="Compte créé"), 201

@app.post("/api/login")
def login():
    d = request.get_json(silent=True) or {}
    u, p = d.get("username"), d.get("password")
    if not valid(u, p):
        return jsonify(error="Identifiants invalides"), 401
    with db() as conn, conn.cursor() as c:
        c.execute("SELECT password_hash FROM users WHERE username=%s", (u,))
        row = c.fetchone()
    if not row or not bcrypt.checkpw(p.encode(), row[0].encode()):
        return jsonify(error="Identifiants invalides"), 401
    token = jwt.encode(
        {"sub": u, "exp": datetime.datetime.utcnow() + datetime.timedelta(minutes=15)},
        secret("JWT_SECRET"), algorithm="HS256")
    return jsonify(token=token)

@app.get("/api/books")
def books():
    auth = request.headers.get("Authorization", "")
    if not auth.startswith("Bearer "):
        return jsonify(error="Token manquant"), 401
    try:
        jwt.decode(auth[7:], secret("JWT_SECRET"), algorithms=["HS256"])
    except jwt.PyJWTError:
        return jsonify(error="Token invalide"), 401
    with db() as conn, conn.cursor() as c:
        c.execute("SELECT id, title, author FROM books ORDER BY id")
        rows = c.fetchall()
    return jsonify([{"id": r[0], "title": r[1], "author": r[2]} for r in rows])

@app.get("/api/health")
def health():
    return jsonify(status="ok")

init_db()
EOF

cat > backend/Dockerfile <<'EOF'
# VERSION NON SECURISEE (baseline) : image lourde, non épinglée, root
FROM python:latest
WORKDIR /app
COPY . .
RUN pip install -r requirements.txt
EXPOSE 5000
CMD ["gunicorn", "-b", "0.0.0.0:5000", "app:app"]
EOF

# ---------------- FRONTEND ----------------
cat > frontend/index.html <<'EOF'
<!DOCTYPE html>
<html lang="fr"><head><meta charset="UTF-8"><title>BiblioSecure</title>
<style>
body{font-family:sans-serif;max-width:520px;margin:30px auto}
input,button{display:block;margin:6px 0;padding:8px;width:100%;box-sizing:border-box}
#msg{color:#b00}
</style></head><body>
<h1>BiblioSecure</h1>
<div id="auth">
  <input id="u" placeholder="Nom d'utilisateur">
  <input id="p" type="password" placeholder="Mot de passe (8+ car.)">
  <button onclick="act('register')">S'inscrire</button>
  <button onclick="act('login')">Se connecter</button>
</div>
<p id="msg"></p>
<div id="lib" hidden><h2>Livres</h2><ul id="list"></ul><button onclick="logout()">Déconnexion</button></div>
<script>
let token=null;
const msg=document.getElementById('msg');
async function act(a){
  const r=await fetch('/api/'+a,{method:'POST',headers:{'Content-Type':'application/json'},
    body:JSON.stringify({username:u.value,password:p.value})});
  const d=await r.json();
  msg.textContent=d.error||d.message||'';
  if(d.token){token=d.token;load();}
}
async function load(){
  const r=await fetch('/api/books',{headers:{Authorization:'Bearer '+token}});
  if(!r.ok){msg.textContent='Accès refusé';return;}
  const list=document.getElementById('list');list.innerHTML='';
  for(const b of await r.json()){
    const li=document.createElement('li');
    li.textContent=b.title+' - '+b.author;list.appendChild(li);}
  document.getElementById('auth').hidden=true;
  document.getElementById('lib').hidden=false;
}
function logout(){token=null;location.reload();}
</script></body></html>
EOF

cat > frontend/nginx.conf <<'EOF'
server {
    listen 80;
    root /usr/share/nginx/html;
    index index.html;
    location /api/ {
        proxy_pass http://backend:5000;
    }
}
EOF

cat > frontend/Dockerfile <<'EOF'
FROM nginx:latest
COPY index.html /usr/share/nginx/html/index.html
COPY nginx.conf /etc/nginx/conf.d/default.conf
EOF

# ---------------- COMPOSE v1 (NON SECURISE) ----------------
cat > docker-compose.v1.yml <<'EOF'
services:
  db:
    image: postgres:latest
    environment:
      POSTGRES_USER: biblio
      POSTGRES_PASSWORD: admin
      POSTGRES_DB: biblio
    ports:
      - "5432:5432"          # BDD exposée : mauvaise pratique
  backend:
    build: ./backend
    environment:
      DB_PASSWORD: admin
      JWT_SECRET: secret123  # secret faible et en clair
    ports:
      - "5000:5000"          # API exposée directement
    depends_on:
      - db
  frontend:
    build: ./frontend
    ports:
      - "80:80"
    depends_on:
      - backend
EOF

echo "OK : projet créé dans ~/bibliosecure"
