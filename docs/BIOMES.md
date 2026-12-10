# Biomy: každý úplně svůj (dlouhodobý plán)

Cíl (2026-12-10): každý biom má vlastní pasti a skoro všechno v něm je jen
jeho – tvar levelů, materiál, jedno vlastní pravidlo, pasti, zvířátko,
atmosféra. Společné zůstává jen jádro (míček, portály, mince, obchod).
Postup: jeden biom celý, vyzkoušet, pak další.

## Šablona biomu

| Část | Co to je |
|---|---|
| Tvar | rozvržení levelu (`Themes.SHAPE`), váhy místností (`Themes.ROOMS`) |
| Materiál | z čeho jsou stěny a podlahy (plášť v `Decor.underground`, pass v `levelgen/themes.lua`) |
| Pravidlo | jeden systém, který běží jen tady (např. `src/wind.lua`) |
| Pasti | 2–3 místnosti / prvky, které jinde nejsou |
| Zvířátko | jen tady (malé, pár pixelů jako netopýři) |
| Atmosféra | částice, světlo, pozadí |

## Stav

### Poušť (SAND CAVES) – rozpracovaná
- ✅ Tvar: dlouhé široké levely, velké jeskyně, málo chodeb.
- ✅ Materiál: podlahy z hlubokého písku, duny, stěny holý pískovec, písečné čočky ve skále.
- ✅ Pravidlo: vítr (poryvy přesypávají duny, strhávají míček v letu).
- ✅ Atmosféra: prach ve vzduchu, pruhy prachu před poryvem.
- ✅ Past: závěj (`Rooms.sandDrift`, jen poušť) – písek od podlahy ke stropu
  v nízkém hrdle; prokopat ~5 silnými ranami, nebo počkat – vítr ofukuje její stěnu.
- ✅ Past: propadlo (`Rooms.sinkhole`, `src/sinkhole.lua`) – pískové dno nad
  ucpaným hrdlem; zastaví-li se na něm míček, písek se i s ním propadne do
  tunelu, který vede dlouhou cestou k východu.
- ☐ Další past (návrh): písečné hodiny (komora se sype, když se otevře).
- ✅ Zvířátko: ještěrky na podlahách, uhánějí před míčkem.

### Led – čeká
- Tvar: hluboký sestup, úzké trhliny, klouzačky.
- Pravidlo: tenký led praská, když na něm míček zůstane.
- Pasti: rampouchy, zamrzlá jezera, lavina sněhu.

### Sopka – čeká
- Tvar: stoupání nahoru, lávová jezera dole, komíny.
- Pravidlo: láva občas vybuchne / vystříkne.
- Pasti: gejzíry páry, praskající krusta nad lávou.

### Bažina – čeká
- Tvar: nízké široké pláně, mělká voda, bahno.
- Pravidlo: bubliny plynu z bahna (dají se zapálit).
- Pasti: propadající se bahno, plovoucí klády.

### Solný důl – čeká
- Tvar: ostré krystalické komory, šachty, výdřeva.
- Pravidlo: kapající voda rozpouští sůl (otevírá cesty).
- Pasti: solné sloupy, vozíky na kolejích.

### Sklárna, jeskyně (classic) – čeká
- Doplnit, až budou hotové ostatní.
