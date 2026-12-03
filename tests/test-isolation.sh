#!/usr/bin/env bash
#
# Test mrezne izolacije (AO-6) na tri segmenta.
#
# Ocekivano:
#   frontend : web + app
#   backend  : app + db
#   baza     : samo db
#   - frontend -> baza (5432)   MORA pasti
#   - frontend -> backend (8000) MORA raditi
#   - baza nema objavljen port; port objavljuje samo frontend
#
# Upotreba: VM_IP=192.168.100.10 SSH_KEY=~/.ruo/ssh/id_ruo ./tests/test-isolation.sh

set -euo pipefail

VM_IP="${VM_IP:-192.168.100.10}"
SSH_KEY="${SSH_KEY:-$HOME/.ruo/ssh/id_ruo}"
APP_DIR="${APP_DIR:-/opt/ruo/app}"
ZONE="${ZONE:-ruo.local}"

fail() { echo "FAIL: $*" >&2; exit 1; }
ok()   { echo "  OK: $*"; }

ssh_vm() {
  ssh -i "$SSH_KEY" -o BatchMode=yes -o StrictHostKeyChecking=no \
      -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR "ruo@$VM_IP" "$@"
}

echo "Testiram izolaciju na $VM_IP"

# --- 1. frontend NE SMIJE doci do baze -------------------------------------
out="$(ssh_vm "cd $APP_DIR && docker compose exec -T frontend sh -c 'nc -z -w 3 db.$ZONE 5432 && echo DOSTUPNO || echo BLOKIRANO'")"
case "$out" in
  *BLOKIRANO*) ok "frontend nema put do baze (ocekivano)" ;;
  *DOSTUPNO*)  fail "IZOLACIJA PUKLA: frontend vidi bazu na 5432" ;;
  *)           fail "neocekivan izlaz testa izolacije: $out" ;;
esac

# --- 2. frontend SMIJE doci do backenda ------------------------------------
out="$(ssh_vm "cd $APP_DIR && docker compose exec -T frontend sh -c 'nc -z -w 3 api.$ZONE 8000 && echo DOSTUPNO || echo BLOKIRANO'")"
case "$out" in
  *DOSTUPNO*) ok "frontend vidi backend (ocekivano)" ;;
  *)          fail "frontend ne vidi backend: $out" ;;
esac

# --- 3. portovi ------------------------------------------------------------
listeners="$(ssh_vm "ss -ltn 2>/dev/null | grep -c ':5432' || true")"
[ "$listeners" = "0" ] || fail "baza objavljuje port 5432 na VM-u (nadeno $listeners listenera)"
ok "baza nema objavljen port"

ports="$(ssh_vm "cd $APP_DIR && docker compose ps --format '{{.Name}} {{.Ports}}'")"
echo "$ports" | grep -q 'db-1.*->' && fail "db kontejner ima objavljen port: $ports"
echo "$ports" | grep -q 'backend-1.*->' && fail "backend kontejner ima objavljen port: $ports"
echo "$ports" | grep -q 'frontend-1.*->80' || fail "frontend ne objavljuje port: $ports"
ok "port objavljuje samo frontend"

# --- 4. pripadnost mrezama ------------------------------------------------
nets="$(ssh_vm "cd $APP_DIR && docker compose ps -q | xargs -r docker inspect -f '{{.Name}} {{range \$k,\$v := .NetworkSettings.Networks}}{{\$k}} {{end}}'")"
echo "$nets" | sed 's/^/     /'

front="$(echo "$nets" | grep 'frontend-1' || true)"
back="$(echo "$nets" | grep 'backend-1' || true)"
dbc="$(echo "$nets" | grep 'db-1' || true)"

[ -n "$front" ] || fail "nema frontend kontejnera"
[ -n "$back" ] || fail "nema backend kontejnera"
[ -n "$dbc" ] || fail "nema db kontejnera"

echo "$front" | grep -q '_web' || fail "frontend nije na web mrezi: $front"
echo "$front" | grep -q '_app' || fail "frontend nije na app mrezi: $front"
echo "$front" | grep -q '_db' && fail "frontend je na db mrezi (ne smije biti): $front"

echo "$back" | grep -q '_app' || fail "backend nije na app mrezi: $back"
echo "$back" | grep -q '_db' || fail "backend nije na db mrezi: $back"
echo "$back" | grep -q '_web' && fail "backend je na web mrezi (ne smije biti): $back"

echo "$dbc" | grep -q '_db' || fail "baza nije na db mrezi: $dbc"
echo "$dbc" | grep -Eq '_web|_app' && fail "baza je na web/app mrezi (ne smije biti): $dbc"

ok "raspored po segmentima: frontend(web,app) backend(app,db) baza(db)"

echo "SVE PROSLO: slojevi su mrezno izolovani."
