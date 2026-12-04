# Level generator (levelgen)

An offline tool for experimenting with procedural level generation. It is
separate from the game: the game only has two entry points in `main.lua`
(`--levelgen` and `--play-level`). Deleting this folder and those lines
removes it completely.

## Running

```
love . --levelgen [--seed N] [--arch A] [--set name=value ...]  # interactive tool
love . --levelgen --sheet <dir> [options]  # contact sheet PNG of many levels
love . --lab                               # test lab: click a test level to play it
love . --play-level <file.json>            # start the game in a level file
love . --test                              # game tests + levelgen tests
```

Contact sheet options: `--arch <archetype>|mixed`, `--count 12`, `--seed 1`,
`--bot` (also play every level with the bot; slow), `--set name=value`
(override any parameter, e.g. `--set chests=2 --set "gate=ice wall"`).

### Test lab (`--lab`)

A gallery of test levels: hand-built ones that each show one mechanic
(barrel kinds, boulders and a bomb, pond and the ice ball, sand ramp, dirt
plug, rubble cave) and generated ones (room courses, generator archetypes).
Click a card to play it in a new game window (close it to come back). `R`
rerolls the generated ones, `A` toggles "all balls" (default: the level's own
ball set). Lab levels are *session* levels: only the level's balls plus what
its chests give, nothing is saved to the player's progress. The **Mutations**
toggles apply to the level you open. Add a level in `scenarios.lua`.

### Run prototype (menu **Run**, `--run [seed]`, or the lab)

`run.lua`: holes from the room generator (longer and gated later, 6 by
default). **Spare strokes** are the run's health: each hole allows par +
spare shots; shots over par cost spare strokes, under par earns them back;
the run is over when a hole runs out of shots. After each hole: coins (10 + 5
per shot under par) and a pick of 1 of 3 offers: a ball for the rest of the
run, a mutation, or +3 spare strokes; reroll for 10 coins. Par is an
estimate (rooms + gates), the bot is too slow to run in the game. `S` skips a
hole (counts as par) to see the progression quickly. Hole 1 is short, so its
middle room is always a "feature" (pond, bunker, boulder slope or a rock wall
to blow up - `featureFirst`). Esc goes back to the menu and ends the run.

**RUN SETUP** tab in the lab: start anywhere in a run - seed, number of
holes, the hole to start at, spare strokes, coins, owned balls and
mutations (the toggles at the top), or "Typical loadout" (holes before it
played at par with a random pick after each). The right side shows every
hole of the run (par, rooms, gates); click one to start there.
Command line: `--run SEED --hole N --holes N --strokes N --coins N --balls a,b --mutations a,b`.

### Tool

- Left panel: generator parameters (hover a control for a description).
  Changing a parameter regenerates the level; sand and water then settle in the
  real engine, live in the preview.
- **Run bot** (B): plays the level to check that it can be finished and to find
  par. Yellow lines are the winning shots, white dots are where the explored
  shots came to rest.
- **Play** (P): opens the game with the current level in a new window.
- **Export** (E): saves the level JSON to `levelgen/output/` (same format as
  `levels/*.json`, plus the generator parameters and par).
- **View** (V): cells / bot effort heat map (distance to the hole the bot
  steers by) / depth below the surface.
- N or Space: new random seed, Left/Right: previous/next seed.

## How it works

1. **Shape** (`archetypes.lua`): each archetype builds a solid/air mask from
   fractal noise:
   - `islands`: staggered shelves forming a zig-zag route down (like the
     hand-made levels)
   - `landscape`: hills, valleys, arches, caves
   - `caverns`: noise + cellular automaton
   - `terraces`: plateaus, cliffs, ramps
   - `shaft`: tall level, down a shaft past ledges; alcoves in the walls
   - `archipelago`: floating islands over the sea
   - `mountain`: a massif (sometimes a volcano with a crater) with dead-end
     caves in its slopes
   - `mine`: a maze of tunnels under the surface (recursive backtracker)
   - `canyon`: two plateaus, broken bridges, a river at the bottom
2. **Clean-up** (`generator.lua`): stone border, smoothing, removal of specks
   and small unreachable air pockets.
3. **Materials**: dirt near the surface, stone deeper down (noise driven),
   rock outcrops at the surface.
4. **Tee and hole**: the tee is placed in the archetype's preferred region on a
   spot with headroom; the hole is chosen among reachable surface spots by path
   distance (`Hole distance` picks the percentile) and carved as a cup.
5. **Hazards**: sand bunkers and ponds are dug into the surface (ponds are
   filled below the lower rim so the water stays in), ice patches, loose sand
   piles, boulders and barrels on surfaces away from the tee and the hole.
6. **Gate** (optional): an obstacle on the way to the hole that needs one of
   a set of balls (`Generator.GATES` in `generator.lua`):

   | Gate | Shape | Balls that solve it |
   |---|---|---|
   | ice wall | wall at a chokepoint of the route, else a shell around the hole | heavy, exploding, bullet |
   | rock plug | same, stone | exploding, bullet |

   Ice and stone gates are checked against the standard ball digging through
   dirt and sand: the hole must not be touchable that way either, so they
   usually end up as a shell around the hole that reaches into the ground.
   | buried in sand | thick mound over the hole | heavy, bullet, exploding |
   | buried in dirt | thick mound over the hole | heavy, bullet, exploding, growing |
   | underwater | hole at the bottom of a lake dug around it | any but the water ball (not a requirement) |
   | high pillar | hole on top of a tall stone pillar | any (a precision shot: every ball can shoot higher than any level) |
   | random | one of the above | |

   One of the solvers becomes the gate ball: in the first chest, or given
   from the start when there is no chest.
7. **Chests**: placed on reachable spots as far from the main route as
   possible (side branches, dead ends, alcoves). With a gate and
   `Content = gate ball` the first chest holds the gate's ball, and that ball
   is not available from the start; otherwise the content is random (decided
   by the game when the chest is opened).
8. **Settling** (`sim.lua`): the level is loaded into the real game `Level` and
   simulated until sand and water come to rest.
9. **Bot** (`bot.lua`): beam search over shots simulated in the real engine
   (same update order as the game). From each position it tries a fan of
   angles x powers, plus a dense putting sweep near the hole; positions are
   ranked by an "effort distance" to the hole where digging is expensive, so the
   search follows the real route and only breaks through gates when it must.
   Terrain changes (craters, broken gates), opened chests and balls found in
   them carry over between shots of a line. While the gate's ball is still in
   a chest, positions are ranked by the way to that chest first.

## Rooms (archetype `rooms`)

A different approach (as in Spelunky, or Noita's hand-made tiles): the level
is a chain of small chambers, each built around one challenge.

- `rooms.lua`: the room catalog. Every room is a closed chamber cut into rock
  (the ball can't fly over the challenge), with an opening in the left wall
  (entry) and/or right wall (exit). Each builder varies sizes and shapes from
  the seed.

  | Room | Challenge |
  |---|---|
  | start | tee; variants: flat, ledge (tee on a high shelf), cave (low cave mouth), water (step over a pool), hill (rolls down to the exit) |
  | green | hole in a funnel |
  | corridor | winding tunnel |
  | drop | enter high, the exit is at the bottom of a tall cave |
  | climb | the exit is on a high ledge: a lob |
  | bunker | wide sand bunker |
  | pond | wide pond (the ice ball freezes it into a bridge) |
  | boulder slope | a boulder at the top of a slope |
  | cavern | a big open cave, half again as tall, earth islands with coins, maybe a pool |
  | lake | a lake across the room, stone pillars to land on |
  | siphon | the tunnel dips into water, a low gap of air over it |
  | chasm | a chasm crossed by thin earth bridges with gaps; a long way round below |
  | dam / sand hopper (set pieces) | a tank of water / sand over lava / a chasm, a barrel under it |
  | barrel chain (set piece, gate) | barrels up to a stone wall: a chain reaction opens it |
  | vault (set piece) | a sealed vault under the floor with coins, a barrel on top |
  | treasure | a chest on a high shelf (holds the next gate's ball, or a bonus ball) |
  | rock wall (gate) | stone wall across the room, a barrel in front: blow it up |
  | dirt plug (gate) | thick dirt plug: exploding or bullet ball |

- `course.lua`: picks `Rooms` middle rooms (`Gate rooms` of them gates), puts a
  treasure room with the gate's ball right before every gate that needs a
  special ball (or gives the ball from the start with `Content = random`),
  lines the rooms up so each entry floor meets the previous exit floor, and
  turns rock near the chambers into dirt.
  - **Width** = length of a row: when a row is that wide, a way down takes the
    course to the next row, which runs back the other way (its rooms
    mirrored), like a snake. Narrow = tall winding course, wide = one long
    row. The ways down (`Rooms.TRANSITIONS`): shaft with ledges, a shaft into
    a lake, a slide (sloping tunnel down, a turn, back down), a drop cave with
    earth ledges; one already used in the hole is rarely picked again.
  - **Modifiers** (`p.modifiers` = chance per plain room, `Rooms.MODIFIERS`):
    a pool sunk into the floor (lava in a fire hole), a bag of sand hanging
    from the ceiling, boulders, a stack of barrels.
  - Room picks: a room already in the hole weighs 4 %, rooms of the last hole
    (`p.avoidRooms`) 40 %, the hole's theme (`levelgen/themes.lua`) biases the
    rest.
  - **Openness** (default 0.7) = how tall chambers and doors are: 0 = low
    chambers with 9-row doors, 1 = chambers as tall as the room and doors as
    tall as the chambers. Open rooms leave room for big arcs and for missing
    a little (aiming a square ball precisely is hard). The green is a funnel:
    a ball landing near the hole rolls in.
  - **Height** = room height (height / 2.5 = 30-64 cells, rooms scale their layout): taller
    rooms mean deeper drops, higher ledges and shelves.
- `Barrels` / `Barrel kinds` put hazard barrels (explosive, sand, water) on
  the floor of ordinary rooms.
- Adding a room: write a builder in `rooms.lua` (see the comment at the top for
  the room format) and add it to `Rooms.PLAIN` or `Rooms.GATES`. The tests
  check that every room is closed except its openings, that there is a way
  through, and that a gate really blocks it.

## Known limitations

- The bot resets boulders and barrels before every shot.
- Chests with random content give the bot nothing (their content is only
  decided in the game).
- The bot uses every ball the level gives (plus the ones found in chests),
  but no manual actions: the exploding ball only explodes on impact (as in
  PLAY mode) and the spraying ball keeps its default material.
- Par is the bot's result, not a guaranteed optimum (the search is a beam
  search with a limited fan of shots).
