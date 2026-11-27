#!/bin/bash
# Test de regression : fonctionnel + securite
B=localhost; OK=0; KO=0
check() { if [ "$2" = "$3" ]; then echo "PASS  $1"; OK=$((OK+1)); else echo "FAIL  $1 (attendu=$3 obtenu=$2)"; KO=$((KO+1)); fi; }
U="reg$RANDOM"
H='Content-Type: application/json'
check "register" "$(curl -s -o /dev/null -w %{http_code} -X POST $B/api/register -H "$H" -d "{\"username\":\"$U\",\"password\":\"Motdepasse123\"}")" 201
TOKEN=$(curl -s -X POST $B/api/login -H "$H" -d "{\"username\":\"$U\",\"password\":\"Motdepasse123\"}" | python3 -c 'import sys,json;print(json.load(sys.stdin).get("token",""))')
check "login retourne un jeton" "$([ -n "$TOKEN" ] && echo oui || echo non)" oui
check "books avec jeton" "$(curl -s -o /dev/null -w %{http_code} $B/api/books -H "Authorization: Bearer $TOKEN")" 200
check "books sans jeton refuse" "$(curl -s -o /dev/null -w %{http_code} $B/api/books)" 401
check "jeton falsifie refuse" "$(curl -s -o /dev/null -w %{http_code} $B/api/books -H 'Authorization: Bearer eyJhbGciOiJub25lIn0.eyJzdWIiOiJhZG1pbiJ9.')" 401
check "injection SQL rejetee" "$(curl -s -o /dev/null -w %{http_code} -X POST $B/api/login -H "$H" -d '{"username":"a'"'"' OR 1=1--","password":"x"}')" 401
check "API 5000 non exposee" "$(curl -s -o /dev/null -w %{http_code} --max-time 3 $B:5000/api/health)" 000
check "BDD 5432 non exposee" "$(timeout 3 bash -c 'echo > /dev/tcp/127.0.0.1/5432' 2>/dev/null && echo ouvert || echo ferme)" ferme
check "header X-Frame-Options" "$(curl -sI $B/ | grep -ci 'x-frame-options: deny')" 1
check "version nginx masquee" "$(curl -sI $B/ | grep -i '^server:' | grep -c '[0-9]\.[0-9]')" 0
check "backend non-root" "$(docker exec bibliosecure-backend-1 id -u)" 10001
check "backend lecture seule" "$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}}' bibliosecure-backend-1)" true
echo "----"; echo "Resultat : $OK reussis, $KO echecs"; [ $KO -eq 0 ]
