# DO-3: Plan adresiranja

Status: prihvaceno

## Kontekst

AO-6 trazi vlastitu podmrezu po segmentu, a AO-7 i AO-8 traze da se komponente adresiraju
iskljucivo DNS imenima. DNS zapisi (A) moraju pokazivati na adrese koje se ne mijenjaju
izmedju dva `apply` ciklusa, inace se zona i stvarno stanje razilaze. Treba odluciti i
kako VM dobija svoju adresu.

## Razmotrene opcije

1. DHCP za sve, imena se rjesavaju dinamicki (Docker i libvirt DHCP).
2. Staticke adrese za sve kontejnere i VM; podmreze po segmentu.
3. Staticke adrese samo za bazu, ostalo DHCP.

## Odluka

Staticke adrese, fiksne podmreze i fiksni plan:

| Segment | Podmreza | Adrese |
|---|---|---|
| upravljanje (VM) | 192.168.100.0/24 | VM `.10`, gateway `.1` |
| web | 172.28.10.0/24 | frontend `.10`, DNS gateway `.1` |
| app | 172.28.30.0/24 | frontend `.10`, backend `.20`, DNS gateway `.1` |
| db | 172.28.20.0/24 | backend `.20`, baza `.30`, DNS gateway `.1` |

Adresa VM-a se ne dobija DHCP-om, nego je postavljena u cloud-init `network-config`
(netplan), po MAC adresi interfejsa. Kontejneri dobijaju adrese kroz `ipv4_address` u
`compose.yaml`. Na backendovu adresu u `app` mrezi (`172.28.30.20`) pokazuje
`api.ruo.local`, jer je to jedina mreza koju frontend vidi.

## Obrazlozenje i posljedice

Opcija 1 je najkraca, ali rusi AO-7: A zapis bi pokazivao na adresu koja se mijenja pri
svakom podizanju. Opcija 3 daje isti problem za frontend i backend, a prednost (manje
rucnog rada) ne postoji jer plan adresiranja ionako mora biti dokumentovan.

Posljedice: plan adresiranja postoji na tri mjesta - `variables.tf` / `compose.yaml` /
`group_vars/all.yml` - i to je svjesno: Terraform gradi mrezu, Docker dodjeljuje adrese, a
BIND ih objavljuje. Zato su vrijednosti iste i provjeravaju se testom. Slabost: dodavanje
novog kontejnera trazi novu adresu i novi zapis; to je cijena determinizma.
