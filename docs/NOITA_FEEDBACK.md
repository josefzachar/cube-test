# Co si hráči a recenzenti myslí o Noitě (koncentrát pro náš vývoj)

Sepsáno 2026-12-01 z recenzí (PC Gamer, GameSpot, Screen Rant, Bit-tech,
Hardcore Gamer, Common Sense Media, Yahoo), diskusí hráčů (Steam, Tildes),
rozhovorů s vývojářem a komunitní wiki. Zdroje dole. Steam: Overwhelmingly
Positive, ~89 tisíc recenzí, tedy výtky níže jsou výtky k jinak milované hře.

Ke každému bodu: **co z toho plyne pro nás** (golf se čtverečkovou fyzikou,
mobil, krátké seance).

---

## Co hráči milují

### 1. Systémy, které na sebe reagují
Nejčastěji chválená věc: dívat se, jak spolu fyzikální systémy reagují; každý
pixel má fyziku a chemii a reaguje, jak čekáš - a někdy jak nečekáš
(GameSpot, PC Gamer).
- **Pro nás:** každý nový prvek musí reagovat s tím, co už existuje, jinak je
  to jen další dekorace. Voda + oheň = pára (máme), výbuch odpálí barely všech
  druhů (máme), písek z barelu zasype jamku (máme). Při návrhu nového prvku
  vyplnit řádek tabulky "co udělá s vodou / pískem / ohněm / výbuchem / každým
  ballem". Méně prvků, víc interakcí (sedí s tím, co jsi chtěl).

### 2. Hůlky jako balíček karet
Vývojář: systém hůlek je inspirovaný deck-buildingem (Dominion), kouzla se
přesouvají mezi hůlkami jako karty. Komunita: nejlepší část hry.
- **Pro nás:** mutace ballů jako "karty" do 2-3 slotů ballu (tělo / spoušť /
  efekt). Kombinace dají dojem nekonečna z mála dílů.

### 3. Tajemství a společné objevování
Orby, glyfy, nevyřešené "Eye Messages" - komunita je luští roky; "skoro
všechno v téhle hře je práce komunity".
- **Pro nás:** pocit "přechytračil jsem vývojáře". Deník objevů s neodhalenými
  položkami jako "???" (hráč ví, že ještě něco existuje), tajné jamky / zkratky
  v ručních levelech, objev za překonání parametru bota.

### 4. Svatá hora: obchod + 1 ze 3 perků mezi úrovněmi
Mezi oblastmi je bezpečná místnost: obchod (hůlky / kouzla za zlato), oltář se
3 perky - vybereš jeden, ostatní zmizí, reroll za zlato; perky se dají
stackovat.
- **Pro nás:** přesně ten mezikrok mezi jamkami: vyber 1 ze 3 (mutace, ball,
  +údery), reroll za mince, mince z jamek. Volba "jen jeden" je zdroj napětí i
  zábavy.

### 5. Chaos jako humor
Hráči sdílejí GIFy výbuchů a absurdních smrtí (PC Gamer).
- **Pro nás:** na mobilu "sdílej poslední ránu" (krátký záznam / GIF) -
  zadarmo marketing. Fyzikální kuriozity nemazat, pokud nejsou frustrující.

---

## Co hráče štve

### 1. Nefér smrti a nečitelná nebezpečí  ← nejčastější výtka
Smrt od nepřítele mimo obrazovku, náhodně rozmístění nepřátelé, nebezpečí,
která nejdou přečíst; smrti "rychlé, časté a často matoucí"; náhoda působí jako
štěstí, ne zásluha.
- **Pro nás:** hráč musí vždy vidět příčinu (to je i lekce z přednášky).
  - když se mimo obrazovku něco stane a ovlivní ball (padající balvan, vlna
    vody), ukázat to (šipka na okraji, krátký posun kamery);
  - v generovaných levelech nedávat nebezpečí těsně ke startu a jamce
    (generátor to částečně dělá);
  - par počítá bot - generované jamky bez řešení nebo s parem > N vyhazovat;
  - náhodu dávat do *nabídek* (co hráč dostane), ne do *trestů*.

### 2. Žádný tutorial, mizerné vysvětlení
"Téměř žádné instrukce", "chybí tutorial a nastavení obtížnosti", "první cca
30 hodin je tření".
- **Pro nás:** první jamky učí každá jednu věc (scénáře z laboratoře jsou
  hotové tutoriální jamky: barely, jezírko + ice ball, písková rampa...).
  Deník objevů vysvětluje mechaniky v okamžiku, kdy je hráč objeví.
  Mobilní hráč 30 hodin nedá.

### 3. Nejlepší systém mnoho hráčů nikdy neuvidí
Úprava hůlek je matoucí a jde jen mezi oblastmi; podle jednoho hráče (z dat
achievementů) se ~72 % hráčů dostane jen do 2. oblasti - tedy mnozí nikdy
neuvidí to nejlepší.
- **Pro nás:** mutace ukázat hned v prvním runu, s náhledem co udělají;
  žádné skryté statistiky (Noita má desítky čísel u hůlky). Max 2-3 sloty.

### 4. Strmý skok obtížnosti
"Ve třetím biomu obtížnost odbočí rovnou do pekla" (PC Gamer).
- **Pro nás:** obtížnost řídit měřitelně - par a počet bot-střel (výpočetní
  náročnost) jsou míra obtížnosti generované jamky; run řadit od lehkých.

### 5. Žádný pocit postupu
"Žádná meta-progrese", "nedává konkrétní pocit postupu".
- **Pro nás (mobil to potřebuje víc než PC):** trvalé odemykání *variety*
  (nové bally / mutace / barely v nabídkách), ne síly; viditelný cíl ("ještě
  40 mincí do..."), procento deníku objevů.

### 6. "Fyzika je hlavně chaos, který ti škodí"
Část hráčů: s fyzikou se nedá dělat nic zajímavého kromě chaosu, který obvykle
škodí.
- **Pro nás:** odměňovat chytré využití fyziky: objevy, bonus mince za jamku
  pod par díky triku, výzvy typu "dej jamku bez přímé rány". Chaos musí často
  *pomoct* (písek z barelu postaví rampu, výbuch otevře zkratku).

---

## Shrnutí do 7 pravidel pro náš vývoj

1. Každý prvek reaguje s ostatními - méně prvků, víc interakcí.
2. Hráč vždy vidí, proč se co stalo (i mimo obrazovku).
3. Náhoda v nabídkách, ne v trestech.
4. První minuty učí po jedné věci; deník objevů vysvětluje.
5. Nejlepší systém (kombinace ballů) ukázat hned, jednoduše, s náhledem.
6. Mezi jamkami "Svatá hora": vyber 1 ze 3, reroll za mince.
7. Trvalý postup odemyká rozmanitost, ne sílu; vždy viditelný další cíl.

---

## Zdroje

- PC Gamer - recenze: https://www.pcgamer.com/uk/noita-review/
- PC Gamer - "hilarious, horrifying wizard death experiment": https://pcgamer.com/noita-is-a-hilarious-horrifying-wizard-death-experiment-where-every-pixel-is-simulated
- PC Gamer - hráči sdílejí GIFy: https://pcgamer.com/noita-players-are-sharing-beautiful-explosive-gifs
- GameSpot - recenze: https://www.gamespot.com/reviews/noita-review/1900-6417589/
- Screen Rant - recenze: https://screenrant.com/noita-game-review/
- Bit-tech - recenze: https://bit-tech.net/reviews/noita-review/1/
- Hardcore Gamer - recenze: https://hardcoregamer.com/reviews/review-noita/389883/
- Yahoo - recenze: https://www.yahoo.com/entertainment/noita-review-maddening-2d-action-180014933.html
- Common Sense Media: https://www.commonsensemedia.org/game-reviews/noita
- Prima Games - recenze: https://primagames.com/gaming/noita-review
- Steam stránka: https://store.steampowered.com/app/881100
- Steam diskuse (hůlky a data achievementů): https://steamcommunity.com/app/881100/discussions/0/604148566876768427
- Tildes diskuse: https://tildes.net/~games/s1e/noita_1_0_release_date_trailer_october_15
- Game Developer - Road to the IGF (rozhovor): https://www.gamedeveloper.com/game-platforms/road-to-the-igf-nolla-games-i-noita-i-
- 80.lv - rozhovor: https://80.lv/articles/noita-a-game-based-on-falling-sand-simulation/
- Tampere Univ. Playlab: https://tuni.fi/playlab/?p=7804
- Noita wiki - Holy Mountain: https://noita.wiki.gg/wiki/Holy_Mountain
- Noita wiki - Perks: https://noita.wiki.gg/wiki/Perks
- Noita wiki - Mysteries and Oddities: https://noita.wiki.gg/wiki/Mysteries_and_Oddities
- Noita wiki - Wand Mechanics: https://noita.wiki.gg/wiki/Guide:_Wand_Mechanics
