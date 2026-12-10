-- src/balls/stats.lua - A ball's or an upgrade's numbers, as name / value
-- rows (the shop's hold / hover table, the lab). Read from the constants the
-- game uses, so they stay true: src/balls/materials.lua for a body,
-- src/balls/props.lua, props/*.lua, src/coins.lua for an upgrade.
--
--   Stats.body(body)   -> { { "WEIGHT", "x6.9" }, ... }
--   Stats.prop(id, n)  -> rows for n copies (default 1)

local Stats = {}

local CS = require("src.cell_types").SIZE

local function pct(x) return string.format("%d%%", math.floor(x * 100 + 0.5)) end
local function cells(px) return string.format("%d cells", math.floor(px / CS + 0.5)) end
local function num(x) return (x == math.floor(x)) and tostring(x) or string.format("%.1f", x) end

-- A ball body (Loadout.BODIES id)
function Stats.body(body)
    local Materials = require("src.balls.materials")
    local m = Materials.forBody(body)
    local base = Materials.forBody("standard")
    local rows = {}
    local function row(k, v) rows[#rows + 1] = { k, v } end
    row("WEIGHT", "x" .. num(math.floor(m.density / base.density * 10 + 0.5) / 10))
    row("BOUNCE", pct(m.bounce or 0))
    row("GRIP", num(m.friction or 0))
    row("ROLLS", (m.roll or 0) == 0 and "freely" or ("slows " .. pct(m.roll)))
    row("WATER", m.absorbs and ("floats, sinks full") or (m.density < Materials.WATER_DENSITY and "floats" or "sinks"))
    if m.heatProof then row("LAVA", m.density < Materials.LAVA_DENSITY and "floats" or "sinks")
    elseif m.melts then row("HEAT", "melts")
    elseif m.flammable then row("FIRE", "burns " .. m.flammable .. " s")
    elseif m.bakes then row("FIRE", "bakes hard")
    elseif m.smoulders then row("FIRE", "glows " .. m.smoulders .. " s")
    else row("LAVA", "burns") end
    if m.absorbs then row("DRINKS", m.absorbs .. " cells") end
    if m.brittle then row("SHATTERS", "over " .. m.brittle .. " px/s") end
    if m.dissolves then row("DISSOLVES", pct(m.dissolves) .. " /s") end
    if m.collects then row("PICKS UP", "sand, snow") end
    if m.thaws then row("THAWS", "snow, ice") end
    if m.magnetic then row("MAGNETIC", "yes") end
    if m.soft then row("DRY", "breaks nothing") end
    local Wand = require("src.balls.wand") -- (the wands variant)
    if Wand.on() then
        local w = Wand.stats(body)
        row("SLOTS", tostring(w.slots))
        local line = Wand.line(body)
        for part in line:gmatch("[^·]+") do
            local k, v = part:match("^%s*(%a+): (.-)%s*$")
            if k then row(string.upper(k), v) end
        end
    end
    return rows
end

-- An upgrade, n copies on the ball
local PROP = {
    ice = function() local Ice = require("src.balls.props.ice"); return { { "SLIDES", "yes" }, { "FREEZES", Ice.FREEZE_RADIUS .. " cells" } } end,
    water = function() return { { "TRAIL", "water" }, { "IN WATER", "swims up" } } end,
    explosive = function(n) return { { "BLAST", math.floor(12 * 1.35 ^ (n - 1) + 0.5) .. " cells" }, { "PER SHOT", "1" } } end,
    spray = function(n) return { { "TRAIL", "what it last touched" }, { "AMOUNT", "x" .. n } } end,
    bouncy = function(n) return { { "BOUNCE", pct(0.4 + 0.6 * (1 - 0.25 ^ n)) } } end,
    sand_trail = function(n) return { { "GRAINS", math.floor(n / 0.04 + 0.5) .. " /s" } } end,
    blast_impact = function(n) return { { "BLAST", num(math.floor(4 * 1.35 ^ (n - 1) * 10 + 0.5) / 10) .. " cells" } } end,
    digger = function(n)
        local P = require("src.balls.props")
        return { { "DRILLS", P.DRILL_PER_FRAME * n .. " cells/frame" }, { "FROM", P.DRILL_SPEED .. " px/s" } }
    end,
    jump = function(n) local J = require("src.balls.props.jump"); return { { "KICKS", J.PER_SHOT * n .. " a shot" }, { "KICK", tostring(J.KICK) } } end,
    floaty = function() return { { "GRAVITY", "35%" }, { "DRAG", "0.35" } } end,
    acid = function(n) return { { "EATS", "x" .. n } } end,
    lava_trail = function(n) return { { "LAVA", math.floor(n / 0.06 + 0.5) .. " /s" }, { "LAVA PROOF", "yes" } } end,
    magnet = function(n) return { { "RANGE", cells(require("src.coins").MAGNET_RANGE * (1 + 0.6 * (n - 1))) } } end,
    ghost = function(n) return { { "WALL", "up to " .. (require("src.balls.props").GHOST_THICK + 3 * (n - 1)) .. " cells" }, { "PER SHOT", "1" } } end,
    seeker = function(n)
        local P = require("src.balls.props")
        return { { "RANGE", cells(P.SEEK_RANGE) }, { "PULL", tostring(math.floor(P.SEEK_ACCEL * 1.5 ^ (n - 1) + 0.5)) } }
    end,
    grip = function(n) return { { "SPEED KEPT", pct(0.2 / n) } } end,
    fiery = function(n) return { { "REACH", num(0.8 * n) .. " cells" }, { "HEAT", "x" .. n } } end,
    greedy = function() return { { "COINS", "x2" }, { "GOLD", "x2" } } end,
    freezer = function(n) return { { "FREEZES", require("src.balls.props").FREEZE_RADIUS + 2 * (n - 1) .. " cells" } } end,
    charge = function(n) return { { "BLAST", num(math.floor(4 * 1.35 ^ (n - 1) * 10 + 0.5) / 10) .. " cells" } } end,
    anchor = function() return { { "HOLDS", "till the shot" } } end,
    tip = function() return { { "BORES", "x" .. require("src.balls.props.tip").ENERGY } } end,
    recall = function(n) return { { "TAPS", n .. " a shot" }, { "SPEED", require("src.balls.props.tricks").RECALL_SPEED .. " px/s" } } end,
    hop = function(n) return { { "TAPS", n .. " a shot" }, { "JUMP", require("src.balls.props.tricks").HOP_CELLS .. " cells" } } end,
    gravity = function(n) return { { "TAPS", n .. " a shot" }, { "FLIP", num(require("src.balls.props.tricks").FLIP_TIME) .. " s" } } end,
    split = function(n)
        local T = require("src.balls.props.tricks")
        return { { "SHARDS", tostring(2 * n) }, { "LAST", T.SHARD_TIME .. " s" }, { "THEY KEEP", (function() local c = 0; for _ in pairs(T.SHARD_PROPS or {}) do c = c + 1 end; return c end)() .. " kinds of upgrade" } }
    end,
    heavy_hit = function() local T = require("src.balls.props.tricks"); return { { "WEIGHT", "x" .. T.HEAVY_WEIGHT }, { "FOR", num(T.HEAVY_TIME) .. " s" } } end,
    powder_trail = function() return { { "TRAIL", "gunpowder" }, { "LIT BY", "next shot" } } end,
    wind = function(n) local T = require("src.balls.props.tricks"); return { { "TAPS", n .. " a shot" }, { "RADIUS", T.WIND_RADIUS + 4 * (n - 1) .. " cells" } } end,
    lucky = function(n) return { { "CHANCE", pct(math.min(1, require("src.balls.props.tricks").LUCKY_CHANCE * n)) } } end,
    aim = function() return { { "SHOWS", num(require("src.balls.props.tricks").AIM_TIME) .. " s" } } end,
    bomber = function(n) local T = require("src.balls.props.tricks"); return { { "BOMBS", tostring(1 + n) }, { "BLAST", T.BOMB_BLAST .. " cells" }, { "EVERY", num(T.BOMB_EVERY) .. " s" } } end,
}

function Stats.prop(id, n)
    n = math.max(1, n or 1)
    local f = PROP[id]
    local rows = f and f(n) or {}
    local def = require("src.balls.props").byId[id]
    if def and def.stacks and n > 1 then table.insert(rows, 1, { "COPIES", "x" .. n }) end
    return rows
end

return Stats
