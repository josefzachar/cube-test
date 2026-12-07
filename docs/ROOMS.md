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
| **gas dome** | bažina ×4, ohnivé ×1,5 | klenba plná plynu nad cestou, nad ní za hliněnou krustou kapsa s 3 mincemi | projít pod plynem | zapálit (sud pod klenbou, ohnivý upgrade, výbuch): malé výbuchy prorazí krustu, lobem do kapsy. Suché dřevo chytne, mokrý míček ne |
| **salt plug** | jen solný důl (brána) | kamenný pilíř na solné noze, u něj vodní sud | rozbít sud, voda nohu rozpustí | vodní nebo mokrý míček, výbuch, bullet |
| **glass floor** | sklárna ×4, poušť ×1,5 | skleněná podlaha nad jeskyňkou se 3 mincemi | přejet po skle (valení ho nerozbije) | kov dopadne a probije se dovnitř; basic jen tvrdou ranou dolů; skleněný míček se o sklo rozbije. Ven: ranou zpět dírou |
| **snow slope** | jen ledové jeskyně | svah k vysokému východu pod hlubokým sněhem | lob na římsu (sníh měkce chytí) | ohnivý vytaví žlab, v mrazu z něj je ledová skluzavka; led klouže |

## Úpravy stávajících

- **pond**: mince na dně (pro míček, který klesá: kov rychle, basic pomalu).
- **lake**: mince u dna u prvního břehu.
- **lava pit**: mince těsně nad lávou (pemza).
- **dam v ledových jeskyních vypnutý** (váha 0): voda z nádrže v mrazu zamrzne
  ve výtoku a k lávě nedoteče. Zamrzlá přehrada (frozen dam) zůstává.

## Testy (`love . --test --only levelgen`)

- každá místnost je uzavřená komora s průchodem (platí pro všechny v `Rooms.ALL`);
- mince leží tam, kam patří (ve vodě, v suchém řádku nad lávou);
- lávová řeka: pemza spuštěná nad mincí na lávě plave a minci sebere;
- plynová klenba: plyn sám nespadne a krusta sama nepraskne; výbuch sudu plyn
  zapálí a krustu prorazí;
- solný pilíř: zavřený, dokud se nerozbije vodní sud, pak voda nohu rozpustí;
- skleněná podlaha: basic valený přes ni ji nerozbije, kov spuštěný z výšky ano;
- `only`: sníh a solný pilíř jen ve svém biomu, v ledových jeskyních žádná přehrada.

Konkrétní místnost na kontaktním archu:
`tools/love_bg.sh --levelgen --sheet <dir> --arch rooms --count 3 --set "roomPlan=gas dome" --set theme=bog`

## Další nápady (čekají)

- **Parní komín** (ohnivé jeskyně): voda kape na lávu na dně šachty, pára
  vynese lehký míček (dřevo) nahoru, ostatní šplhají po římsách. Potřebuje
  pravidlo „stoupající pára nadnáší míček s hustotou < 0,7“ (§5 v
  `BALL_MATERIALS.md`), zatím není.
- **Zaplavená štola** (bažina, solný důl): dlouhý kanál s nízkým stropem,
  plovoucí míček se odpálí po hladině, těžký jde po dně.
- **Zavlažovací fairway** (propadlé hřiště): potrubí a postřikovače už dává
  biom (`PASS.course`); místnost, kde výbuch potrubí zaplaví bunkr na bláto
  nebo naplní jezírko jako most pro dřevo.
- **Řetěz sudů s plynem**: kapsa plynu pod stropem, výbuch řetězu ji zapálí.
