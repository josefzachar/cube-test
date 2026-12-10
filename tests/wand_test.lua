-- tests/wand_test.lua - The wand variant (src/balls/wand.lua): off, the balls
-- are as they were; on, the material decides the slots, makes some upgrades
-- stronger and gives some for free

local Arena = require("tests.arena")
local Balls = require("src.balls")
local Props = require("src.balls.props")
local Loadout = require("src.loadout")
local Wand = require("src.balls.wand")

local tests = {}
local function test(name, fn) table.insert(tests, { name = name, fn = fn }) end
local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

local function spec(body, props) return { body = body, props = props or {} } end

test("wand variant off: 2 slots, 4 at most, no material bonus", function()
    Wand.force(false)
    local a = Arena.new(20, 20)
    assertTrue(Loadout.cap(spec("wood")) == Loadout.START_CAP and Loadout.MAX_PROPS == 4, "slots")
    local metal = Balls.createSpec(a.world, 50, 50, spec("heavy", { "bouncy" }))
    assertTrue(Props.count(metal, "bouncy") == 1, "metal amps")
    local glass = Balls.createSpec(a.world, 80, 50, spec("glass"))
    assertTrue(not Props.has(glass, "aim"), "glass has a free aim")
end)

test("wand variant on: slots by material (up to 6), metal makes every upgrade stronger, glass aims for free", function()
    Wand.force(true)
    local ok, err = pcall(function()
        local a = Arena.new(20, 20)
        assertTrue(Loadout.MAX_PROPS == 6, "max " .. Loadout.MAX_PROPS)
        assertTrue(Loadout.cap(spec("standard")) == 3 and Loadout.cap(spec("wood")) == 4
                   and Loadout.cap(spec("heavy")) == 2 and Loadout.cap(spec("sponge")) == 5, "slots")
        local bought = spec("wood"); bought.cap = 5 -- (+1 SLOT bought: it stays)
        assertTrue(Loadout.cap(bought) == 5, "a bought slot")
        local metal = Balls.createSpec(a.world, 50, 50, spec("heavy", { "bouncy", "blast_impact" }))
        assertTrue(Props.count(metal, "bouncy") == 2 and Props.count(metal, "blast_impact") == 2, "metal amps all")
        local basic = Balls.createSpec(a.world, 50, 90, spec("standard", { "bouncy" }))
        assertTrue(Props.count(basic, "bouncy") == 1, "basic amps")
        local coal = Balls.createSpec(a.world, 90, 90, spec("coal", { "blast_impact", "sand_trail" }))
        assertTrue(Props.count(coal, "blast_impact") == 2 and Props.count(coal, "sand_trail") == 1, "coal: hits only")
        assertTrue(Props.has(coal, "fiery"), "coal is fiery")
        local glass = Balls.createSpec(a.world, 80, 50, spec("glass"))
        assertTrue(Props.has(glass, "aim"), "glass aims")
        -- (a free upgrade takes no slot)
        assertTrue(Loadout.cap(spec("glass")) - #spec("glass").props == 2, "glass slots")
    end)
    Wand.force(false)
    assertTrue(Loadout.MAX_PROPS == 4, "back to 4")
    if not ok then error(err, 0) end
end)

return tests
