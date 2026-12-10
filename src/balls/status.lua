-- src/balls/status.lua - The ball's state and the rules that change it
-- (docs/BALL_MATERIALS.md §3, §5). Only properties are read - the ball's
-- material (src/balls/materials.lua) and its coatings - never names.
--
-- State on the ball:
--   heat      0 cold .. 1 burning / melting .. 2 red hot
--   wet       seconds it stays wet (src/balls/ball_base.lua: in water, and a while after)
--   fuel      seconds of burning left (flammable materials); 0: burnt up
--   fuse      seconds until an explosive charge goes off (lit by heat)
--   inLava    in lava (a heat-proof ball sinks or floats there; it can be shot out, weakly)
--
-- What lasts how long (§3): heat cools off by itself, wet dries; fuel,
-- and later size, soaked water, picked-up snow, are the ball's for the
-- level: they come back when it starts a level and when it is lost (burnt up).

local CellTypes = require("src.cell_types")
local Materials = require("src.balls.materials")

local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Status = {}

Status.COOL_RATE = 0.5        -- heat lost per second, nothing heating it
Status.FIRE_HEAT = 1          -- touching fire / burning gas
Status.LAVA_HEAT = 2
Status.FUSE_TIME = 1.5        -- s from lit to bang
Status.CHILL_SHOW = 1.5       -- s the frost stays on show after it's off the cold
Status.CRACK_AT = 0.45        -- a brittle ball hit harder than this part of what breaks it cracks (shown)
Status.QUENCH_RATE = 0.5     -- heat a hot ball loses a second in water (fiery 2: it boils ~2 s)
Status.BOIL_PER_FRAME = 1    -- water cells it boils away a frame meanwhile
Status.STEAM_LIFT_BELOW = 0.7 -- density: lighter balls ride rising steam
Status.STEAM_DENSITY = 1.5    -- how hard steam lifts, in the liquids' units (wood rises in it: rising steam is broken, a ball only ever sits in about half of it)
Status.BOB_DAMPING = 4       -- per s: how fast the liquid calms a floating ball's bobbing
Status.LAVA_DRAG = 0.05       -- (water: the body's getWaterDragCoefficient)
Status.LAVA_SHOT = 0.55       -- a shot out of lava has this much of its power
Status.MIN_SCALE = 0.45       -- melted / crumbled smaller than this: it's gone
Status.MELT_RATE = { 0.18, 0.7 } -- size lost per s at heat 1 (fire) and 2 (lava)
Status.CRUMBLE = 0.12         -- size a hard hit knocks off pumice
Status.EMBER_HEAT = 1.5       -- a lit coal ball (smoulders): hot enough to light what it touches
Status.BAKE_TIME = 1          -- s at heat 1 (fire; lava twice as fast) to bake clay
Status.THAW_CHANCE = 0.3      -- per frame: salt melts a cell of the snow / ice it touches
Status.SALT_CELL = 0.03       -- size a dissolving salt ball loses for each cell of salt it leaves
-- what takes a brittle ball's landing softly
Status.SOFT = { sand = true, snow = true, water = true, mud = true, win_hole = true }

-- How much of the ball is in water and in lava (0..1): 9 points over its square
local OFFS = { -0.35, 0, 0.35 }
function Status.liquids(ball, level)
    if not (level and ball.body) then return 0, 0 end
    local x, y = ball.body:getPosition()
    local s = ball.size or 20
    local w, l, st = 0, 0, 0
    local steam = require("src.fire").steamCells
    for _, oy in ipairs(OFFS) do
        local gy = math.floor((y + oy * s) / CS)
        local row = level.cells[gy]
        if row then
            for _, ox in ipairs(OFFS) do
                local gx = math.floor((x + ox * s) / CS)
                local c = row[gx]
                local t = c and c.type
                if t == T.WATER or t == T.SPRAY_WATER then w = w + 1 elseif t == T.LAVA then l = l + 1
                elseif t == T.SMOKE and steam and steam[require("src.fire").key(gx, gy)] then st = st + 1 end
            end
        end
    end
    return w / 9, l / 9, st / 9
end

-- Ball:update: buoyancy from the material's density (a ball lighter than
-- the liquid floats, heavier sinks - slower the closer it is), lava's drag
function Status.liquidForces(ball, level)
    local fw, fl, fs = Status.liquids(ball, level)
    ball.waterFraction, ball.inLava = fw, fl > 0
    -- rising steam lifts a light ball (lighter than STEAM_LIFT_BELOW: wood),
    -- as much as there is steam round it (a steam chimney)
    local mat = Materials.of(ball)
    local density = Materials.density(ball)
    if fs > 0 and density < Status.STEAM_LIFT_BELOW then
        local body = ball.body
        local _, gy = body:getWorld():getGravity()
        local weight = body:getMass() * gy * body:getGravityScale()
        body:applyForce(0, -weight * fs * Status.STEAM_DENSITY / density)
    end
    if fw > 0 and density < Materials.WATER_DENSITY then ball.floatedThisLevel = true end
    if fw == 0 and fl == 0 then return end
    local body = ball.body
    -- (the water coating swims up out of water by itself - not out of lava)
    if Materials.coating(ball, "swims") then fw = 0 end
    if fw > 0 or fl > 0 then
        local _, gy = body:getWorld():getGravity()
        local weight = body:getMass() * gy * body:getGravityScale()
        local d = density
        local lift = weight * (fw * Materials.WATER_DENSITY + fl * Materials.LAVA_DENSITY) / d
        -- (and the water damps its bobbing: a floating ball settles)
        local _, vy = body:getLinearVelocity()
        body:applyForce(0, -lift - vy * body:getMass() * Status.BOB_DAMPING * (fw + fl))
    end
    if fl > 0 then
        local vx, vy = body:getLinearVelocity()
        local sp = math.sqrt(vx * vx + vy * vy)
        if sp > 1 then body:applyForce(-vx * sp * Status.LAVA_DRAG * fl, -vy * sp * Status.LAVA_DRAG * fl) end
    end
end

local function touching(level, ball, types)
    local x, y = ball.body:getPosition()
    local r = (ball.size or 20) / 2 + 2
    for gy = math.floor((y - r) / CS), math.floor((y + r) / CS) do
        local row = level.cells[gy]
        if row then
            for gx = math.floor((x - r) / CS), math.floor((x + r) / CS) do
                local c = row[gx]
                if c and types[c.type] then return true end
            end
        end
    end
    return false
end
local FIRE = { [T.FIRE] = true }
local COLD = { [T.ICE] = true, [T.SNOW] = true }

-- A lost ball (burnt up; later shattered, melted): lost for the rest of
-- the level - its slot greys out and the next ball comes into play at the
-- last spot. The shot it was lost on counts, nothing more. Outside a run
-- (no slots) it just comes back whole at the last spot.
function Status.lose(ball, why)
    local Game = require("src.game")
    Status.restore(ball)
    require("src.events").emit("ball_lost", why)
    if Game.ball ~= ball then return end
    local spot = Game.lie or Game.tee
    -- (not back into lava: lava may have flowed over the lie since)
    if spot and Game.tee and Game.level then
        local CS0 = require("src.cell_types").SIZE
        local gx, gy = math.floor(spot.x / CS0), math.floor(spot.y / CS0)
        for dy = -1, 1 do for dx = -1, 1 do
            if Game.level:getCellType(gx + dx, gy + dy) == T.LAVA then spot = Game.tee end
        end end
    end
    local Loadout = require("src.loadout")
    local inRun = Game.session and Game.session.slots
    if inRun then Loadout.loseSlot(Game, why) end
    if spot and Game.ball then require("src.spot").place(Game, Game.ball, spot.x, spot.y) end
    require("src.discoveries").toast(why .. (inRun and "  lost for this level" or "  back to the last spot"))
end

-- An explosion at (x, y), radius r px (Level:processBlasts): its heat reaches
-- the ball within 2 r - red hot close, warm at the edge (+2 .. +1). A wet
-- ball doesn't take it.
Status.BLAST_REACH = 2
function Status.blastHeat(ball, x, y, r)
    if not (ball and ball.body) or (ball.wet or 0) > 0 then return end
    if (ball.waterFraction or 0) > 0 then return end
    local bx, by = ball.body:getPosition()
    local d = math.sqrt((bx - x) ^ 2 + (by - y) ^ 2)
    local reach = r * Status.BLAST_REACH
    if d >= reach then return end
    local h = 1 + (1 - d / reach)
    if Materials.coating(ball, "coldSource") then return end
    ball.heat = math.max(ball.heat or 0, h)
    ball.blastWarm = 0.3 -- (s: the heat isn't cooled off before the next update reads it)
end

-- The ball at `s` times its size (melting, crumbling): a new square fixture
function Status.setScale(ball, s)
    if not ball.body or ball.body:isDestroyed() then return end
    if math.abs((ball.matScale or 1) - s) < 0.001 then return end
    ball.matScale = s
    for _, f in ipairs(ball.body:getFixtures()) do
        if f:getUserData() == "ball" then f:destroy() end
    end
    ball.size = 20 * s
    ball.shape = love.physics.newRectangleShape(ball.size, ball.size)
    ball.fixture = love.physics.newFixture(ball.body, ball.shape, 1)
    ball.fixture:setUserData("ball")
    Materials.apply(ball)
end

-- Collision.beginContact: how hard the ball hit what (outside the physics
-- step it may shatter / crumble: Status.update)
function Status.noteHit(ball, impact, otherData)
    local m = Materials.of(ball)
    if m.absorbs and (ball.soaked or 0) > 0 then ball.squirtHit = math.max(ball.squirtHit or 0, impact) end
    if not (m.brittle or m.crumbles) then return end
    if type(otherData) == "string" and Status.SOFT[otherData] then return end
    if (ball.waterFraction or 0) > 0 or ball.inWater then return end -- (the water cushions the hit)
    ball.hardHit = math.max(ball.hardHit or 0, impact)
    -- (a hit that doesn't break it cracks it: shown, one crack more each time)
    if m.brittle and impact > m.brittle * Status.CRACK_AT and impact <= m.brittle then
        ball.cracks = math.min(3, (ball.cracks or 0) + 1)
    end
end

-- Shards / crumbs flying off the ball (visual, in the empty cells round it)
local function chips(level, ball, t, n)
    local x, y = ball.body:getPosition()
    local gx, gy = math.floor(x / CS), math.floor(y / CS)
    local list = require("src.collision").sandToConvert
    for _ = 1, n do
        local cx, cy = gx + math.random(-1, 1), gy + math.random(-1, 1)
        if level:getCellType(cx, cy) == T.EMPTY then
            list[#list + 1] = { x = cx, y = cy, originalType = t, shouldConvert = true,
                                vx = math.random(-160, 160), vy = -math.random(60, 220) }
        end
    end
end

-- The sponge (a material that absorbs): soaked = water cells it holds
Status.SOAK_PER_FRAME = 2     -- cells it drinks a frame
Status.SQUIRT_AT = 300        -- px/s: a hit harder than this squirts water out
Status.SQUIRT_PART = 0.4      -- ... this part of what it holds
local WATERY = { [T.WATER] = true, [T.SPRAY_WATER] = true }
function Status.soak(ball, level, mat, heat)
    local soaked = ball.soaked or 0
    local before = soaked
    local x, y = ball.body:getPosition()
    local gx, gy = math.floor(x / CS), math.floor(y / CS)
    local r = math.ceil((ball.size or 20) / 2 / CS)
    -- drink (not the drops it has just squirted out)
    if ball.squirtWait then
        ball.squirtWait = ball.squirtWait - 1
        if ball.squirtWait <= 0 then ball.squirtWait = nil end
    elseif soaked < mat.absorbs then
        local n = 0
        for dy = -r, r do
            for dx = -r, r do
                if n < Status.SOAK_PER_FRAME and soaked < mat.absorbs and WATERY[level:getCellType(gx + dx, gy + dy)] then
                    level:setCellType(gx + dx, gy + dy, T.EMPTY)
                    soaked, n = soaked + 1, n + 1
                end
            end
        end
        if soaked >= mat.absorbs and before < mat.absorbs then require("src.events").emit("sponge_full") end
    end
    -- squirt: a hard hit wrings some out (sprayed round it)
    local hit = ball.squirtHit
    ball.squirtHit = nil
    if hit and hit > Status.SQUIRT_AT and soaked > 0 then
        local out = math.max(1, math.floor(soaked * Status.SQUIRT_PART))
        for _ = 1, out do
            local cx, cy = gx + math.random(-r - 1, r + 1), gy + math.random(-r - 1, 0)
            if level:getCellType(cx, cy) == T.EMPTY then level:setCellType(cx, cy, T.SPRAY_WATER) end
        end
        soaked = soaked - out
        ball.squirtWait = 30 -- frames (it doesn't drink back the drops it just squirted)
    end
    -- boiled off
    if heat >= 1 and soaked > 0 then
        soaked = soaked - 1
        require("src.fire").createSteam(level, gx, gy - r - 1 >= 0 and gy - r - 1 or gy)
    end
    if soaked ~= (ball.soaked or 0) then
        ball.soaked = soaked
        -- (heavier / lighter - and it swells with the water it holds)
        if mat.swells then
            Status.setScale(ball, 1 + (mat.swells - 1) * math.min(1, soaked / mat.absorbs))
        end
        Materials.apply(ball)
    end
end

-- Salt: the snow and ice it touches melt (to water)
local function thaw(level, ball)
    if math.random() >= Status.THAW_CHANCE then return end
    local x, y = ball.body:getPosition()
    local r = (ball.size or 20) / 2 + 2
    for gy = math.floor((y - r) / CS), math.floor((y + r) / CS) do
        for gx = math.floor((x - r) / CS), math.floor((x + r) / CS) do
            if COLD[level:getCellType(gx, gy)] then
                level:setCellType(gx, gy, T.WATER)
                return true
            end
        end
    end
end

-- Salt under water dissolves: it shrinks, the salt it loses settles as rock
-- salt in the water round it. Returns true if it is gone (lost).
local function dissolve(ball, level, mat, dt)
    local loss = mat.dissolves * math.min(1, ball.waterFraction or 0) * dt
    ball.saltAcc = (ball.saltAcc or 0) + loss
    if ball.saltAcc >= Status.SALT_CELL then
        ball.saltAcc = ball.saltAcc - Status.SALT_CELL
        local x, y = ball.body:getPosition()
        local r = math.ceil((ball.size or 20) / 2 / CS)
        local gx, gy = math.floor(x / CS), math.floor(y / CS)
        for _ = 1, 6 do
            local cx, cy = gx + math.random(-r - 1, r + 1), gy + math.random(0, r + 1)
            if WATERY[level:getCellType(cx, cy)] then level:setCellType(cx, cy, T.SALT); break end
        end
    end
    -- (its size kept apart: a frame's loss is below what setScale takes up)
    local s = (ball.saltLeft or ball.matScale or 1) - loss
    ball.saltLeft = s
    if s < Status.MIN_SCALE then Status.lose(ball, "DISSOLVED!"); return true end
    Status.setScale(ball, s)
end

-- Rolling resistance (the material's roll): on the ground - touching
-- something solid, not in water or lava - the ball slows by roll x gravity
-- and its spin dies down. (Friction only brakes a ball that slides.)
Status.SPIN_DAMP = 8 -- per s, x roll
local function onGround(body)
    for _, c in ipairs(body:getContacts()) do
        if c:isTouching() and c:isEnabled() then
            local f1, f2 = c:getFixtures()
            if not f1:isSensor() and not f2:isSensor() then return true end
        end
    end
    return false
end
function Status.rollResist(ball, roll, dt)
    if roll <= 0 or (ball.waterFraction or 0) > 0 or ball.inLava then return end
    local body = ball.body
    if not onGround(body) then return end
    local vx, vy = body:getLinearVelocity()
    local sp = math.sqrt(vx * vx + vy * vy)
    if sp > 0.01 then
        local _, g = body:getWorld():getGravity()
        local k = math.max(0, 1 - roll * g * body:getGravityScale() * dt / sp)
        body:setLinearVelocity(vx * k, vy * k)
    end
    body:setAngularVelocity(body:getAngularVelocity() * math.max(0, 1 - roll * Status.SPIN_DAMP * dt))
end

-- Whole again (a new level, a lost ball)
function Status.restore(ball)
    ball.baked, ball.bake, ball.ember, ball.saltAcc, ball.saltLeft = nil, nil, nil, nil, nil
    ball.heat, ball.fuse, ball.burning, ball.coatingLit = 0, nil, false, false
    ball.chill, ball.cracks, ball.deposit, ball.depositDirty = nil, nil, nil, true
    ball.fuel = Materials.of(ball).flammable
    ball.soaked = nil
    ball.hardHit = nil
    Status.setScale(ball, 1)
    Materials.apply(ball) -- (clay baked into ceramic: clay again)
end

-- Every frame (Ball:updateStatus)
function Status.update(ball, dt, level)
    if not (ball.body and level) or ball.hasWon or ball.voided then return end
    local mat = Materials.of(ball)
    if ball.fuel == nil and mat.flammable then ball.fuel = mat.flammable end
    local heat = ball.heat or 0

    -- what heats it, what cools it
    local cold = Materials.coating(ball, "coldSource")
    -- (a coating's heat is lit by the shot and glows until the ball is reset
    -- - a new level, lost: a fiery ball of resin burns up after its shot,
    -- not over and over again at the tee before anyone shot it)
    local source = ball.coatingLit and Materials.coating(ball, "heatSource") or 0
    if ball.blastWarm then -- (a blast's heat: held a moment)
        source = math.max(source, heat)
        ball.blastWarm = ball.blastWarm - dt
        if ball.blastWarm <= 0 then ball.blastWarm = nil end
    end
    if ball.inLava then source = math.max(source, Status.LAVA_HEAT) end
    if (ball.wet or 0) <= 0 and touching(level, ball, FIRE) then source = math.max(source, Status.FIRE_HEAT) end
    if ball.burning then source = math.max(source, 1) end
    -- coal (smoulders): lit by heat from outside it glows on - an ember, hot
    -- enough to light what it touches, for mat.smoulders s; water puts it out
    if mat.smoulders then
        if (ball.waterFraction or 0) > 0 and not ball.inLava then
            ball.ember = nil
        elseif source >= 1 then
            if not ball.ember then require("src.events").emit("coal_lit") end
            ball.ember = mat.smoulders
        end
        if ball.ember then
            ball.ember = ball.ember - dt
            if ball.ember <= 0 then ball.ember = nil
            else source = math.max(source, Status.EMBER_HEAT) end
        end
    end
    -- in water: a flame goes out at once, but a hot ball (the fiery coating,
    -- metal out of lava) boils the water round it while it cools - steam
    -- bubbles up - and a fiery coating is out then until the next shot
    local underwater = (ball.waterFraction or 0) > 0 and not ball.inLava
    if underwater then
        -- (a lit coating heats it once as it goes in, then only cools)
        if source > heat and not ball.dunked then heat = source end
        ball.dunked = true
        ball.burning, source = false, 0
        heat = math.max(0, heat - Status.QUENCH_RATE * dt)
        if heat >= 1 then
            require("src.balls.props").heat(ball, level, Status.BOIL_PER_FRAME)
        else
            ball.coatingLit = false
        end
    end
    if cold then source = 0; heat = 0 end
    local onCold = touching(level, ball, COLD)
    if onCold then heat = math.max(0, heat - dt * 3) end
    if source > heat then heat = source else heat = math.max(source, heat - Status.COOL_RATE * dt) end
    ball.heat = heat
    -- cold (only shown: frost on it): on ice or snow, or wet below zero
    if heat <= 0 and (onCold or cold or ((ball.wet or 0) > 0 and (level.temperature or 15) < 0)) then
        ball.chill = Status.CHILL_SHOW
    elseif ball.chill then
        ball.chill = ball.chill - dt
        if ball.chill <= 0 or heat > 0 then ball.chill = nil end
    end

    -- a rough ball stops rolling sooner
    if mat.roll then Status.rollResist(ball, mat.roll, dt) end

    -- a sponge drinks the water round it, a hard hit squirts some out, heat
    -- boils it off
    if mat.absorbs then Status.soak(ball, level, mat, heat) end

    -- a deposit (mud, sand: src/balls/deposit.lua): water washes it off,
    -- fire burns it off, a hard hit shakes it off
    require("src.balls.deposit").update(ball, level, underwater,
        ball.burning or ball.inLava or heat >= 1.5 or touching(level, ball, FIRE))

    -- salt melts the snow and ice it touches; under water it dissolves
    if mat.thaws then thaw(level, ball) end
    if mat.dissolves and underwater and dissolve(ball, level, mat, dt) then return end

    -- clay bakes in the heat (fire, lava) into ceramic, for the level
    if mat.bakes and heat >= 1 and not underwater then
        ball.bake = (ball.bake or 0) + dt * heat
        if ball.bake >= Status.BAKE_TIME then
            ball.baked = true
            Materials.apply(ball)
            mat = Materials.of(ball)
            require("src.events").emit("clay_baked")
        end
    end

    -- a hard hit: a brittle ball shatters, pumice crumbles a bit
    if ball.hardHit then
        local hit = ball.hardHit
        ball.hardHit = nil
        if mat.brittle and hit > mat.brittle then
            chips(level, ball, T.GLASS, 8)
            Status.lose(ball, "SHATTERED!")
            return
        end
        if mat.crumbles and hit > mat.crumbles then
            chips(level, ball, T.STONE, 4)
            local s = (ball.matScale or 1) - Status.CRUMBLE
            if s < Status.MIN_SCALE then Status.lose(ball, "CRUMBLED!"); return end
            Status.setScale(ball, s)
        end
    end

    -- a ball that melts (ice) shrinks while it is hot, dripping water - in
    -- lava fast: it melts there instead of burning (src/lava.lua)
    if mat.melts and heat >= 1 then
        local rate = Status.MELT_RATE[heat >= 1.5 and 2 or 1]
        local s = (ball.matScale or 1) - rate * dt
        ball.dripAcc = (ball.dripAcc or 0) + dt
        if ball.dripAcc > 0.15 then
            ball.dripAcc = 0
            local gx, gy = math.floor(ball.body:getX() / CS), math.floor((ball.body:getY() + ball.size / 2) / CS) + 1
            if level:getCellType(gx, gy) == T.EMPTY then level:setCellType(gx, gy, T.WATER)
            elseif level:getCellType(gx, gy) == T.LAVA then require("src.fire").createSteam(level, gx, gy - 1) end
        end
        if s < Status.MIN_SCALE then Status.lose(ball, "MELTED!"); return end
        Status.setScale(ball, s)
    end

    -- a flammable ball that is hot burns until its fuel is gone
    if mat.flammable and heat >= 1 and (ball.wet or 0) <= 0 then ball.burning = true end
    if ball.burning then
        ball.fuel = (ball.fuel or mat.flammable) - dt
        if ball.fuel <= 0 then
            ball.burning = false
            Status.lose(ball, "BURNT UP!")
            return
        end
    end

    -- hot: it melts snow and ice, fuses sand, lights gas and barrels
    -- (the fiery coating in flight, metal out of lava, a burning ball)
    if (heat >= 1.5 or ball.burning) and not underwater then
        ball.heatAcc = (ball.heatAcc or 0) + dt * 60
        local ticks = math.min(2, math.floor(ball.heatAcc))
        ball.heatAcc = ball.heatAcc - ticks
        for _ = 1, ticks do
            local n = require("src.balls.props").heat(ball, level)
            if ball.burning and (n or 0) > 0 then require("src.events").emit("burning_ball_lit") end
        end
    end

    -- an explosive charge, live until it goes off (again from the next shot):
    -- heat lights its fuse - fire, lava, a blast next to it, the fiery
    -- coating at every shot (a time bomb)
    if Materials.coating(ball, "charge") and ball.explode then
        if not ball.fuse and heat >= 1 and not ball.exploded then
            ball.fuse = Status.FUSE_TIME
            require("src.events").emit("fuse_lit")
        end
        if ball.fuse then
            ball.fuse = ball.fuse - dt
            if ball.exploded then
                ball.fuse = nil
            elseif ball.fuse <= 0 then
                ball.fuse = nil
                ball:explode(level, require("src.collision").sandToConvert)
            end
        end
    end
end

-- Drawn over the ball (Ball:drawStatus): glow when hot, flames when it
-- burns, a spark on a lit fuse
-- What the ball shows round it - one thing at a time, the one that matters
-- most: a lit fuse, flames, heat, frost, wet (nil: nothing)
function Status.shown(ball)
    if ball.fuse then return "fuse" end
    if ball.burning then return "burning" end
    if (ball.heat or 0) >= 0.3 and not (ball.props and ball.props.fiery) then return "hot" end
    if ball.chill then return "chill" end
    if (ball.wet or 0) > 0 or (ball.waterFraction or 0) > 0 then return "wet" end
end

-- Round the ball, in the world (not turning with it): flames, heat
-- shimmer, sparks of a fuse and how much of it is left, drips
local P = 4
local function px(x, y) love.graphics.rectangle("fill", math.floor(x / P) * P, math.floor(y / P) * P, P, P) end
function Status.draw(ball)
    if not ball.body then return end
    require("src.balls.props.tricks").draw(ball) -- (shards, a hop, a gust)
    local x, y = ball.body:getPosition()
    local heat = ball.heat or 0
    local s = (ball.size or 20) / 2 * (ball.matScale or 1)
    local t = love.timer.getTime()
    if heat > 0.05 and not (ball.props and ball.props.fiery) then -- (glowing: on the ball itself)
        love.graphics.setColor(1, 0.35, 0.1, math.min(0.55, heat * 0.3))
        love.graphics.rectangle("fill", x - s, y - s, s * 2, s * 2)
    end
    local what = Status.shown(ball)
    if what == "fuse" then
        -- a fuse burning down: a row of pixels above, shorter each moment,
        -- a spark spitting at its end
        local left = math.max(1, math.ceil((ball.fuse or 0) / Status.FUSE_TIME * 5))
        local x0 = x - 2 * P
        love.graphics.setColor(0.3, 0.22, 0.12, 1)
        for k = 0, left - 1 do px(x0 + k * P, y - s - 8) end
        local blink = math.floor(t * 14) % 2 == 0
        love.graphics.setColor(1, blink and 1 or 0.55, 0.2, 1)
        px(x0 + left * P, y - s - 8)
        for k = 0, 2 do
            local ph = (t * 5 + k * 0.37) % 1
            love.graphics.setColor(1, 0.85, 0.3, 1 - ph)
            px(x0 + left * P + math.sin(k * 2.1 + t * 9) * 8 * ph, y - s - 8 - ph * 12)
        end
    elseif what == "burning" then
        -- flames licking up its top and sides
        for k = 0, 5 do
            local ph = (t * 2.4 + k * 0.17) % 1
            local fx = x - s + (k % 3) * s + (k >= 3 and P / 2 or 0)
            love.graphics.setColor(1, 0.9 - 0.5 * ph, 0.2, 1 - 0.6 * ph)
            px(fx, y - s - ph * 22)
        end
        love.graphics.setColor(1, 0.45, 0.1, 0.8)
        px(x - s - P * (0.5 + 0.5 * math.sin(t * 13)), y - P)
        px(x + s + P * (0.5 + 0.5 * math.sin(t * 11)) - P, y - P)
    elseif what == "hot" then
        -- heat rising off it: faint shimmering pixels
        for k = 0, 2 do
            local ph = (t * 1.3 + k * 0.33) % 1
            love.graphics.setColor(1, 0.6, 0.25, (0.9 - 0.6 * ph) * math.min(1, heat))
            px(x - s + 2 + k * 7 + math.sin(t * 6 + k) * 2, y - s - 2 - ph * 16)
        end
    elseif what == "wet" then
        -- drips falling off it
        local a = math.max(0.4, math.min(1, (ball.wet or 0) / 1.5))
        for k = 0, 2 do
            local phase = (t * 1.6 + k * 0.33) % 1
            love.graphics.setColor(0.3, 0.6, 1, 0.85 * a * (1 - phase))
            px(x - 8 + k * 8, y + s + phase * 14)
        end
    elseif what == "chill" then
        -- a glint of frost now and then (the frost itself is on the ball)
        local ph = (t * 0.9) % 1
        if ph < 0.25 then
            love.graphics.setColor(1, 1, 1, 1 - ph * 4)
            px(x + s - P, y - s - P)
        end
    end
end

-- On the ball, in its own frame (src/balls/looks.lua): frost on its
-- corners and edges, cracks in a brittle ball that took a hard hit, the
-- deposit (mud, sand, snow: src/balls/deposit.lua)
local CRACKS = {
    { { -6, -6 }, { -2, -2 }, { 2, -2 } },
    { { 6, -10 }, { 2, -6 }, { 6, 2 } },
    { { -10, 6 }, { -6, 2 }, { -2, 6 } },
}
function Status.drawOnBall(ball)
    if Status.shown(ball) == "chill" then
        -- rime on the corners and edges, icy blue (seen on a white ball too)
        for k, c in ipairs({ { -10, -10 }, { 6, -10 }, { -10, 6 }, { 6, 6 }, { -2, -10 }, { -10, -2 }, { 6, -2 }, { -2, 6 } }) do
            local v = k % 2 == 0 and 1 or 0.85
            love.graphics.setColor(0.55 * v, 0.85 * v, 1, 1)
            love.graphics.rectangle("fill", c[1], c[2], P, P)
        end
        love.graphics.setColor(0.85, 0.95, 1, 1)
        love.graphics.rectangle("fill", -14, -10, P, P)
        love.graphics.rectangle("fill", 10, 6, P, P)
    end
    if ball.cracks then
        love.graphics.setColor(0.1, 0.12, 0.1, 0.85)
        for i = 1, ball.cracks do
            for _, p in ipairs(CRACKS[i]) do love.graphics.rectangle("fill", p[1], p[2], P / 2, P / 2) end
        end
    end
    require("src.balls.deposit").draw(ball)
end

return Status
