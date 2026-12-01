# Square Golf with Cellular Automata

A physics-based golf game where the ball is a square and the level is made of cells that behave like cellular automata. The game is viewed from the side and features interactive sand that can be disrupted by the ball.

**NEW**: Mobile-friendly features are now enabled by default with simplified controls! See [MOBILE_README.md](MOBILE_README.md) for details.

## How to Play

1. Install LÖVE (Love2D) from https://love2d.org/
2. Run the game by either:
   - Dragging the game folder onto the LÖVE executable
   - Running `love .` from the command line in the game directory

## Test Lab

`love . --lab` opens a gallery of test levels: hand-built ones that each show
one mechanic (barrel kinds, boulders and a bomb, pond and the ice ball, sand
ramp, dirt plug, rubble cave) and generated ones (room courses, level
generator presets). Click one to play it in a new window. Details in
`levelgen/README.md`.

## Game Controls

### Touch Controls (Default)
- **Touch and Drag**: Aim the ball (direction and power)
- **Double Tap**: Reset the ball
- **On-screen Buttons**: Use buttons at bottom of screen for common actions

### Keyboard Controls
- **D** (at startup): Switch to desktop mode (disables mobile features)
- **Mouse**: Aim the ball (direction and power)
- **Left Click**: Shoot the square ball
- **R**: Reset the ball to the starting position
- **Space**: Toggle between shooting and spraying modes
- **1-5**: Switch ball types
- **Debug Keys**:
  - **D**: Toggle debug mode
  - **S**: Add 1000 random sand cells (for performance testing)
  - **P**: Add a sand pile at the ball's position
  - **E**: Add a dirt block at the ball's position
  - **Q**: Add a water pool at the ball's position
  - **G**: Generate a new procedural level
  - **W**: Create a water test level
  - **T**: Create a dirt-water test level

## Game Features

### Physics-Based Square Ball
- The ball is a square that rotates and bounces realistically
- Aim and shoot with the mouse to navigate through the level

### Cellular Automata Sand
- Sand cells behave like traditional sand simulations:
  - Sand falls downward due to gravity
  - Sand piles up naturally at angles of repose
  - When hit by the ball, sand can be disrupted and sent flying

### Four Types of Terrain
- **Sand**: Can be disrupted by the ball, behaves like cellular automata, falls and forms piles
- **Stone**: Solid obstacles that the ball bounces off of
- **Dirt**: More durable than sand, doesn't fall but can be displaced by the ball
- **Water**: Flows like a liquid, the ball can pass through it with altered physics

### Hybrid Physics System
- Sand normally follows cellular automata rules
- When sand is hit by the ball with enough force, it temporarily becomes physics-based
- Flying sand eventually settles back into cellular automata behavior

### Par, Discoveries, Ball Status
- Levels can have a `"par"` (generated levels: the level generator bot's
  result). The HUD shows shots and par; the win screen shows the golf term
  (birdie, eagle, ...) and "YOU BEAT THE BOT!" when under par
- Discoveries journal (`src/discoveries.lua`): the first time something
  happens (ice ball freezes water, barrel chain reaction, boulder split, a wet
  ball puts out fire, beating the bot, ...) a banner explains it and it is
  saved with the player's progress. Game systems announce events through
  `src/events.lua`
- Ball status: a ball in water stays wet for 5 s after leaving it (droplet
  icon, drips) and puts out fire it touches (fire turns into steam)
- Armed barrels blink; while the ball is at rest, nearby barrels show how far
  their blast reaches

### Mutations (`src/mutations.lua`)
- Modifiers for every ball you shoot: Bouncy, Frost touch (freezes water),
  Sand trail, Water trail, Blast on impact, Digger (knocks terrain loose more
  easily). Few parts, many combinations (frost + water trail = an ice bridge
  behind the ball). Rewards in the run prototype, toggles in the test lab.
- Finishing a hole gives coins (shown on the win screen)

### Barrels
- One object, three contents (`"kind"` in level files): **explosive** (blasts
  terrain, cuts boulders, sets off other barrels), **sand** (bursts and showers
  sand around: piles up, can bury or build a ramp) and **water** (floods the
  area, puts out fire, fills pits). Hit one hard to set it off; an explosion
  sets off barrels of every kind nearby
- Procedural levels and the level generator mix them (half explosive, a
  quarter each sand / water; `Barrel kinds` in the generator tool)

### Destructible Boulders
- Boulders are made of pixels (like Noita's rigid bodies). Explosions (barrels,
  exploding ball) push boulders and barrels away and cut pixels out of boulders
- Pieces that break off become boulders of their own; crumbs too small to be a
  body fly off and some settle as stone cells, so the stone stays in the world
- An intact boulder still collides as a circle; after the first hit it collides
  as boxes built from its remaining pixels

### Treasure Chests
- Touch a chest with the ball to open it and get a ball: the one shown on its
  lock, or a random ball you don't have yet
- Unlocked balls are saved (`progress.json` in the LÖVE save directory) and are
  available in every level from then on
- In levels: `"chests": [{"x": 1200, "y": 540, "ball": "heavy"}]` (pixels;
  `ball` is optional)
- Debug mode: press U to reset the unlocked balls

### Procedural Level Generation
- The game features a procedural level generator that creates unique levels each time
- Generated levels include:
  - Dirt terrain as the main landscape
  - Stone structures for variety and challenge
  - Winding tunnels for the ball to navigate through
  - Occasional water ponds that add fluid dynamics
  - Strategic sand traps that can slow down the ball
- Press 'G' at any time to generate a new procedural level

## Performance Optimizations

The game includes several optimizations to handle large numbers of sand cells efficiently:

### Dirty-Rect Chunks (inspired by Noita)
- The level is divided into 32x32-cell chunks
- Every cell change wakes its 3x3 neighbourhood; each chunk keeps the rectangle
  that needs simulating next frame
- Only cells inside these rectangles are updated, each at most once per frame;
  chunks where nothing moved sleep and cost nothing
- Cost depends on how much is moving, not on the level size or on the distance
  from the ball, so material falls anywhere in the level

### Physics Bodies
- Like Noita, collision only exists where something can touch it: a cell gets a
  static Box2D body only on a surface or within 12 cells of the ball
  - stone, dirt and ice: next to any cell that is not stone/dirt/ice
  - sand and water: next to empty space (sand also next to water)
  - interior terrain has no bodies (~10 900 -> ~3 300 bodies on a typical level)
- Bodies are re-checked only where cells changed or the ball moved; stone/dirt/ice
  only where a solid cell appeared or vanished
- Released bodies are reused (moved) instead of destroyed and recreated
- Terrain bodies are built when a level is loaded, before the ball and other
  objects exist: Box2D's fixture order in a contact decides whether the square
  ball catches on seams between cell boxes, so this keeps the ball rolling as before

### Tests
- `love . --test` runs all tests, `love . --test --only terrain` one suite
- `tests/terrain_physics_test.lua` pins ball/terrain behaviour (resting height,
  roll distance per material, craters, ice, bullet/sticky ball) and replays fixed
  golden shots on `levels/level1.json`; after an intentional gameplay change
  regenerate them with `love . --test --update-golden`

### Rendering
- Stone, dirt and ice are drawn once into a static canvas; changed cells
  (craters) are repainted individually

### Debug Visualization
- Toggle debug mode (D key) to see performance metrics:
  - FPS counter
  - Cell counts by type
  - Active chunk count; press A to show the dirty rects being simulated
  - Ball physics information

## Tests and Benchmark

- `love . --test` runs the cell behaviour tests (sand/water/dirt movement,
  mass conservation, sleeping and waking, physics bodies, static canvas).
  Each run uses a random seed; reproduce a failure with `love . --test --seed N`.
- `love . --bench [--seed N] [--debug]` plays a fixed scenario (idle level,
  sand and water poured over the whole level, hard shots) with a fixed timestep
  and prints frame-time statistics.

## Code Structure

The game is organized into multiple modules:
- **ball.lua**: Square ball implementation
- **cell.lua**: Base cell implementation
- **level.lua**: Level management and interface to level generator
- **input.lua**: Mouse and keyboard handling
- **main.lua**: Game initialization and main loop
- **src/level_generator.lua**: Procedural level generation and test levels
- **src/cell_types.lua**: Definition of all cell types and their properties
- **src/dirt.lua**: Dirt cell behavior and utilities
- **src/sand.lua**: Sand cell behavior and utilities
- **src/stone.lua**: Stone cell behavior and utilities
- **src/water.lua**: Water cell behavior and utilities
- **src/collision.lua**: Physics collision handling
- **src/effects.lua**: Visual effects for cells
- **src/renderer.lua**: Level and cell rendering
- **src/updater.lua**: Cell update logic and optimization
- **src/debug.lua**: Debug visualization and tools
