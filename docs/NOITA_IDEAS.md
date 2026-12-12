# Nápady z přednášky o Noitě (backlog)

Zdroj: Petri Purho (Nolla Games), *Exploring the Tech and Design of Noita*, GDC 2019
https://www.youtube.com/watch?v=prXuyMCgbTc — časy `[mm:ss]` odkazují do videa.

Přepis se dá kdykoli znovu stáhnout (do repa ho kvůli autorským právům nedáváme):

```sh
yt-dlp --skip-download --write-auto-subs --sub-langs en --sub-format vtt \
  -o noita "https://www.youtube.com/watch?v=prXuyMCgbTc"
```

Tohle je seznam věcí, které by se nám mohly hodit, i když teď nejsou na řadě.
Stav platí k 2026-12-01 (větev `major/terrain-surface-colliders`).

---

## Hlavní cíl pro ladění: mobil vs. odezva světa vs. velikost světa

- **Odezva světa je požadavek:** nic se nesmí vypínat podle viewportu (výbuch mimo
  obrazovku musí proběhnout). Dnes to platí: simulace buněk, oheň, sudy i balvany
  běží v celém levelu.
- **Výkon na mobilu ohrožují špičky aktivity** (řetězové exploze, velké sypání),
  ne velikost světa. Desktop: v klidu ~1 ms simulace, při sypání p95 ~16 ms.
- **Velikost světa omezuje paměť:** jedna tabulka Lua na buňku (~470 B). Statický
  canvas má 1 px na buňku, limit textury 4 096 px tedy znamená 4 096 buněk na šířku.
- **Měření 2026-12-07** (Mac, prázdný klidný level, kámen + rybníky + písek):

  | level | buněk | Lua heap | krok v klidu | plný GC |
  |---|---|---|---|---|
  | 320×85 | 27 k | +18 MB | 0,05 ms | 6 ms |
  | 640×170 (lab) | 109 k | +51 MB | 0,10 ms | 29 ms |
  | 1280×340 | 435 k | +201 MB | 0,22 ms | 120 ms |
  | 2560×340 | 870 k | +269 MB | 0,42 ms | 241 ms |

  Dirty-recty fungují: simulace v klidu skoro nic nestojí, ani u 8× většího levelu.
  Roste paměť a s ní práce pro GC. Proto je předpoklad pro větší světy plochá
  mřížka (kandidát 4), ne streamování.
- Otevřené otázky: nejslabší cílový telefon, cílové fps (30/60), jak velké světy
  chceme do budoucna.

---

## Technika

### Hotovo

| Nápad | Čas | Kde u nás |
|---|---|---|
| Dirty-recty po chuncích: simuluje se jen to, co se hýbe | [10:00] | `level.lua` (`wakeRect`, chunky 32×32), `src/updater.lua` |
| Kolize jen tam, kam se dá dosáhnout | [08:30] | `level.lua` (`wantsBody`, `updatePhysicsBodies`): kámen/hlína/led mají těleso jen na povrchu a u ballu (10 932 → 3 269 těles) |

### Kandidáti

**1. Rozpočet simulace na snímek (místo vypínání mimo viewport)** — první krok HOTOVO
- 2026-12-08: chunky dál než `Updater.FAR_MARGIN` (24) buněk za okrajem pohledu
  se simulují jen každý `FAR_EVERY` (3.) krok; práce čeká v jejich obdélníku, nic
  se neztratí. lab-chaos p95 ~21 → ~15 ms, lab-chaos-far ~21 → ~11 ms. Blízko
  kamery dál stojí voda ~4 µs a písek ~2 µs na aktualizaci (hlavně
  `setCellType`): další krok je plochá mřížka (bod 4) nebo časový rozpočet.
- Není přímo z přednášky, ale řeší náš hlavní konflikt výše.
- Dirty chunky zpracovat od nejbližšího ke kameře; po vyčerpání rozpočtu (např.
  4 ms na mobilu) zbytek odložit na další snímek. Nic se nezahodí, mimo obrazovku
  jen při špičce věci padají pomaleji.
- Vstupní bod: `Updater.updateCells` (`src/updater.lua`).
- Pojistit testem: sud daleko mimo kameru při vyčerpaném rozpočtu stejně
  exploduje a změní terén.

**2. Obrys povrchu místo čtverečků (marching squares → Douglas–Peucker → `ChainShape`)** [06:00–09:00]
- Noita z pixelů pevného materiálu udělá obrys, zjednoduší ho a do Box2D pošle
  jako linii. Pro statický svět jen v okolí pohyblivých těles.
- Přínos: zmizí *ghost collisions* (čtvercový ball se zasekává o hrany mezi
  buňkami, viz níže), ještě méně těles.
- Cena: `src/collision.lua` dnes pozná zasaženou buňku podle tělesa buňky. S
  obrysem se musí buňka hledat z bodu dotyku + normály. Změní pocit ze hry,
  přegenerovat golden střely (`love . --test --update-golden`).
- Dělat spolu s opravou kráterů (obojí mění `collision.lua`).

**3. Částice, které se vracejí do mřížky** [04:00–05:00, 07:30]
- Pixel se vytrhne ze simulace, letí s rychlostí a gravitací, a když do něčeho
  narazí, vrátí se zpět jako buňka. Noita tak dělá šplouchání a stříkance.
- U nás `VISUAL_SAND`/`VISUAL_DIRT` po 6 s jen vybledne (`src/updater.lua`
  `updateVisualSand`, `src/effects.lua`). Krátery by tak hmotu zachovávaly
  (písek dopadne a nasype se jinam) a dopad balvanu do vody by vodu rozstříkl.
- Pozor: víc pohybu = víc práce pro simulaci → souvisí s rozpočtem (bod 1).

**4. Plochá mřížka čísel místo tabulky na buňku**
- Není z přednášky (Noita je v C++, tam je to samozřejmé), ale je to předpoklad
  pro větší světy: méně paměti, rychlejší průchody, méně práce pro GC.
- Velký refaktor: `cell.lua`, `level.lua`, simulace, renderer.

**5. Statický canvas po dlaždicích**
- Obejde limit textury na mobilech a překreslují se jen změněné dlaždice.
- Vstupní bod: `Renderer.buildStaticCanvas` (`src/renderer.lua`).

**6. Streamování světa** [13:00]
- Noita drží v paměti ~12 oblastí 512×512 a vzdálené ukládá na disk.
- Má smysl až u řádově větších světů než dnes.

**7. Rigid bodies z pixelů (rozbitné kusy terénu)** [05:00–08:00] — balvany HOTOVO
- Pixely tělesa → obrys → triangulace → Box2D; každý pixel si pamatuje UV v
  trojúhelníku. Pixely v cestě tělesa se vyhodí jako částice.
- **Hotovo pro balvany (2026-12-01):** `src/boulder.lua`, `src/pixel_mask.lua`,
  `Level:queueBlast`/`processBlasts`, testy `tests/boulder_test.lua`.
  - balvan = maska 16×18 pixelů ze staré kresby; dokud je celý, koliduje jako
    kruh (beze změny chování), po prvním zásahu boxy z pixelů (hladový rozklad
    na obdélníky místo obrysu + triangulace — jednodušší, díry nevadí)
  - výbuch vyřízne pixely v 60 % svého poloměru a odstrčí tělesa do 2× poloměru
  - odtržené kusy ≥ 6 pixelů = nové balvany (zdědí rychlost), menší se rozsypou;
    drobky odletí a každých ~100 px² z nich dopadne jako kamenná buňka
- Dál: barely jako pixelová tělesa? převisy terénu jako tělesa (níže).
- Později stejný modul pro terén: převis kamene bez opory se odtrhne a spadne
  jako těleso (Noita to dělá).
- **Hotovo pro sklo, led, sníh, sůl a rudu (`src/collapse.lua`).** Místnosti, které
  na tom stojí (`levelgen/rooms.lua`, 2026-12-07): *ice bridge* (ledová deska na
  krčku nad jámou → po přeražení krčku spadne do jámy jako most), *glass hopper*
  (písek na skleněném dně nad propastí), *frozen dam* (voda na ledovém dně nad
  lávou), brána *glass wall*.

**8. Vícevláknová simulace (šachovnice 4 průchodů)** [11:00–12:30]
- V LÖVE `love.thread` nesdílí Lua tabulky → nevyplatí se. Spíš ne.

**9. Herringbone Wang tiles pro generování** [29:00] — první krok HOTOVO
- Ručně navržené „cihly“ skládané podle pravidel; na rozdíl od mřížky à la
  Spelunky nejsou vidět švy.
- Kandidát pro `levelgen/`, pokud tam budou vidět opakující se vzory.
- **2026-12-01:** archetyp `rooms` v `levelgen/` (`rooms.lua` katalog místností
  s jednou výzvou, `course.lua` je řetězí zleva doprava). Zatím jen vodorovně;
  další krok: napojení i nahoru/dolů a víc výzev (sticky, ice, water, growing).

---

## Design

**Emergence má dvě barvy** [15:00–19:00]
- Stejná fyzika dělá úžasné momenty i věci, které rozbijí hru (vrtačka v Noitě
  rozbila boj: díra ve zdi a střílení skrz ni).
- Pro nás: projít typy ballů (bullet, spraying, growing), jestli některý neobchází
  smysl levelu. Náhodnost (procedurální levely, truhly) umožňuje „silné“ věci
  vrátit, protože se na ně nedá spolehnout [20:00].

**Fyzika nesmí působit jako bug** [23:00–24:00]
- Noita vypnula poškození hráče od rigid bodies, protože se občas chovají divně.
- Pro nás: zasekávání ballu o hrany mezi buňkami (ghost collisions) je přesně
  tenhle typ frustrace → bod 2 v technice.

**Komunikace systémů hráči** [24:30–27:30]
- Když hráč vidí příčinu (hořící prkno → padá láva), viní sebe, ne hru.
- Ikony stavu nad hráčem („jsi mokrý“) z nepochopené mechaniky udělaly
  srozumitelnou — hráči si dokonce domýšleli víc, než bylo naprogramováno.
- Pro nás: ball už ví `inWater`/`inSand` (`src/balls/ball_base.lua`), hráč to
  nevidí. Levná ikonka/efekt. Totéž pro „heavy ball rozbíjí led“, „sticky se
  přilepil“ apod.

**Testovat hodně variant, počítat s lokálními maximy** [17:00–19:00]
- Odebrání oblíbené mechaniky může hru dočasně zhoršit, než se zbytek přizpůsobí.

---

## Materiály a biomy (stav k 2026-12-04)

Každý biom přidává jedno pravidlo (nový materiál nebo mechaniku), které reaguje
s tím, co už ve hře je (pravidlo č. 1 z `NOITA_FEEDBACK.md`). Biomy jdou po
úsecích dvou jamek (`Run.HOLES_PER_BIOME`), před úsekem si hráč vybírá ze dvou.

| Biom (`levelgen/themes.lua`) | Pravidlo | Reakce |
|---|---|---|
| course – propadlé hřiště (první) | TURF (fairway), vozíky, zavlažovače, trubky | stříkající voda + písek = MUD; výbuch prorazí PIPE → výtrysk vody; výbuch odhodí vozíky |
| glass – sklárna | GLASS | láva/oheň + písek = sklo; rychlý/těžký míček ho rozbije a prasklina běží stěnou dál (písek) |
| ice – ledové jeskyně | SNOW, mrznutí (`src/snow.lua`, `src/frost.lua`) | rychlý míček se zaryje do závěje a zastaví se; teplo taje sníh i led na vodu; stojatá voda od břehů zamrzá |
| bog – rašeliniště | GAS, MUD, ventily | plyn stoupá, hromadí se pod stropy; oheň/láva/výbuch/ohnivý míček ho zapálí (řetěz malých výbuchů) |
| salt – solný důl | SALT | voda rozpouští sůl a spotřebuje se (cca 2 buňky na kapku) |
| classic / desert / volcanic | barvy, materiál podlah, váhy místností | tráva a fairway hoří (požár běží po zemi) |

Společné reakce (2026-12-07): buňky běží na pevných 60 Hz (`Level.SIM_HZ`);
výbuch taje led a sníh, kolem kráteru zataví písek; láva taví sůl; sklo, led a
sníh bez opory spadnou (`src/collapse.lua`: kus ≥ 4 buňky je těleso z buněk,
`Boulder.fromCells`; sklo se po tvrdém dopadu roztříští na písek).

Další drobnosti: voda na lávě se odpaří (bílá pára, kámen jen z 1/3),
pára probublává vodou; láva vysuší bláto na hlínu. Tvorové (`src/creatures.lua`):
netopýři (dekorace), jiskroví brouci (krok k sudu s každou ranou, odpálí ho).
Statické pevné materiály (TURF, MUD, PIPE, SALT, SNOW) se kreslí do statického plátna.

Nápady, které zbývají z brainstormu: lunapark/mechanismy (drahé, odloženo),
gejzíry jako úprava místnosti, med (vyřazen – totéž co bláto).

---

## Známé chyby nalezené při práci na tomhle

- **Krátery od běžného nárazu skoro nefungují** (`src/collision.lua`):
  - smyčka `for dy = -directRadius, directRadius` jde po celých krocích od
    desetinného čísla → neceločíselné souřadnice, které neexistují; funguje jen
    poloměr přesně 1.0;
  - buňka přímého zásahu se bere z bodu dotyku na hraně → `floor` často trefí
    prázdnou buňku nad povrchem (pro led už opraveno použitím pozice tělesa).
  - Záměr (tabulka materiálů a typů ballů) je v `src/cell_types.lua`
    (`PROPERTIES`) a `src/collision.lua:155–457`.
- ✅ **Ball dojede po ledu méně daleko než po kameni** (112 px vs 506 px) – byly
  to ghost collisions; od vyhlazení terénu 1604 px.
- ✅ (zmírněno 2026-12-12: boky buněk uvnitř skály se nepočítají,
  `Collision.internalFace`; schody a hrany mají šikmé tvary, `level.lua`) **Ghost collisions:** čtvercový ball se náhodně zasekává o spáry mezi
  buňkovými tělesy; výsledek závisí na pořadí vzniku těles v Box2D (proto se
  terén staví při načtení levelu před ballem, viz `Level:wakeAll`).
