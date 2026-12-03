
#!/usr/bin/env bash

# Test DNS zone projekta (AO-7, AO-8): autoritativnost, A i PTR zapisi,

# te da u kodu aplikacije nema IP adresa.

set -uo pipefail



VM_IP="${VM_IP:-192.168.100.10}"

ZONE="${ZONE:-ruo.local}"



fail() { echo "FAIL: $*" >&2; exit 1; }

ok() { echo " OK: $*"; }



query() {

dig +short +time=3 +tries=2 "$1" "$2" "@$VM_IP" 2>/dev/null || true

}



echo "Testiram zonu $ZONE na @$VM_IP"



soa="$(query "$ZONE" SOA | head -1)"

[ -n "$soa" ] || fail "nema SOA zapisa za $ZONE (je li named pokrenut i zona ucitana?)"

ok "SOA: $soa"



ns="$(query "$ZONE" NS | head -1)"

[ -n "$ns" ] || fail "nema NS zapisa za $ZONE"

ok "NS: $ns"



flags="$(dig +noall +comments "$ZONE" SOA "@$VM_IP" 2>/dev/null | grep -o 'flags: [a-z ]*' | head -1 || true)"

case "$flags" in

*" aa"*) ok "odgovor je autoritativan (aa)" ;;

"") fail "BIND ne odgovara na SOA upit" ;;

*) fail "odgovor nije autoritativan (flags: $flags)" ;;

esac



check_a() {

local name="$1" expected="$2" got

got="$(query "$name.$ZONE" A | head -1)"

[ "$got" = "$expected" ] || fail "$name.$ZONE -> '$got' (ocekivano '$expected')"

ok "$name.$ZONE = $got"

}

check_a web "172.28.10.10"

check_a api "172.28.30.20"

check_a db "172.28.20.30"



check_ptr() {

local ip="$1" expected="$2" got

got="$(dig +short +time=3 +tries=2 -x "$ip" "@$VM_IP" 2>/dev/null | head -1 || true)"

[ "$got" = "$expected" ] || fail "PTR $ip -> '$got' (ocekivano '$expected')"

ok "PTR $ip = $got"

}

check_ptr 172.28.10.10 "web.$ZONE."

check_ptr 172.28.30.20 "api.$ZONE."

check_ptr 172.28.20.30 "db.$ZONE."



if grep -Eq '([0-9]{1,3}\.){3}[0-9]{1,3}' app/backend/main.py app/frontend/app.js 2>/dev/null; then

fail "u kodu aplikacije ima IP adresa (AO-7 trazi imena)"

fi

ok "u kodu aplikacije nema IP adresa"



echo "SVE PROSLO: DNS zona je ispravna."

