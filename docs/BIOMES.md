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

### Led (ICE CAVES) – rozpracovaný
- ✅ Tvar: sestup dolů (`Themes.SHAPE.ice`: descent), vysoké natažené místnosti, víc pádů, propastí a klouzaček.
- ✅ Materiál: žádná hlína – skála glazovaná ledem (3 políčka), na podlahách sněhové závěje, ledové čočky ve skále.
- ✅ Pravidlo: tenký led (≤ 2 políčka nad vodou / vzduchem) pod ležícím míčkem praská a po 1,6 s povolí (`src/icecrack.lua`); led na skále drží.
- ✅ Atmosféra: padající vločky (`src/snowfall.lua`).
- ✅ Past: rampouchy padají, když pod nimi proletí / projede míček (`src/icefall.lua`); ležící míček je nespustí.
- ✅ Ledové kry: široká zamrzlá jezírka (14+) jsou rozlámaná, na otevřené vodě plavou 1–3 kry – kluzké plošinky.
- ✅ Lavina: na sněhovém svahu leží nahoře převis sněhu; míček, který se žene do svahu, ho utrhne – sníh se po chvíli přežene dolů přes cestu.
- ✅ Zvířátko: sněžní zajíci, odskáčou před míčkem.

### Sopka (FIRE CAVES) – rozpracovaná
- ✅ Hoří: z lávy na obrazovce šlehají plamínky (skutečný oheň – zapálí trámy, plyn, dřevěný míček; `src/eruption.lua`); ohnivé průduchy – žhnoucí škvíra v podlaze, před výtryskem jiskří, pak 1,3 s plamen 10 políček vysoko, který míček vyhodí a ohřeje (`src/gas.lua` kind fire, střídají se s parními gejzíry, 4–6 v levelu).
- ✅ Tvar: level stoupá nahoru (od 4. levelu runu), vysoké místnosti (`Themes.SHAPE.volcanic`).
- ✅ Materiál: spálené podlahy, lávové louže, ve skále zapečetěné lávové čočky (prorazíš – vyteče).
- ✅ Pravidlo: láva na obrazovce občas zabublá a vybuchne – kapky vyletí, kde dopadnou, hoří (občas zůstane láva), míček zahřejí (`src/eruption.lua`).
- ✅ Atmosféra: jiskry stoupající z lávy.
- ✅ Past: lávová krusta (`Rooms.lavaCrust`) – kůra skály jedno políčko nad lávou, rudé švy ji prozradí; zastavený míček se probourá do lávy.
- ✅ Past: gejzíry – 2–3 parní trhliny v otevřených podlahách, proud páry míček vyhodí.
- ✅ Zvířátko: mloci (černí s oranžovými skvrnami), utíkají před míčkem.

### Bažina (THE BOG) – rozpracovaná
- ✅ Tvar: nízké, široké, klikaté (`Themes.SHAPE.bog`: snake, bez vysokých místností).
- ✅ Materiál: bahno na podlahách, podlahy se propadají do prohlubní a v nich stojí mělké tůně s bahnem na dně.
- ✅ Pravidlo: bahno dýchá – bubliny v bahně a tůních, každých pár sekund vypustí obláček plynu, který se sbírá pod stropy (`src/bog.lua`); čím déle, tím víc plynu pro ohnivý míček / výbuch.
- ✅ Atmosféra: světlušky.
- ✅ Zvířátko: žáby, odskáčou před míčkem.
- ✅ Past: močál (`Rooms.mire`) – podlaha je jáma hlubokého bahna, z ní trčí staré trámy; v hlubokém bahně se ležící míček propadá (až 3 políčka) a rána z bahna je slabá – skáče se po trámech.
- ✅ Plovoucí klády na širší vodě (1–3 za level) – dá se na nich přistát, hoří.

### Solný důl (THE SALT MINE) – rozpracovaný
- ✅ Tvar: štoly a šachty – krátké řady, víc jich, nižší (`Themes.SHAPE.salt`), víc chodeb a rozcestí.
- ✅ Materiál: celý plášť kolem štol je kamenná sůl (souvisle, ne fleky).
- ✅ Pravidlo: stropy kapou – skutečná voda, kde dopadne na sůl, rozpouští ji; podlahy pod kapkami se vymílají (`src/drips.lua`).
- ✅ Zvířátko: krysy.
- ✅ Past: solný most (`Rooms.saltBridge`) – cesta vede přes jámu po mostě ze soli, nad ním kape puklina; kapky most provrtají – přejít včas, nebo pak přehodit (z jámy vede rampa ven).
- ✅ Past: důlní vozík (`Rooms.mineCart`, `src/carts.lua`) – cesta vede dolů po dlouhém svahu k dřevěné barikádě; nahoře stojí vozík – srazit ho (nebo se v něm svézt) a rozjetý barikádu prorazí.
- ☐ Další past (návrh): solné sloupy nesoucí strop.

### Sklárna (THE GLASSWORKS) – rozpracovaná
- ✅ Tvar: velké otevřené haly (`Themes.SHAPE.glass`), často velký sál. Řezané, ne rostlé: obrysy na mřížce 10 políček – rovné stěny, pravé úhly, šikminy 45° (`Themes.geometric`, před dekoracemi; bez výstupků, krápníků a rampouchů, dutiny hranaté). Kde by řez zavřel cestu, vrátí se jen okolí té cesty.
- ✅ Celá ze skla (~98 % pevného): všechna hornina i hlína je sklo, jiné jen stavby místností, láva, písek, voda. Velká skleněná masa bez opory dostane kamenný nýt 2×2 (jinak by sklo po první prasklině spadlo celé, `src/collapse.lua`). Pod podlahami ploché kapsy – pod nízkým stropem láva, pod vysokým dutina; podlaha nad nimi 3 políčka skla, tvrdý dopad ji prorazí.
- ✅ Past: skleněný most (`Rooms.glassBridge`) – přes jámu s lávou tabule skla 1 políčko silná; jemně se přejede, tvrdý dopad nebo rána poblíž (zvonění) ji roztříští. Pec ji za 4 s (míček mimo) znovu odlije od krajů, rozžhavenou; po spálení v lávě hned (`src/glassbridge.lua`).
- ✅ Materiál: (už dřív) skleněné krusty nad lávou, lávová okna.
- ✅ Pravidlo: sklo zvoní – tvrdý náraz pošle vlnu a tenké sklo kolem (≤ 2 políčka) se o chvilku později roztříští; silné sklo jen zabzučí (`src/resonance.lua`).
- ✅ Zvířátko: šneci se skleněnou ulitou, schovají se, když přiletí míček.
- ✅ Past: pecní okno (`Rooms.furnaceWindow`) – nad cestou nádrž lávy za tenkým sklem; tvrdá rána poblíž sklo rozezvoní a láva vyteče do žlabu přes cestu – pod oknem hrát jemně.

### Jeskyně (THE CAVES) – rozpracované
- Materiál: (už dřív) hlína a tráva, netopýři, balvany na římsách, dřevěná padací dvířka, zával.
- ✅ Vlastní: obří jeskynní houby (`src/mushrooms.lua`) – 3–5 na podlahách, pružný klobouk míček vyhodí výš, než spadl (cesta na římsu, nebo ujetá rána).
