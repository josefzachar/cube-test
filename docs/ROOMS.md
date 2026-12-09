# Místnosti postavené na materiálech

Stav k 2026-12-07 (větev `rooms/new-interactions`). Navazuje na
`docs/BALL_MATERIALS.md` (materiály a upgrady míčků) a na biomy v
`levelgen/themes.lua`. Kód: `levelgen/rooms.lua`, výběr: `levelgen/course.lua`,
váhy podle biomu: `Themes.ROOMS`.

## Pravidla pro místnost

1. **Jedna otázka, víc odpovědí.** Basic míček místnost vždycky projde (lob,
   víc ran). Správný materiál nebo upgrade je zkratka nebo vydělá mince,
   nikdy jediný klíč. Run začíná s basic, par počítá bot s basic.
2. **Mince odměňují specialistu.** Mince na dně vody pro míček, který klesá,
   mince nad lávou pro míček, který na ní plave. Výběr materiálu v obchodě pak
   má smysl.
3. **Příčina musí být vidět.** Plyn je vidět dřív, než bouchne, skleněná
   podlaha vypadá jinak než skála, solná noha pilíře má jinou barvu.
4. **Místnost, která do biomu nepatří, v něm není** (`only` v katalogu: sníh
   jen v ledových jeskyních, solný pilíř jen v solném dole).

## Nové místnosti

| místnost | biom (váha) | otázka | basic | zkratka / mince |
|---|---|---|---|---|
| **lava river** | ohnivé ×3, sklárna ×2 | široká láva přes celou podlahu, uprostřed skalní ostrůvek | dva loby přes ostrůvek | pemza přepluje (pomalu, rána z lávy je slabá) a sebere 2 mince na hladině; kov leze po dně |
| **gas dome** | bažina ×4, ohnivé ×1,5 | klenba plná plynu nad cestou, nad ní kapsa se zlatem na podlaze z dřevěných trámů | projít pod plynem | zapálit (sud pod klenbou, ohnivý upgrade, výbuch): hořící plyn zapálí trámy, ty shoří a zlato se sype dolů do místnosti. Suché dřevo chytne, mokrý míček ne |
| **steam chimney** | ohnivé ×2,5, sklárna, bažina (jen tyto) | vysoký komín: dole vstup, nahoře východ. Podél římsy úzký průduch s horkou puklinou, která v cyklech fouká páru (2,5 s ano, 2 s ne; puklina září, když fouká) | šplhá po policích ve „schodišti“ vedle průduchu (max 8 řádků na schod) | dřevo vjede do průduchu, když fouká, a pára ho vynese až k východu |
| **salt plug** | jen solný důl (brána) | kamenný pilíř na solné noze, u něj vodní sud | rozbít sud, voda nohu rozpustí | vodní nebo mokrý míček, výbuch, bullet |
| **glass floor** | sklárna ×4, poušť ×1,5 | skleněná podlaha nad jeskyňkou se 3 mincemi | přejet po skle (valení ho nerozbije) | kov dopadne a probije se dovnitř; basic jen tvrdou ranou dolů; skleněný míček se o sklo rozbije. Ven: ranou zpět dírou |
| **snow slope** | jen ledové jeskyně | svah k vysokému východu pod hlubokým sněhem | lob na římsu (sníh měkce chytí) | ohnivý vytaví žlab, v mrazu z něj je ledová skluzavka; led klouže |

## Těžké místnosti (jen pozdní levely)

`minStage` v katalogu: místnost přichází až od tohoto levelu runu (`p.stage`).

| místnost | od levelu | otázka |
|---|---|---|
| **rising chamber** (stoupající komora) | 4 | hluboká jáma mezi dvěma vysokými římsami, uprostřed ze stropu visí skála, cesta vede pod ní a nahoru po policích na druhé straně. Na dně voda (v ohnivých jeskyních a sklárně láva), která **stoupne s každou ranou** (`src/tide.lua`, voda o 2 řádky, láva o 1), čárkovaná ryska ukazuje, kde bude po příští ráně. Průchod pod skálou zaplaví po 3–8 ranách. Plovoucí míček se nechá vynést, těžký podplave. Hladina se zastaví pod římsami. |
| **flooded gallery** (zaplavená štola) | 5 | dlouhá štola zalitá vodou, nad hladinou jen 3–4 řádky vzduchu (žádný lob), ze stropu do vody 2–3 kamenné závěsy, pod každým 3 řádky vody. Míček, který klesá (basic pomalu, kov dobře), se pod závěsem podnoří; plovoucí (dřevo, pemza) se o závěs zastaví, pokud ho nerozbije výbuch. Na dně mezi závěsy zlato. |

## Úpravy stávajících

- **Schované odměny jsou hromady zlata, ne 1–3 mince** (nugety, 1 mince za kus):
  trezor ~15–20, kapsa nad plynovou klenbou ~8–12, jeskyňka pod skleněnou
  podlahou ~20–26, dno jezírka a jezera ~6–7. Mince nad lávou zůstávají
  (to jsou mince „za riziko“, ne schované).
- **Násypky a přehrady**: nádrž je přes celou jámu a níž (6 řádků vzduchu nad
  podlahou), skleněné / ledové dno je jedna řada přes celou šířku – velký cíl
  zespodu.
- **Ledový most**: krček je 6–8 buněk dlouhý (byl 2–3), dá se na něj mířit.

- **pond**: mince na dně (pro míček, který klesá: kov rychle, basic pomalu).
- **lake**: mince u dna u prvního břehu.
- **lava pit**: mince těsně nad lávou (pemza).
- **dam v ledových jeskyních vypnutý** (váha 0): voda z nádrže v mrazu zamrzne
  ve výtoku a k lávě nedoteče. Zamrzlá přehrada (frozen dam) zůstává.

## Směr levelu

- **První tři levely runu** vedou vždy zleva doprava a dolů (`p.stage <= 3`).

- První řada vede náhodně zleva doprava, nebo zprava doleva (dřív vždy zleva).
- Asi čtvrtina levelů (ne tvar „sestup“) **stoupá**: každá další řada je nad
  vším, co už stojí, a vede k ní lezecká šachta (`climb shaft`) se střídavými
  policemi nejvýš 11 řádků od sebe. Stoupající level stoupá celý, takže
  šachta nahoru nikdy nenarazí do místnosti.
- Směr losuje vlastní generátor ze seedu, takže místnosti zůstanou stejné.
  `--set climb=true/false`, `--set startDir=1/-1` pro nástroje.

## Testy (`love . --test --only levelgen`)

- každá místnost je uzavřená komora s průchodem (platí pro všechny v `Rooms.ALL`);
- mince leží tam, kam patří (ve vodě, v suchém řádku nad lávou);
- lávová řeka: pemza spuštěná nad mincí na lávě plave a minci sebere;
- plynová klenba: plyn sám nespadne a krusta sama nepraskne; výbuch sudu plyn
  zapálí, schovaný sud vybuchne a krusta zmizí celá (dřív krustu rozbíjely
  jen náhodné malé výbuchy plynu a v ~15 % případů vydržela);
- parní komín: police nejsou dál než 9 řádků od sebe; dřevo na průduchu
  vystoupá aspoň 60 % výšky komína, basic ne;
- solný pilíř: zavřený, dokud se nerozbije vodní sud, pak voda nohu rozpustí;
- skleněná podlaha: basic valený přes ni ji nerozbije, kov spuštěný z výšky ano;
- `only`: sníh a solný pilíř jen ve svém biomu, v ledových jeskyních žádná přehrada.

Konkrétní místnost na kontaktním archu:
`tools/love_bg.sh --levelgen --sheet <dir> --arch rooms --count 3 --set "roomPlan=gas dome" --set theme=bog`

## Další nápady (čekají)

## Parní komín: jak funguje pára

- Páru vyrábí **parní průduch** (`src/gas.lua`, průduch s `kind = "steam"`):
  když fouká (`Gas.STEAM_ON`/`STEAM_OFF`), drží celý sloupec nad puklinou
  (4 buňky široký, až `STEAM_REACH` řádků) plný páry – proud. Samovolně
  stoupající pára byla náhodně řídká a dřevo vyneslo jen někdy. Voda na lávě by nefungovala: láva od vody
  chladne na kámen a pára by po chvíli došla.
- Pára v otevřené jeskyni stoupá nepravidelně a rozptýlí se. Míček v ní je
  v průměru jen z poloviny, proto je průduch úzký (stěny drží sloupec
  pohromadě) a komín je nižší (1,3 × výška místnosti: pára zmizí asi po 60
  řádcích).
- `Status.STEAM_DENSITY` je 1,5 (bylo 0,9): při 0,9 se dřevo v reálném
  sloupci páry jen vznášelo nad průduchem.
- Výkon: když průduch fouká, v komíně je až ~400 buněk páry. Na mobilu
  ověřit.
- **Zavlažovací fairway** (propadlé hřiště): potrubí a postřikovače už dává
  biom (`PASS.course`); místnost, kde výbuch potrubí zaplaví bunkr na bláto
  nebo naplní jezírko jako most pro dřevo.
- **Řetěz sudů s plynem**: kapsa plynu pod stropem, výbuch řetězu ji zapálí.

## Hidden chests (levelgen/hidden.lua)

Upgrades should take effort. `p.hiddenChests` (a run: 1 a level from level 2, sometimes 2 later) places chests off the way:
- **cavity**: a chamber sealed in rock with a gold heap. A 3–5 cell earth plug (visible brown patch) separates it from a chamber's side or from above; gold ore on both sides of the plug's mouth is the hint. Dig it, blow it up, or ghost through it.
- **nook**: a niche cut into a wall 14–28 cells above the floor, with a lip at its mouth. Get in with a precise lob, a jump or a bounce.

When a level has hidden chests, the treasure room on the way holds a heap of gold instead of an upgrade chest.

## Timber (src/beam.lua: it burns away, what it held falls)

- **timber loft**: a shelf hung under the ceiling with gold ore on it and a barrel under it. Blow the barrel (or bring a fiery or lit coal ball): the shelf burns and the ore falls and cracks into nuggets.
- **timber barricade** (a gate, not required): timber from floor to ceiling with an explosive barrel against its near side. It burns open.
- **timberShelf** (a room modifier, any room with room under its ceiling): the same shelf without the barrel, with gold ore or rock salt on it. Fire from anywhere brings it down.
- Biomes: most in the salt mine and the desert (shored-up mines) and the bog (burning gas).

## Level flavours (levelgen/run.lua Run.FLAVOURS)

From level 3 on, each level of a run has a character. It depends on the level's biome too, so the map's two branches mostly differ. Within one biome no flavour comes twice in a row, and the name shows when the level starts. A flavour weights its rooms and gates, uses its own room twist most of the time, and tunes the level's shape:

| Flavour | Rooms | Shape |
|---|---|---|
| **Flooded Halls** | lakes, siphons, the flooded gallery, dams | — |
| **The Furnace** | lava, gas, timber, barrel chains | +2 barrels |
| **Loose Ceilings** | hoppers, glass floors, ice bridges, boulder slopes | — |
| **Great Caverns** | caverns, lakes, chasms | wide, open, tall rooms, one long row |
| **The Warrens** | corridors, forks, bunkers | tight, low, an extra gate, snake |
| **The Shafts** | drops, chasms | a descent of short rows |
| **The Hoard** | vaults, gold under glass and timber | +1 hidden chest, gold veins, more coins |
| **mixed** | no bias | — |

## Room to fly

- **great hall**: twice the usual height and two or three rooms wide. It has a domed ceiling, rolling hills, a lake in a hollow and 3–5 rock ledges in the air (coins, with a gold heap on the highest). The way out is low on the far side or up on a high shelf. A run puts one in every other level from level 3 (`p.bigRoom`): Great Caverns always, The Warrens never.
- The pillar gates (rock wall, dirt plug, glass wall, barrel chain, timber barricade) and the tank traps (dam, hoppers, frozen dam) have bigger chambers: wider, and 16–21 rows tall instead of 13–17.

## Hidden chests vary

- Cavity shapes: box, round grotto, tall crack, long low gallery (the chest at its far end).
- Plugs:
  - earth, with gold ore round its mouth;
  - glass, a window to break;
  - timber, to burn;
  - rock salt, which water dissolves (mostly in the salt mine).
- With the chest: a gold heap, a pool round the chest's step, or gold ore in the walls.
- Nooks vary in width, depth and height (14–36 rows above the floor).

## Trap materials (Rooms.trapMaterial)

The rock wall's and the barrel chain's pillar are stone only about a quarter of the time. Otherwise they are built of what the biome has:
- glassworks: glass;
- salt mine: rock salt, with a water barrel instead of an explosive one;
- ice caves: ice;
- fire caves: glass and gold ore;
- bog and course: earth;
- elsewhere a mix.

Each also opens its own way: glass breaks, salt dissolves in water, ice melts, earth is dug, and gold ore cracks into nuggets (a reward). Every one opens to its barrel.

The flooded chamber (formerly the rising chamber: nothing rises any more) comes from level 4. With water, the pit stands full above the curtain's foot: dive under it. With lava (the hot biomes, only from level 8) there are two rows of lava with stepping stones over them and plenty of air.

## Stonework in the biome's material

Each room (not the tee, the green or a treasure room) picks one material for its stonework (`Rooms.structMaterial`): stone 35 % of the time, otherwise what the biome has (`Rooms.STRUCT_MATERIALS`). The salt mine uses rock salt and timber, the ice caves ice, the glassworks glass, the bog timber and earth, and the classic caves a mix.

`Rooms.dressStructure` rebuilds the designed stone pieces in that material: ledges, steps, platforms, bridges and pillars. A piece is rebuilt only if all of these hold:

- it is thin, with at least a third of it facing air;
- it is at least 8 columns from the openings;
- it is not part of the gate;
- nothing liquid or loose touches it (water, lava, sand, mud, snow, powder, gas, the portal). Linings of basins and tanks therefore stay stone.

The ledges `levelgen/decor.lua` adds in open chambers take the material of the room they are in.

Materials are never recoloured: every material keeps its own look, so the player can tell what it is and how it breaks. Timber burns, glass shatters, salt dissolves, ice melts and earth can be dug.

`result.rooms[n].material` is the room's pick, and `.structure` is set when something was actually rebuilt.
