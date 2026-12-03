# Míčky: tělo + vlastnosti, sloty, fúze, mince

Návrh z 2026-12-03. Stav: kroky 1–3 hotové, 4 čeká.

## Proč

Měli jsme dva systémy, které dělají totéž: speciální míčky a mutace.
Ice ball ≈ standardní míček + Frost, Exploding ≈ Blast on impact, Spraying ≈
Sand/Water trail, Water ≈ Water trail. V runu se navíc míčky jen hromadí,
hráč nemusí nic rozhodovat. Omezené sloty a fúze z toho dělají volbu (jako
hůlky v Noitě).

## Model

- **Tělo** = jak se míček pohybuje: standard, heavy, sticky, bullet, growing
  (třídy v `src/balls/`).
- **Vlastnosti** = co dělá se světem (`src/balls/props.lua`): ice, water,
  explosive, spray, bouncy, sand trail, blast on impact, digger.
- Dosavadní typy míčků jsou předvolby: ice ball = standard + ice, water ball =
  standard + water, exploding = standard + explosive, spraying = standard +
  spray (`Balls.PRESETS` v `src/balls/init.lua`).
- Mutace = vlastnosti, které run nebo lab dá každému míčku (`src/mutations.lua`).
  Frost se sloučil s ice, Water trail s water (staré id fungují dál).

## Pravidla (krok 2)

| | |
|---|---|
| Sloty | 2 (jen v runu; sandbox a lab mají všechno). Před každou ranou si vybereš, který odpálíš |
| Strop | 2 vlastnosti na míček |
| Nový míček / vlastnost, když jsou sloty plné | zahodit jeden, nebo fúze |
| Fúze | tělo z jednoho, vlastnosti obou (max 2), uvolní slot, stojí mince, nevratná |
| Truhla v jamce | vlastnost na zbytek jamky, nebo nabídka výměny do slotu |
| Brány generátoru | chtějí vlastnost („něco ledového") nebo tělo („heavy"), ne jméno míčku |

## Mince (kroky 3–4)

Během jamky:
1. **Zlaté žíly** ve skále: odstřelíš / vyhrabeš, nugety padají jako písek,
   sebereš je průletem. Výbuchy a kopání mají smysl i mimo cestu k jamce.
2. **Mince na riskantních místech**: nad lávou, za hliněnou zátkou, v písku,
   na římse.
3. **Bonusy za triky**: řetězová reakce, odraz do jamky, zchlazení lávy...

Rány jsou v runu životy, takže každá odbočka pro mince něco stojí. Sběr musí
být velkorysý (nugety se sypou, stačí jimi proletět).

Utrácení: fúze, obchod mezi jamkami (tělo / vlastnost / rány), přelosování
nabídky, případně 3. slot jednou za run. Trvalé odemykání mezi runy má vlastní
měnu, aby se hráč nebál utrácet.

## Pořadí

1. ✅ Sjednotit míčky a mutace (tělo + vlastnosti).
2. ✅ Sloty, zahazování a fúze v runu (`src/loadout.lua`, `levelgen/run.lua`); brány
   a truhly berou míček podle toho, co umí (`Loadout.satisfies`). Bot v labu
   zatím zkouší míčky podle jmen (stačí, par v runu je odhad).
3. ✅ Mince v úrovních (`src/coins.lua`): visí ve vzduchu, sebereš je průletem
   (1 za kus). Generátor (`coins`, v runu 2 + jamka skupin): oblouky, mince nad
   lávou, pod stropem. Zlatá ruda (`src/gold.lua`, `goldVeins`) zůstala jako
   materiál, v runu se ale nepoužívá (hráč chtěl obyčejné mince).
   Run nemá limit ran: par jen přidává mince (méně ran = víc mincí).
4. Obchod a bonusy za triky.
