# Materiály a povlaky míčků: návrh a pravidla

Stav: **krok 1 hotový** (2026-12-07): `src/balls/materials.lua`, `src/balls/status.lua`,
`tests/materials_test.lua`. Ostatní jsou návrh. Navazuje na `src/balls/` (těla = `Loadout.BODIES`,
vlastnosti = `Props.LIST`), `src/loadout.lua` a obrazovky runu v `levelgen/run_ui.lua`.

Cíl: svět, který dělá, co se od něj čeká. Každá kombinace materiálu a povlaku se musí
chovat podle pravidel, i když je nesmyslná nebo k ničemu. **Žádná kombinace se nezakazuje a žádná nemá vlastní kód.**

---

## 1. Hlavní pravidlo: vlastnosti, ne jména

Svět nereaguje na *jméno* materiálu ani povlaku, ale na jeho **vlastnosti** a na **stav míčku**.
Nikde v kódu nesmí být `if material == "wood" and coating == "fiery"`. Dřevo s ohnivým
povlakem hoří proto, že ohnivý povlak je zdroj tepla a dřevo je hořlavé. Stejná pravidla
platí, když dřevo proletí ohněm. Kombinace tak vzniknou samy (emergence) a jsou předvídatelné.

Tři vrstvy:

1. **Materiál** = tabulka čísel (§2). Žádné chování navíc.
2. **Stav míčku** = pár proměnných, které se mění podle pravidel (§3).
3. **Povlak** = to, co míček *vydává* do světa a jak mění *svůj* stav (§4), popsané stejnými slovy.

Pravidla interakcí (§5) čtou jen vlastnosti a stav. Platí i pro boulder, sud a spadlé kusy,
pokud mají materiál (`Boulder.fromCells` už materiál má).

---

## 2. Materiály: datová tabulka

Jedna tabulka (např. `src/balls/materials.lua`). Hodnoty jsou výchozí odhad, ladí se testy (§7).

| vlastnost | význam | basic | kov | dřevo | pemza | led | sklo | houba | smůla |
|---|---|---|---|---|---|---|---|---|---|
| `density` | hustota proti vodě = 1, láva = 3 | 1.13 | 7 | 0.6 | 0.8* | 0.9 | 2.5 | 0.4 → nasátá až 1.4 | 1.1 |
| `restitution` | odraz (basic skáče nejvíc) | **0.4** | 0.15 | 0.2 | 0.15 | 0.15 | 0.35 | 0.05 | 0.0 |
| `friction` | tření | 0.5 | 0.4 | 0.6 | 0.8 | 0.02 | 0.2 | 0.9 | 1.0 (lepí) |
| `flammable` | chytne od tepla, palivo v s | – | – | 6 s | – | – | – | – | 3 s |
| `meltsAt` | při jakém teple taje, na co | – | láva: změkne, neroztaje | – | – | teplo ≥ 1 → voda | láva → změkne | – | oheň → hoří |
| `heatProof` | láva ho nespálí | ne | **ano** (uvízne) | ne | **ano** | ne (roztaje) | ne | mokrá ano | ne |
| `brittle` | rychlost tvrdého dopadu, při které se rozbije | – | – | – | 600 (drolí se) | 700 | **450** | – | – |
| `softLanding` | na čem křehký dopad přežije | | | | | sníh, voda | písek, sníh, voda, bláto (`T.MUD`, už existuje) | | |
| `absorbs` | kolik buněk vody nasaje | – | – | 2 | 3 | – | – | **25** | – |
| `sticky` | přilepí se, nabírá písek a sníh | – | – | – | – | – | – | – | **ano** |
| `magnetic` | táhne ho magnet / táhne nugety | – | **ano** | – | – | – | – | – | – |
| `remains` | co z něj zbyde, když zanikne | – | – | uhel | drť | voda | střepy | – | popel |
| `look` | vzhled | golfový míček | lesk | léta dřeva | póry | průsvitný | odlesk | díry | lesklá černá |

\* Pemza plave na vodě (0.8 < 1) i na lávě (0.8 < 3). Kov (7) klesá ve vodě i v lávě,
ale `heatProof` znamená, že v lávě nehoří, jen uvízne a pomalu klesá.

Stávající těla jen přejmenujeme a dáme jim vzhled: **standard = basic** (golfový míček), **heavy = kov**,
**sticky = smůla**, **growing = houba** (růst = nasávání vody). Bullet není materiál, ale
**tvar** (střela). Řešit buď jako povlak „hrot“, nebo jako zvláštní tělo mimo tabulku,
rozhodnutí v §8.

---

## 3. Stav míčku: několik čísel

Na míčku (`ball_base.lua`, rozšíření dnešního `wet`):

| stav | rozsah | mění se |
|---|---|---|
| `heat` | 0..2 (0 studený, 1 hoří / taje, 2 rozžhavený) | + oheň, láva, ohnivý povlak, výbuch; − voda, led, sníh, čas |
| `wet` | 0..WET_TIME s (dnes existuje) | + voda; − čas, teplo (odpaří se a vznikne pára) |
| `water` | 0..absorbs buněk | + houba ve vodě; − tvrdý náraz (vystříkne), teplo (pára) |
| `fuel` | 0..flammable s | − hoření; na 0 míček **zanikne** (uhel / popel) |
| `size` | 0.4..1.5 násobek | − tání (led), drolení (pemza); + nasátá voda (houba), sníh (smůla) |
| `mass` | odvozená | density × size² (+ nasátá voda, nabraný písek a sníh) |
| `charge` | výbušná náplň | povlak výbušný; spustí ji náraz **nebo** teplo ≥ 1 přes doutnák |

**Jak dlouho co vydrží:** teplo samo chladne (0,5 za s), mokro schne (5 s). Palivo a
později velikost (tání, drolení), nasátá voda a nabraný sníh patří míčku **na celý level**:
obnoví se na začátku levelu a při ztrátě míčku (`Status.restore`), ne mezi ranami.
Ohnivý povlak se rozžhaví **odpalem** a žhne, dokud se míček neobnoví: neodpálený
ohnivý míček na odpališti nic nepálí (pryskyřice s ohnivým povlakem jinak hořela
pořád dokola).

Odvozené stavy pro hráče: **hoří** (`heat ≥ 1` a hořlavý), **taje** (`heat ≥ 1` a `meltsAt`),
**mokrý** (`wet > 0`), **nasátý** (`water > 0`).

**Zánik** (uhel, střepy, roztátí, rozdrolení) = míček se vrátí na poslední místo (`Spot.place`),
objeví se hláška („BURNT UP!“, …). V runu je míček **ztracený do konce levelu** (§8.1).

**Kov v lávě** (odolný vůči lávě): klesá ke dnu podle hustoty a v lávě ho brzdí velký odpor.
Leží tam jako v bahně: dá se odpálit, ale jen s 55 % síly (`Status.LAVA_SHOT`). Nic
nezůstane viset bez konce.

---

## 4. Povlaky: co vydávají a co dělají s míčkem

Každý povlak je popsaný jen těmito slovesy: **zahřívá / chladí / máčí / nese náplň /
vydává hmotu / mění pohyb / táhne**. Účinek na vlastní míček jde přes stav ze §3, takže
platí stejná pravidla jako pro svět.

| povlak (dnes) | vydává do světa | dělá s míčkem |
|---|---|---|
| ohnivý (`fiery`) | teplo kolem (taje led a sníh, peče písek na sklo, zapaluje) | drží `heat = 2` za letu |
| ledový (`ice`) | chlad (mrazí vodu, chladí lávu) | drží `heat = 0`; když je míček mokrý, namrzne a klouže |
| výbušný (`explosive`) | výbuch při spuštění | `charge`: náraz > práh, nebo `heat ≥ 1` → doutnák 1,5 s |
| vodní (`water`) | stříká vodu | `wet` drží plný; hasí |
| lávová stopa | lávu za sebou | `heatProof`: láva ho nespálí. Hořlavý materiál ale od jejího tepla chytne a shoří (dřevo nebo pryskyřice s lávovou stopou): potřebuje výraznou hlášku, jinak to vypadá jako bug |
| písková stopa / sprej | hmotu za sebou | nic |
| skákací (`bouncy`) | – | restitution × 2 (sklo se tím ještě snáz rozbije, protože dopadá prudčeji) |
| lehký (`floaty`) | – | gravitace × 0.5 (hustota se nemění: neplave líp, jen letí) |
| magnet | táhne mince (a kovové věci) | – |
| vrták, kyselina, duch, naváděcí, grip, dvojitý skok, lakomý | stávající | – |
| *nový* **nasáklý** (mokro jako povlak) | hasí, rozpouští sůl | drží `wet` |

Poznámka k dnešnímu kódu: lávová stopa a ohnivý povlak mají dnes výjimku „láva ho nespálí“
(`Lava.ballBurns`). V novém modelu to bude `heatProof` jako **vlastnost povlaku**, kterou
pravidla čtou stejně jako u materiálu. Dřevo s ohnivým povlakem pak shoří (hořlavost vyhraje),
kov s ohnivým ne.

---

## 5. Pravidla interakcí: prostředí × vlastnosti

Pravidla podle toho, co svět dělá. Čtou jen §2 a §3. Kurzívou je výsledek pro
názornost, ten se nepíše do kódu.

**Voda**
- plave, když `density_ef < 1` (efektivní = density × (1 + nasátá voda)); vztlak úměrný rozdílu
  (dnešní `getBuoyancyForce` → z hustoty)
- `wet = WET_TIME`; `heat` klesne na 0 (vznikne pára, pokud byl `heat ≥ 1`)
- `absorbs`: nasaje buňky vody z mřížky (buňky zmizí), `water` roste
- *dřevo plave, houba vypije tůň a klesne, kov jde ke dnu, rozžhavený kov zasyčí*

**Oheň, hořící plyn, láva**
- dotyk → `heat` +1 (láva +2), pokud míček není mokrý (mokrý: místo toho uhasí oheň a vysuší se)
- `heat ≥ 1` a `flammable` → hoří: `fuel` klesá, míček zapaluje, co zapálit jde (stejně jako buňka ohně)
- `heat ≥ 1` a `meltsAt` → taje: `size` klesá, odkapává voda (buňky vody), na minimu zanikne
- láva a ne `heatProof` → shoří (dnešní chování); `heatProof` → uvízne a klesá podle hustoty,
  pemza plave
- `charge` a `heat ≥ 1` → doutnák
- *dřevo chytne a hoří 6 s, led se zmenšuje, výbušné dřevo po proletu ohněm bouchne*

**Led a sníh**
- dotyk → `heat` −1; mokrý míček na ledu namrzne (tření → led)
- `sticky` → nabírá sníh (`size`, `mass` rostou), *sněhová koule*
- rozžhavený (`heat 2`) → taje led a sníh, kterých se dotkne (dnes to umí ohnivý povlak)

**Tvrdý dopad**
- rychlost > `brittle` a povrch není `softLanding` → zanikne (střepy / drť); pemza: `size` −
- `charge` → výbuch (dnešní práh)
- `water > 0` → vystříkne část vody (hasí, dělá bahno, rozpouští sůl)

**Písek, bláto**: dnešní pravidla (zabořit se, rána z bunkeru) beze změny, škálují se hmotností.

**Sůl**: `wet` nebo `water > 0` → rozpouští sůl, které se dotkne (jako vodní míček, slaběji).

**Výbuch poblíž**: tlak podle hmotnosti (lehký letí daleko), `heat` +1 (zapálí hořlavé, spustí doutnák).

**Pára a kouř**: lehké míčky (`density < 0.7`) stoupající pára mírně nadnáší.

**Magnet a kov**: kovový míček táhnou magnety ve světě (budoucí) a míček s magnetem táhne
kovové věci (nugety, spadlé kusy rudy).

---

## 6. Ukázky, které z pravidel plynou (a nesmí se psát ručně)

| kombinace | co se stane | proč |
|---|---|---|
| dřevo + výbušný | plovoucí mina, po zapálení doutnák | plave (0.6) + `charge` a `heat` |
| dřevo + ohnivý | pochodeň, dohoří za 6 s, zbude uhel | ohnivý drží `heat 2` + hořlavé |
| led + ohnivý | kometa: taje celou cestu, zmenšuje se, pára | `heat 2` + `meltsAt` |
| houba + ohnivý | parní mrak, pak suchá houba | voda se vypařuje teplem |
| sklo + skákací | pinball, ale tvrdý dopad = střepy | restitution × 2 + `brittle` |
| kov + lehký | těžký, ale letí daleko, ve vodě klesne | gravitace ≠ hustota |
| pemza + lávová stopa | jezdí po vlastní lávě | plave na lávě + `heatProof` |
| smůla + ledový | sněhová koule | `sticky` ve sněhu |
| kov + ohnivý | rozžhavený kov, nehoří, láva ho nespálí | `heatProof` |
| led + lávová stopa | **nesmysl**: láva pod ním ho taví, po chvíli zanikne | `meltsAt` |
| basic + cokoli | čistý účinek povlaku | žádné zvláštní vlastnosti |

Nesmyslné kombinace (led + lávová stopa, houba + vodní) jsou v pořádku: chovají se podle
pravidel a hráč se něco naučí.

---

## 7. Jak zajistit, že se to chová podle očekávání (testy)

**a) Matice materiál × povlak × scéna.** `love . --test` pouští vzorek (každý materiál bez
povlaku a každý upgrade na basic míčku), plnou matici `love . --test --test-materials`
(`tests/materials_test.lua`).
Každý materiál (8) × každý povlak (~18 + žádný) × standardní scény v aréně (`tests/arena.lua`):

1. pád do hluboké vody (plave / klesá a v jaké hloubce se ustálí)
2. pád do lávy (shoří / uvízne / plave)
3. průlet stěnou ohně (chytne / zhasne / nic)
4. tvrdý dopad na kámen, pak na písek a sníh (zanikne / přežije)
5. kutálení po ledu a po písku (jak daleko)
6. výbuch sudu vedle (kam odletí, chytne?)
7. průlet sněhem a solí (nabírá / rozpouští)
8. 10 s ležení v klidu (nic se nestane: žádné samovolné zahřátí ani zánik)

**Očekávání se negenerují ručně pro každou kombinaci, ale z tabulky vlastností** (oracle):
„plave ⇔ density_ef < 1“, „zanikl ⇔ (hořlavý ∧ heat) ∨ (křehký ∧ tvrdý dopad mimo soft)“ atd.
Test tedy hlídá, že se *kód* drží *pravidel*. Když se změní tabulka, testy se změní samy.

**b) Invarianty pro všechny kombinace**
- nic nespadne (Lua chyba), míček se nikdy neztratí bez návratu na poslední místo
- `size`, `mass`, `heat` v mezích; žádné NaN rychlosti
- buňky vody, které houba nasaje a vystříkne, se nevytvoří z ničeho (bilance ± odpar)
- výkon: žádná kombinace nepřidá víc než ~0,3 ms na snímek (`love . --perf`)

**b2) Pocitové testy psané ručně** pro hlavní kombinace (kov klesá, pryskyřice v ohni shoří,
výbušný s ohnivým je časovaná bomba, basic skáče nejvíc). Věštec hlídá jen soulad
s pravidly, ne že je výsledek rozumný.

**c) Ruční zkouška (pocit).** Materials lab (`love . --materials`) dostane výběr materiálu
a povlaku (na desktopu klávesy, ne sloty). Na každou kombinaci jde vyzkoušet vodu, lávu,
oheň, led, sklo a sůl v jednom levelu.

**d) Zpětná vazba hráči.** Každý stav je vidět: plamínky (hoří), kapky (mokrý, taje),
pára (zasyčí), praskliny (křehký po tvrdším dopadu), ikonky nad míčkem (dnešní kapka).
Zánik vždy s hláškou *proč*. Bez toho to bude působit jako náhoda, ne jako svět.

---

## 8. Rozhodnutí (uživatel, 2026-12-07)

1. **Zánik míčku** (uhel, střepy, roztátí): míček je **ztracený do konce levelu**, žádná
   trestná rána. Rána, při které zanikl, se počítá normálně. Jeho slot zešedne s ikonkou
   příčiny (uhlík, střepy, kapka) a hraje se dál dalším míčkem. V dalším levelu je zase
   celý. Když zaniknou všechny, hráč dostane na zbytek levelu basic míček, takže nikdy
   nezůstane bez míčku. Hláška zůstává. **Hotovo** (`Loadout.loseSlot`, `Status.lose`).
2. **Bullet**: udělat všechny tři varianty (zvláštní tělo jako dnes, upgrade „hrot“ na
   jakýkoli materiál, řádek tabulky „ocelový hrot“), porovnat v laboratoři materiálů a
   nechat, co funguje. Kritérium: nejzajímavější kombinace a žádné výjimky v pravidlech.
   U hrotu se vrtání nepočítá jako tvrdý dopad.
3. **Sloty na upgrady rostou během runu:** start se 2 sloty. Později se v nabídkách objevují
   míčky se 3–4 sloty, fúze dá větší počet slotů z obou míčků a obchod nabízí drahé
   „+1 slot“. Nesmí to brzdit experimentování.
4. **Základní míček = „basic“** (golfový míček, hustota 1,13, ve vodě klesá), ne guma.
   Je to referenční řádek tabulky. Run začíná s basic. Materiály se objevují jako karty v
   nabídkách a obchodě a zároveň se odemykají mezi runy (odemčený se pak může objevit
   v nabídce). Meta-progrese rozmanitosti, ne síly.
5. **Název: zatím „upgrade“** (místo povlak / coating). Možná se později přejmenuje (charm,
   sauce), proto držet název v UI textech na jednom místě.

**Pořadí prací:** nejdřív malý hratelný kus jen s basic, kovem a dřevem (kroky 1 a 2), pak
zahrát a rozhodnout. Sklo a led až potom, houbu (nasávání z mřížky) nakonec.

### Ledový biom (schváleno): pomalé mrznutí

- Okolní teplota pod nulou je **vlastnost biomu** (žádné `if biome == ice`).
- Voda, která se 1–3 s dotýká ledu nebo sněhu, nebo stojí na místě, zamrzne. Tekoucí voda
  chvíli teče a pak ztuhne. Kapky z vodního míčku nebo spreje padají jako sníh.
- Důsledky: rozbitá přehrada udělá zamrzlý vodopád (rampa, zeď) a vodní míček staví
  ledové útvary.
- Ledový upgrade tu ztrácí výhodu, ale mrazí okamžitě a do hloubky (celé jezírko).
- Obchod v ledovém biomu nabízí víc ohnivý upgrade.
- Výkon: kontrolovat jen aktivní vodu v probuzených chuncích.

Drobnost: texty upgradů ještě říkají „hole“ (např. *seeker: curves towards the hole*).
Cíl je **portál**.

---

## 9. Krok 1: co je hotové (2026-12-07)

- `src/balls/materials.lua`: tabulka pro stávající těla. Basic (standard, 1,13), kov (heavy),
  pryskyřice (sticky), bullet a growing zatím se svými jmény. Povlaky jsou popsané stejnými
  slovy (heatSource, coldSource, heatProof, bounce, swims, charge).
- Odraz z materiálu, povlaky ho mění: bouncy dá víc, water nic.
- Vztlak z hustoty (`Status.liquidForces`). Dosavadní pevný „vztlak“ tlačil míček **dolů**
  a v klidu se vůbec neuplatnil. Láva je kapalina s hustotou 3 a velkým odporem.
- Stav tepla: oheň, láva a odpálený ohnivý povlak ohřívají, voda zchladí (pára),
  led a sníh chladí, teplo samo vychladne. Horký míček (≥ 1,5) taví a zapaluje jako
  ohnivý povlak. Kov z lávy tak chvíli taví sníh.
- Hořlavost: pryskyřice v ohni chytne, za 3 s shoří, „BURNT UP!“ a je ztracená do konce
  levelu (§8.1). Mokrá nechytne.
- Doutnák: výbušná nálož je živá od odpalu. Teplo ji zapálí a za 1,5 s bouchne.
  Výbušný + ohnivý = časovaná bomba.
- Lávu nespálí to, co je `heatProof` (kov, bullet, ohnivý povlak, lávová stopa). Z lávy se
  střílí slabě.
- Opraveno při tom: lepivý míček se přilepil i ve vzduchu (na vrcholu lobu), teď jen
  když se něčeho dotýká.

## 10. Pemza, led, sklo (2026-12-07)

Všechny tři jsou jen řádky tabulky a vzhled (`src/balls/material_ball.lua`). Chování plyne
z pravidel ve `src/balls/status.lua`:

- **Pemza** (0,8, tření 0,8, odraz 0,15, `heatProof`): jen čísla. Lehká, takže plave na vodě
  i na lávě, nedělá krátery, nerozbije led a výbuch ji odfoukne. Drsná, takže se po dopadu
  skoro nekutálí. Láva ji nespálí. Drolení (`crumbles`) je pravidlo, které zatím žádný
  materiál nepoužívá.
- **Led** (0,9, tření 0,02, `melts`): klouže. Teplo ho taví: zmenšuje se (oheň
  0,18 a láva 0,7 velikosti za s) a odkapává z něj voda, nad lávou pára. V lávě
  neshoří, roztaje („MELTED!“, ikonka kapky).
- **Sklo** (2,5, odraz 0,35, `brittle = 450`): tvrdý dopad na tvrdé („SHATTERED!“,
  střepy). Písek, sníh, voda a bláto ho vezmou měkce. Ve vodě je každý náraz měkký.
  Vrtání (hrot) se za náraz nepočítá.
- Velikost (`matScale`) patří míčku na celý level. Obnoví se při ztrátě a v dalším levelu.

## 11. Sůl, jíl, uhlí (2026-12-08)

Každý biom má materiál, na kterém v něm záleží. Opět jen řádky tabulky, nová pole a vzhled.

- **Sůl** (solný důl, ledové jeskyně; 2,2, drsná, `thaws`, `dissolves = 0,04`): sníh a led,
  kterých se dotkne, roztají na vodu. Pod vodou se rozpouští: zmenšuje se o 0,04 velikosti
  za s (podle toho, jak moc je ve vodě) a kolem ní se usazuje kamenná sůl. Když je moc
  malá, je pryč („DISSOLVED!“). Je těžká, takže ve vodě klesne ke dnu.
- **Jíl** (bažina; 1,8, odraz 0, `collects`, `bakes = "ceramic"`): neodráží se a nabírá
  písek a sníh. Teplo (oheň, láva dvakrát rychleji, `Status.BAKE_TIME` = 1 s při teple 1)
  ho vypálí na **keramiku** (`Materials.FORMS.ceramic`: odraz 0,38, `heatProof`,
  `brittle = 420`). Je to jednosměrná změna na celý level, při ztrátě nebo v dalším
  levelu je z něj zase jíl. Syrový jíl láva spálí.
- **Uhlí** (ohnivé jeskyně; 1,3, `heatProof`, `smoulders = 20`): když ho zapálí teplo
  zvenku (oheň, láva, výbuch, ohnivý povlak), žhne 20 s na teple 1,5
  (`Status.EMBER_HEAT`). Zapaluje plyn, prach i trámy a taví sníh, jako rozžhavený míček.
  Samo neshoří. Voda ho zhasne. Na lávě plave a chytne od ní.
- Odemčení: sůl za rozpuštění kamenné soli vodou, jíl za vyrobení bahna, uhlí za zapálení plynu.

## 12. Valení, měkká houba, bobtnání (2026-12-08)

- **`roll`** je odpor valení. Tření brzdí jen míček, který klouže, takže „drsná“ pemza se
  dřív kutálela stejně daleko jako basic. Na zemi (dotyk s pevnou buňkou, ne ve vodě ani v lávě)
  míček zpomaluje o `roll × g` a jeho rotace slábne (`Status.SPIN_DAMP`).
  Hodnoty:
  - led, basic a kov 0 (basic a kov drží zlaté testy dopadů);
  - sklo 0,02;
  - keramika 0,05;
  - dřevo a uhlí 0,08;
  - sůl 0,25;
  - pemza, jíl a pryskyřice 0,3;
  - houba 0,5.

  Slovo „rough“ na kartě znamená `roll ≥ 0,2`.
- **`soft`** (houba): suchá nic nerozbije, neudělá kráter a nerozbije sklo ani led.
  Od poloviny nasáklosti bouchá jako běžný míček (`Materials.soft`).
- **`swells`** (houba, 1,4): velikost roste s nasátou vodou. Když se vymačká nebo vyschne,
  splaskne. Tím nahrazuje zrušený rostoucí míček.

## 13. Upgrady se sčítají (2026-12-08)

Stejný upgrade může být na míčku až třikrát (`Props.MAX_STACK`). Každá kopie zabírá vlastní
slot a je silnější. `ball.props[id]` je počet kopií. Funkce `Props.has` dál vrací ano/ne,
`Props.count(ball, id)` vrací počet a `Props.stacked(ball, id, x, per)` sílu (x × per^(n−1)).

Pole `stacks` v `Props.LIST` říká, jestli se upgrade sčítá:

| Upgrade | Další kopie |
|---|---|
| explosive, blast_impact, charge | poloměr výbuchu × 1,35 |
| digger | krátery × 0,7, víc buněk za snímek |
| ghost | projde stěnou o tloušťce 5, 8, 11 buněk |
| jump | o skok víc za ránu |
| bouncy | odraz o další tři čtvrtiny ke stropu (pod 1) |
| fiery | víc tepla a větší dosah |
| ice | širší mrznutí |
| freezer | poloměr + 2 |
| magnet | dosah + 60 % |
| grip | drží pevněji |
| seeker | táhne silněji |
| acid | víc buněk za snímek |
| spray, sand_trail, lava_trail | víc materiálu |
| water, floaty, greedy, anchor, tip | nesčítají se: jsou jen jednou a míčku, který je má, se znovu nenabízejí |

Ve specifikaci míčku je kopie opakované id v `props`. Řetězcový zápis je `explosive*2`
(`Loadout.toString` / `parse`), takže uložené sloty runu počty zachovají. Jméno míčku zní
„METAL + EXPLOSIVE x2“.

- **Obchod:** karta upgradu, který míček už má, nabídne „STRENGTHEN x2“. Plný míček ho
  může vzít místo jiného svého upgradu.
- **Fúze:** počty se sečtou, nejvýš do 3.
- **Laboratoř:** dlaždice upgradů počítají 0 → 1 → 2 → 3 → 0.

## 14. Triky, vzácnost, různorodost obchodu (2026-12-08)

Nové upgrady mění to, jak se hraje, nejen o kolik (`src/balls/props/tricks.lua`).

**Ťuknutí za letu.** Jedno ťuknutí spustí všechny tyto upgrady, které míček má, a k tomu dvojskok:
- **Recall** (vzácný): míček letí zpátky tam, odkud byl odpálen.
- **Portal hop** (legendární): skok o 9 buněk dál po dráze letu skrz cokoli, jednou za ránu na každou kopii.
- **Gravity flip** (legendární): na 1 s padá míček nahoru.
- **Wind** (vzácný): poryv v okruhu 14 buněk (+4 za kopii) odfoukne volný písek, vodu, prach,
  plyn a nugety až o 10 buněk a odstrčí volné kusy a sudy.

**Náraz.**
- **Split** (legendární): první náraz rány odhodí 2–3 střepy. Ty 4 s sbírají mince a zlato. Pro portál se počítá jen míček.
- **Heavy hit** (vzácný): 0,3 s po nárazu váží míček jako kov (`Materials.weight` × 4), takže rozbíjí sklo, led a písek.
- **Lucky** (běžný): tvrdý náraz má 25% šanci (na každou kopii) vyrazit pár nugetů.

**Stopa.**
- **Powder trail** (běžný): míček za sebou kreslí zápalnou šňůru ze střelného prachu. Další rána ji zapálí tam, kde začíná. Ohnivý míček ji zapálí hned.

**Vzácnost.** `tier` v `Props.LIST`: common, rare nebo legendary. Váha na kartách je 1 / 0,5 / 0,15. Karta má barvu podle vzácnosti a název vzácnosti u druhu. Za vzácné jsou dál ghost, seeker, steel tip, jump a anchor.

**Obchod.**
- Biom, kam se jde, zvýhodní svoje upgrady (`Run.SHOP_FAVOURS`), včetně nových.
- Karty z minulého obchodu nepřijdou hned znovu (`run.lastOffered`).
