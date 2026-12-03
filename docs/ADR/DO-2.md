# DO-2: Broj virtuelnih masina i raspored komponenti

Status: prihvaceno

## Kontekst

AO-6 trazi da svaki sloj bude u svom segmentu s vlastitom podmrezom, da izvana bude
dostupan samo frontend i da frontend nema mrezni put do baze. Nacin izvedbe segmenata i
broj VM-ova nisu propisani - bira ih student (DO-2). Host na kojem se brani ima oko
10 GB RAM-a i radi pod nested virtualizacijom.

## Razmotrene opcije

1. Jedna VM; segmenti kao Docker mreze s fiksnim podmrezama; kontejner samo na mrezama
   koje mu trebaju (varijanta A iz zadatka).
2. VM po segmentu na libvirt mrezama u route modu, host usmjerava izmedju njih
   (varijanta B iz zadatka).
3. Dvije VM: frontend i backend na jednoj, baza na drugoj.

## Odluka

Opcija 1: jedna VM (2 vCPU, 2048 MB RAM, 12 GB qcow2) na kojoj Docker vodi segmente kao
tri mreze s fiksnim podmrezama:

- `web` 172.28.10.0/24 - frontend `.10` (jedini objavljen port)
- `app` 172.28.30.0/24 - frontend `.10`, backend `.20`
- `db`  172.28.20.0/24 - backend `.20`, baza `.30`

Frontend je na `web` i `app`, backend na `app` i `db`, a baza samo na `db`. Time frontend
nema interfejs u mrezi baze i do nje ne postoji mrezni put, a port objavljuje samo
frontend. BIND radi na istoj VM, kao sistemski servis, i slusa i na gateway adresama sve
tri Docker mreze (`172.28.10.1`, `172.28.30.1`, `172.28.20.1`).

## Obrazlozenje i posljedice

Varijanta B je "cisca" po hipervizoru, ali trazi tri VM-a (3 x 2 GB) i rucno usmjeravanje
na hostu - na 10 GB RAM-a i pod nested virtualizacijom to je nepouzdano, a ciklus
`destroy` -> `all` postaje dug. Varijanta A je izricito navedena u zadatku, a njeno
pravilo "kontejner samo na mrezama koje mu trebaju" daje tri mreze - po jednu za svaki
segment; backend je jedini kontejner koji mora biti u dvije, jer vidi i frontend i bazu.

Izolacija je posljedica topologije, ne pravila: frontend ne moze do baze jer nema
interfejs u toj podmrezi, a baza ne moze van jer nema objavljen port. Posljedice: svi
slojevi dijele jedan kernel i jedan VM - kvar hipervizora obara sve odjednom, a izolacija
je na nivou mreze, ne masine. Prednost je resurs, brzina i ponovljivost ciklusa.
