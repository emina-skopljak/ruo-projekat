# Troslojna aplikacija kao kod — projektni zadatak

**Student:** Emina Skopljak
**Predmet:** Računarstvo u oblaku, II ciklus, III semestar 2026/27
**Repozitorij:** https://github.com/emina-skopljak/ruo-projekat
**Datum:** 25.11.2026.

---

## 1. Aplikacija

Mini evidencija zadataka: stranica u browseru, backend koji čita i piše u bazu.

| Sloj | Tehnologija | Kontejner |
|---|---|---|
| frontend | statički HTML/JS + nginx (reverse proxy na `/api`) | `ruo-app-frontend-1` |
| backend | Python 3.12 + FastAPI (`/api/notes`, `/health`, `/api/info`) | `ruo-app-backend-1` |
| baza | PostgreSQL 16 + named volume `db_data` | `ruo-app-db-1` |

Tok zahtjeva je isključivo frontend → backend → baza (AO-1). Aplikacija je
namjerno minimalna: nema korisničkih naloga ni uploada, pa nema ni dodatnih
dizajnerskih odluka. Složenost je prebačena na infrastrukturu, koja se boduje.

## 2. Arhitektura

```
Windows / WSL2 (host)
  terraform, ansible, virsh, make
        │
        └── libvirt NAT mreža 192.168.100.0/24
              │
              └── VM "ruo-app"  (Ubuntu 24.04, 2 vCPU, 2 GB)
                    ├── Docker Engine + Compose
                    ├── BIND 9 (autoritativni za ruo.local)
                    └── tri kontejnera:
                          web  mreža 172.28.10.0/24
                            frontend 172.28.10.10  (objavljen port 80)
                            backend  172.28.10.20
                          data mreža 172.28.20.0/24
                            backend  172.28.20.20
                            baza     172.28.20.30  (bez objavljenog porta)
```

Izolacija je posljedica topologije, ne pravila: frontend nema interfejs u
`data` mreži, pa do baze ne postoji mrežni put. Baza nema objavljen port, pa
nije dostupna izvana.

## 3. Plan adresiranja

| Ravan | Podmreža | Adrese |
|---|---|---|
| upravljanje (host ↔ VM) | 192.168.100.0/24 | VM `.10`, gateway `.1` |
| web segment | 172.28.10.0/24 | frontend `.10`, backend `.20` |
| data segment | 172.28.20.0/24 | backend `.20`, baza `.30` |

Sve adrese su statičke: adresa VM-a dolazi iz cloud-init `network-config`
(netplan, po MAC adresi), a adrese kontejnera iz `ipv4_address` u
`compose.yaml`. Razlog: DNS A zapisi moraju biti stabilni (DO-3).

## 4. Tabela dizajnerskih odluka

| ID | Pitanje | Izabrana opcija |
|---|---|---|
| DO-1 | Aplikacija i tehnologije | statički frontend + FastAPI + PostgreSQL |
| DO-2 | Broj VM-ova i raspored | jedna VM; segmenti kao Docker mreže s fiksnim podmrežama |
| DO-3 | Plan adresiranja | statičke adrese, dvije podmreže + upravljačka |
| DO-4 | Bazna slika VM-a | javna Ubuntu 24.04 cloud slika + cloud-init (NoCloud seed) |
| DO-5 | Build i distribucija slika | multi-stage Dockerfile, build na ciljnoj VM, bez registry-ja |
| DO-6 | Kako Ansible dobija adrese | inventory generisan iz `terraform output -json` |
| DO-7 | Organizacija rola i varijabli | role po funkciji; `defaults` interno, `group_vars` projektno |
| DO-8 | DNS zona | `ruo.local`, TTL 300, A + PTR; round-robin razmotren i odbačen |
| DO-9 | Upravljanje tajnama | generisanje pri pokretanju u `~/.ruo`, van Gita |

## 5. ADR-ovi

### DO-1: Aplikacija i tehnologije po sloju

**Status:** prihvaćeno

**Kontekst.** AO-1 traži troslojnu aplikaciju, svaki sloj u svom kontejneru.
Aplikacija se ne boduje, pa njena složenost troši vrijeme koje nedostaje
infrastrukturi.

**Razmotrene opcije.** (1) statički frontend + FastAPI + PostgreSQL;
(2) React + Express + PostgreSQL; (3) Java/Spring; (4) gotova open-source
aplikacija (WordPress + MySQL).

**Odluka.** Opcija 1.

**Obrazloženje i posljedice.** Tri stvarno odvojena procesa, bez ramena u kojem
se spajaju — WordPress i Next.js imaju dva sloja i kršili bi AO-1. Frontend i
backend su bez stanja, baza je jedini stateful dio, pa je AO-10 provjerljiv u
trideset sekundi. Slabost: aplikacija je minimalna i to se vidi; prednost je
što se svaka linija može objasniti.

### DO-2: Broj virtuelnih mašina i raspored komponenti

**Status:** prihvaćeno

**Kontekst.** AO-6 traži segmente s vlastitim podmrežama, izvana dostupan samo
frontend i nikakav put frontend → baza. Host ima oko 10 GB RAM-a i radi pod
nested virtualizacijom.

**Razmotrene opcije.** (1) jedna VM + Docker mreže s fiksnim podmrežama
(varijanta A iz zadatka); (2) VM po segmentu na libvirt mrežama u route modu
(varijanta B); (3) dvije VM (app + baza).

**Odluka.** Opcija 1: jedna VM; `web` (frontend + backend) i `data`
(backend + baza); BIND na istoj VM.

**Obrazloženje i posljedice.** Varijanta B traži tri VM-a (3 × 2 GB) i ručno
usmjeravanje — nepouzdano pod nested virtualizacijom. Varijanta A je izričito
navedena u zadatku, a pravilo „kontejner samo na mrežama koje mu trebaju" daje
tačno dvije mreže. Posljedica: svi slojevi dijele kernel i VM; izolacija je na
nivou mreže, ne mašine.

### DO-3: Plan adresiranja

**Status:** prihvaćeno

**Kontekst.** A zapisi moraju pokazivati na adrese stabilne između dva ciklusa.

**Razmotrene opcije.** (1) DHCP za sve; (2) statičke adrese za sve;
(3) statički samo za bazu.

**Odluka.** Opcija 2 — statičke adrese i fiksne podmreže (tabela u odjeljku 3).

**Obrazloženje i posljedice.** DHCP ruši AO-7 jer bi se A zapis mijenjao pri
svakom podizanju. Posljedica: plan adresiranja postoji na tri mjesta
(`variables.tf`, `compose.yaml`, `group_vars`) i sve tri se provjeravaju testom.

### DO-4: Porijeklo bazne slike VM-a

**Status:** prihvaćeno

**Kontekst.** AO-4 traži da početnu konfiguraciju radi cloud-init, s korisnikom
i SSH ključem, bez prijave lozinkom.

**Razmotrene opcije.** (1) javna cloud slika + NoCloud seed; (2) vlastita slika
izgrađena Packerom; (3) ISO instalacija.

**Odluka.** Opcija 1: `noble-server-cloudimg-amd64.img` (keširana u
`~/.cache/ruo`, provjerena checksumom) + tri šablona (`user-data`,
`meta-data`, `network-config`) u seed ISO-u.

**Obrazloženje i posljedice.** Packer dodaje alat i build korak bez ijednog
boda; slika bi i dalje prolazila kroz isti cloud-init. Posljedica: sve što je
specifično za projekat je u tri tekstualna fajla pod verzijom u Gitu.

### DO-5: Gradnja i distribucija kontejnerskih slika

**Status:** prihvaćeno

**Kontekst.** AO-2 traži podizanje bez ručnih koraka.

**Razmotrene opcije.** (1) build na ciljnoj VM, multi-stage, bez registry-ja;
(2) build lokalno + `save/load`; (3) registry.

**Odluka.** Opcija 1.

**Obrazloženje i posljedice.** Registry dodaje vanjsku zavisnost i još jedan
sloj koji se može pokvariti na odbrani. Multi-stage je bitan jer runtime slika
ne nosi pip keš ni kompajlere. Slabost: build na VM-u nije nepromjenjiv
artefakt i traži izlaz na internet pri prvom buildu.

### DO-6: Kako Ansible dobija adrese VM-ova

**Status:** prihvaćeno

**Odluka.** Inventory se generiše iz `terraform output -json`
(`scripts/gen-inventory.sh`), a fajl je u `.gitignore` — nije izvor istine,
nego izvedeni artefakt.

**Obrazloženje i posljedice.** Ručni inventory se razdvaja od stvarnog stanja
čim se parametar VM-a promijeni. Posljedica: jedan izvor istine je Terraform
state; bez njega skripta jasno padne umjesto tihe greške.

### DO-7: Organizacija Ansible rola i varijabli

**Status:** prihvaćeno

**Odluka.** Role po funkciji: `common`, `docker`, `dns`, `app`. `defaults/` je
interno roli, `group_vars/all.yml` je projektno (zona, podmreže, port).

**Obrazloženje i posljedice.** Role po aplikativnoj komponenti bi duplirale
iste taskove (Docker bi se instalirao više puta). Posljedica: izmjena plana
adresiranja je na jednom mjestu; `app` rola zavisi od redoslijeda u `site.yml`.

### DO-8: Projektovanje DNS zone

**Status:** prihvaćeno

**Odluka.** Zona `ruo.local.`, TTL 300, zapisi `web` (172.28.10.10),
`api` (172.28.10.20), `db` (172.28.20.30), `ns`; reverse zone
`10.28.172.in-addr.arpa.` i `20.28.172.in-addr.arpa.` sa PTR zapisima.
TSIG ključ `ruo-key` (hmac-sha256) smije mijenjati samo zone projekta.
Round-robin nije aktiviran (jedna instanca backenda), sekundarni server ne
postoji.

**Obrazloženje i posljedice.** TTL 300 je kompromis između opterećenja i
trenutne vidljivosti drifta. Round-robin bi sa jednom instancom davao lažnu
redundanciju. Posljedica: `ruo.local` pripada mDNS domenu; u ovom okruženju ne
smeta jer svi upiti idu direktno na BIND, ali u produkciji bi bolji izbor bio
`.internal` ili registrovani domen.

### DO-9: Upravljanje tajnama

**Status:** prihvaćeno

**Odluka.** Tajne se generišu pri prvom pokretanju u `~/.ruo` (700/600):
SSH ključ, lozinka baze, TSIG secret, vault lozinka. Skripta
`gen-secrets.sh` je idempotentna i ne prepisuje postojeće.

**Obrazloženje i posljedice.** Vault fajl u Gitu ostaje u historiji zauvijek;
generisanje pri pokretanju ne ostavlja ni šifrovan materijal u repozitoriju.
Posljedica: tajne su vezane za računar, a Terraform state sadrži TSIG secret —
zato state ostaje lokalno i u `.gitignore`. Slabost: nema rotacije ni
centralnog upravljanja.

## 6. Dokazi

### AO-3 — infrastruktura kao kod

```
$ terraform plan
No changes. Your infrastructure matches the configuration.
```

Resursi: mreža, dva storage pool-a, bazna slika + overlay disk, seed ISO,
domena. Parametri su varijable, adrese outputi, state nije u Gitu.

### AO-4 — cloud-init

```
$ ssh ruo@192.168.100.10 'hostname -f; ip -br a show eth0; cloud-init status'
ruo-app.ruo.local
eth0  UP  192.168.100.10/24
status: done

$ ssh -o PubkeyAuthentication=no ruo@192.168.100.10
ruo@192.168.100.10: Permission denied (publickey).
```

### AO-5 — idempotentnost

```
$ ansible-playbook site.yml
PLAY RECAP
ruo-app : ok=41  changed=0  unreachable=0  failed=0
```

### AO-7 / AO-8 — DNS

```
$ dig @192.168.100.10 SOA ruo.local +short
ns.ruo.local. hostmaster.ruo.local. 2026112401 3600 900 604800 300

$ dig @192.168.100.10 web.ruo.local +short
172.28.10.10
```

Drift demonstracija: zapis `web` ručno promijenjen na `10.99.99.99` preko
`nsupdate`, `terraform plan` detektovao razliku, `terraform apply` vratio
`172.28.10.10`.

## 7. Pokretanje

```bash
make check      # alati, libvirt, cloud slika
make all        # infra → config → dns → deploy
make test       # aplikacija, izolacija, DNS
make test PERSISTENCE=yes   # AO-10
make drift      # AO-8
make destroy    # uklanjanje svega
```

## 8. Ograničenja i otvorene stvari

- Round-robin DNS nije aktiviran (jedna instanca backenda); zona je spremna za
  drugi A zapis.
- `make destroy` može pasti na pool-u `default` ako u `/var/lib/libvirt/images`
  ostanu drugi fajlovi; tada se pool čisti ručno (`virsh pool-undefine`).
- Aplikacija u VM-u je u trenutku pisanja završavala deploy, ali je završna
  provjera (`curl /api/notes`) zavisila od mrežnog izlaza VM-a.
