# DO-8: Projektovanje DNS zone

Status: prihvaceno

## Kontekst

AO-7 trazi vlastitu autoritativnu zonu (BIND) i adresiranje komponenti iskljucivo imenima.
AO-8 trazi da zapisi budu Terraform resursi preko RFC 2136 i da TSIG kljuc smije mijenjati
samo zonu projekta. Zona je istovremeno i dokumentacija plana adresiranja, pa mora biti
jednostavna za provjeru.

## Razmotrene opcije

1. Jedna forward zona, bez reverse zone i bez round-robin-a.
2. Forward zona + reverse zone za sva tri segmenta + pripremljen round-robin.
3. Forward zona sa sekundarnim serverom (dvije instance BIND-a).

## Odluka

Opcija 2, sa sljedecim parametrima:

| Stavka | Odluka |
|---|---|
| zona | `ruo.local.` |
| TTL | 300 s (kratko - promjena i drift su odmah vidljivi) |
| zapisi | `web` -> 172.28.10.10, `api` -> 172.28.30.20, `db` -> 172.28.20.30, `ns` -> VM |
| reverse | `10.28.172.in-addr.arpa.`, `30.28.172.in-addr.arpa.`, `20.28.172.in-addr.arpa.`, PTR za sva tri imena |
| round-robin | nije aktiviran - jedna instanca backenda; zona je spremna za drugi A zapis |
| sekundarni | ne - nema drugog hosta |
| TSIG | kljuc `ruo-key` (hmac-sha256), `allow-update` samo za zone projekta |

`api` pokazuje na adresu backenda u `app` mrezi (172.28.30.20), jer frontend tu mrezu
vidi; backend `db.ruo.local` rjesava na 172.28.20.30 iz `db` mreze.

## Obrazlozenje i posljedice

TTL 300 je kompromis: dovoljno dugo da se ne optereti server, dovoljno kratko da drift
demonstracija bude trenutna. Reverse zone nisu obavezne, ali su jeftine i dokazuju da zona
nije "samo A zapisi".

Round-robin je razmotren i odbacen jer bi sa jednim backendom davao dva A zapisa za istu
adresu - to je lazna redundancija. Sekundarni server bi trazio drugu instancu i rucno
odrzavanje prenosa, a zadatak ga navodi samo kao primjer.

Posljedice: `ruo.local` pripada domenu rezervisanom za mDNS. U ovom okruzenju to ne smeta
jer kontejneri i `dig` idu direktno na BIND i ne koriste mDNS, ali u produkciji bi bolji
izbor bio `.internal` ili vlastiti registrovani domen.
