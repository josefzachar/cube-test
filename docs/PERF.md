# Performance: measuring, rules, tests

How we find where the game is too heavy, and when.

## 1. The frame profiler (always on): `src/perf.lua`

`love.run` is LÖVE 11's loop with a stopwatch around each part (`Perf.run`).
Every frame is split into:

| part      | what it is |
|-----------|------------|
| `events`  | input and window events |
| `update`  | `love.update`, split into `update.*` sections (`src/game_update.lua`, `level.lua`, `levelgen/run.lua`) |
| `draw`    | `love.draw` (the CPU side: building sprite batches, draw calls), split into `draw.*` |
| `present` | `love.graphics.present`: the GPU finishing the frame, and the wait for vsync on phones |
| `sleep`   | LÖVE's 1 ms sleep |
| `other`   | the rest of the frame: what none of these saw (the OS, LÖVE itself) |

`update.other` / `draw.other` are the parts of update / draw no section covers. When either grows, a section is missing.

Counters for each frame:

- `cellsSim`: cells simulated.
- `chunksOn` / `chunksOff`: awake chunks on screen and off it.
- `bodies`, `contacts`: Box2D bodies and contacts.
- `particles`, `boulders`.
- `ball`: moving or resting.
- `memKB`: Lua memory.
- `allocKB`, `updateKB`, `drawKB`: memory allocated in the frame, per part.
- `canvasPatched`: static cells repainted.
- `simSteps`.

A **spike** is a frame longer than 1.6 frame budgets. The budget is 1/refresh rate. For each spike:

- the report names the top sections, the counters and the notes (`Perf.note`: "chaos…", "static canvas rebuilt");
- it is printed to the console (`[perf] spike …`);
- it is appended to `perf_spikes.log` in the save directory, at most 500 lines a session.

**F3** (or **three fingers** on a touch screen) shows the graph:

- the last 300 frames as stacked bars: orange update, blue draw, grey present, red other;
- the budget line;
- the current frame and the last spikes, spelled out.

### How to read a spike

- **`update.*` / `draw.*` large**: our code. The section names the culprit, and the counters say how much work it had.
- **`present` large while update+draw are small**:
  - the GPU: fill rate, too many draw calls, a canvas rebuilt;
  - or a missed vsync.
- **`other` / `events` large**: outside the game. Examples are the OS, thermal throttling, or another app.
- **`chunksOff` high while nothing happens on screen**: work off screen. It must happen, but it must be cheap (see the rules).
- **`memKB` climbing from hole to hole**: something keeps old levels alive (see the leak below).

### The phone's log

Run `tools/pull_perf_log.sh [device-id]`. It copies `perf_spikes.log` out of the app's data container with `devicectl`.

## 2. Synthetic scenarios and game tests: `love . --perf [name …]`

`src/perf_suite.lua` runs scenarios in the real game: real levels, real drawing, a fixed 1/60 s step. It prints a report, which is also saved as `perf_report.txt` in the save directory. Names filter: `love . --perf lab`, `love . --perf run1`.

| scenario | what it isolates |
|----------|------------------|
| `lab-idle` | the materials lab (860×170) at rest. Must cost almost nothing: work that grows with the level's size while nothing happens shows up here |
| `lab-gc` | the same, with the garbage collector running all the time: what its steps cost in a big heap |
| `lab-pan` | the ball and camera jump along the lab: drawing new places, bodies around the ball |
| `lab-chaos` | everything in the lab set off at once: explosions, collapses, floods, fire |
| `lab-chaos-far` | the same chaos with the camera far away: the cost of work nobody sees |
| `run<seed>-hole<n>` | game tests: a bot plays the first 6 holes of story runs 1 and 2, shooting at the hole whenever the ball rests |

For each scenario the report gives:

- update+draw, update and draw (avg / p95 / max);
- spikes (frames over 8 ms);
- KB allocated per frame;
- the heap, and what a full garbage collection of it costs;
- the 8 most expensive sections;
- the counters (avg / max);
- the 3 worst frames, spelled out.

**Budgets (desktop Mac):** update+draw p95 ≤ 4.5 ms, and at most 1 % of frames over 8 ms. A phone is about 3–4× slower, so 4.5 ms here is ~16 ms there.

## 3. Rules

1. **Nothing may cost in proportion to the whole level while nothing happens.** Periodic sweeps over the grid are not allowed: walk the sets (`level.cellsByType`, `level.typeCount`) or the awake chunks. `lab-idle` is the test. (Off-screen work still happens: nothing is switched off outside the view. It only has to be cheap.)
2. **Work in proportion to what happens, deferred if needed, never dropped.** A big event (an explosion, a collapse) may take a frame or two. It must not make every frame heavier.
3. **Drawing costs what is on screen.** Per type, the renderer walks either every cell of the type or the screen's rows, whichever is smaller.
4. **A section around anything that can cost more than ~0.1 ms**, plus a counter for the amount of its work:
   ```lua
   local t = Perf.now()
   …
   Perf.add("update.something", t)
   Perf.count("somethingCells", n)
   ```
5. **Old levels must go.** `Game.init` destroys the previous Box2D world. LÖVE holds everything given to `setUserData` until the world is destroyed, and through it the whole level.
6. **Allocate little per frame** (`allocKB`). Every KB is the garbage collector's work later. Tables and strings in a draw loop add up.
7. **Before and after a performance change**: `love . --perf` (or the affected scenarios). Put the numbers in the commit message.

## 4. Found and fixed with it (2026-12)

| finding | cost | fix |
|---------|------|-----|
| `Fire.cleanupStrayCells` scanned a quarter of the whole level every 30 frames, even with nothing burning | 7 ms twice a second in the lab (~25 ms on a phone): the "frame drops from nowhere" | walks only fire and smoke cells |
| every new hole / lab start kept the previous level: no `world:destroy()` | +70 MB per lab start, a heap the garbage collector had to walk ever longer | `Game.init` destroys the old world |
| the renderer walked every glass / water / sand / gold cell of the level each frame | 1–4 ms in the lab with nothing on screen | scans the screen's rows when that is cheaper |
| steam moved by adding keys to `Fire.steamCells` while `pairs()` walked it (undefined: cells met twice, rehashing), a new table per move; nothing throttled it off screen | the lab's steam vent (~2000 cells): `lab-idle` p95 9.3 ms, 140 spikes, 190 KB/frame | moves applied after the loop, the cell table reused; far steam moves one step in `FAR_EVERY` like the cells - `lab-idle` p95 5.5 ms, 0 spikes, 38 KB/frame; `lab-chaos` 17.2 -> 10.3 ms |

Still open, measured:

- The cell simulation in chaos: `update.cells` p95 ~6 ms on the Mac. Floods and falling sand everywhere: inherent work, a candidate for budgets and deferring.
- `update.bodies`: 1–2.5 ms in chaos.
- `draw.runUI` allocates ~13 KB per frame.
- Frost sweeps all the water every 0.25 s: 0.3–1 ms in ice levels.
- A full GC of the lab's heap takes 60–70 ms. The incremental collector spreads it, and so far no measured spike.
