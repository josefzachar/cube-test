-- tests/biomes_menu_test.lua - The menu's Biomes: a tile for every biome, a
-- tap starts a dev run that stays in it (no choice of the next biome)

local tests = {}
local function test(name, fn) table.insert(tests, { name = name, fn = fn }) end
local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

test("Biomes: a tile for each biome, a tap returns it; a run in it builds its levels and offers no other", function()
    local Menu = require("src.menu")
    local Themes = require("levelgen.themes")
    local rects = Menu.biomeRects()
    assertTrue(#rects == #Themes.LIST + 1, "tiles " .. #rects)
    Menu.page = "biomes"
    local r = rects[3]
    local res = Menu.handleMousePressed(r.x + 5, r.y + 5, 1)
    assertTrue(type(res) == "table" and res.action == "biome" and res.biome == r.id, "the tap")
    Menu.active = true
    Menu.page = "biomes"
    assertTrue(Menu.handleMousePressed(1, 1, 1) == true and Menu.page == nil, "a tap elsewhere: back")
    local Run = require("levelgen.run")
    for _, rr in ipairs(rects) do
        local run = Run.new(5, { mode = "dev", biome = rr.id, hole = 2 })
        for _, i in ipairs({ 2, 7, 13 }) do assertTrue(run:themeFor(i) == rr.id, rr.id .. " at " .. i) end
        run:offerBiomes()
        assertTrue(run.biomeChoice == nil, "a choice offered")
        local ok, data = pcall(function() return run:buildHole() end)
        assertTrue(ok and data, rr.id .. ": " .. tostring(data))
    end
end)

return tests
