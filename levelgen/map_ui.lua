-- levelgen/map_ui.lua - The way down (design "I1"): where the run forks
-- into two biomes (Run:offerBiomes - a stretch of Run.HOLES_PER_BIOME
-- levels in the one chosen) it is shown as a map flowing left to right: the
-- way come so far on the left (every level played, in its biome, dimmed),
-- then you, the two branches to the right as lanes - each biome's stretch
-- one stop after another - the next fork still dark.
-- Each stop: its biome, how hard (3 pips, by how deep the level is), what
-- it holds (hidden upgrade chests: the generator's p.hiddenChests; a golden
-- level: coins x2; the shop after every level). A side panel shows the
-- picked stop in a word or two; DESCEND goes. "BEST N" is the deepest level
-- reached (progress.json). Few words: the pictures say it.
--
-- No new rules: the stops show what the run already has.
--
--   MapUI.nodes(run)                 the stops (rows, design units)
--   MapUI.trail(run)                 the levels played before this one
--   MapUI.draw(run, u, w, h, env)
--   MapUI.pressed(run, u, x, y, w, h) -> true

local Kit = require("levelgen.screen_kit")
local Themes = require("levelgen.themes")

local MapUI = {}

local C = {
    bg = Kit.hex("#160c28"), top = Kit.hex("#2a2450"), deep = Kit.hex("#0c0616"), side = Kit.hex("#1b1030"),
    line = Kit.hex("#3a2c52"), text = Kit.hex("#ece6f6"), muted = Kit.hex("#a99cbf"), legend = Kit.hex("#cfc4e2"),
    gold = Kit.hex("#ffd23f"), green = Kit.hex("#7be08a"), dark = Kit.hex("#160c28"), outline = Kit.hex("#150b26"),
}
-- a biome's colours: node fill, its rim, its name
MapUI.BIOME = {
    classic  = { Kit.hex("#2c2c40"), Kit.hex("#6a6a8a"), Kit.hex("#d8d8f0") },
    desert   = { Kit.hex("#4a3410"), Kit.hex("#b08a3a"), Kit.hex("#ffd98a") },
    ice      = { Kit.hex("#1c3242"), Kit.hex("#4a7a9a"), Kit.hex("#a8e0ff") },
    volcanic = { Kit.hex("#501810"), Kit.hex("#a04a2a"), Kit.hex("#ff8a6a") },
    glass    = { Kit.hex("#123a34"), Kit.hex("#3a9a8a"), Kit.hex("#8af0d8") },
    bog      = { Kit.hex("#2c3a22"), Kit.hex("#5d7a45"), Kit.hex("#b8eb61") },
    salt     = { Kit.hex("#3a2a33"), Kit.hex("#7a5a66"), Kit.hex("#f0c8d8") },
    course   = { Kit.hex("#1e3a1e"), Kit.hex("#4a8a4a"), Kit.hex("#9ae89a") },
}
local function biome(t) return MapUI.BIOME[t] or MapUI.BIOME.classic end
local function title(t)
    local s = Themes.TITLE[t] or t or "?"
    return (s:gsub("^THE ", "The "):gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b:lower() end))
end
MapUI.title = title

-- How hard a level is: 1..3, by how deep in the run it is (the rooms get
-- bigger and harder: Run.holeParams p.stage)
function MapUI.difficulty(i)
    if i <= 3 then return 1 elseif i <= 7 then return 2 end
    return 3
end
local DIFF = { { "Easy", Kit.hex("#7be08a") }, { "Medium", Kit.hex("#ffb454") }, { "Hard", Kit.hex("#ff5a4a") } }

-- What level i holds besides the shop after it: "chest" (hidden upgrade
-- chests), "gold" (a golden level: coins x2), else "shop"
function MapUI.reward(run, i, theme)
    local Run = require("levelgen.run")
    local ok, p = pcall(Run.holeParams, run.seed, i, run.mode, theme) -- (as the level will be built: its biome)
    if not ok then return "shop" end
    if p.surprise == "golden" then return "gold" end
    if (p.hiddenChests or 0) > 0 then return "chest", p.hiddenChests end
    return "shop"
end

-- The way come so far: the levels before this one, each in the biome it
-- was played in (the run's scorecard; else its stretch's), left to right
-- on the left, up to you - the last MapUI.TRAIL_MAX of them on a long run
MapUI.TRAIL_MAX = 8 -- (as many as fit left of you, "..." before them)
MapUI.MID_Y, MapUI.TRAIL_STEP, MapUI.YOU_X = 196, 30, 300
function MapUI.trail(run)
    local played = {}
    for _, c in ipairs(run.card or {}) do if c.hole and c.theme then played[c.hole] = c.theme end end
    local list = {}
    local from = math.max(1, run.hole - MapUI.TRAIL_MAX)
    for i = from, run.hole - 1 do
        local theme = played[i]
        if not theme then
            local ok, t = pcall(run.themeFor, run, i)
            theme = ok and t or nil
        end
        list[#list + 1] = { level = i, theme = theme, y = MapUI.MID_Y }
    end
    -- (right-aligned: the last one next to you)
    for j, n in ipairs(list) do n.x = MapUI.YOU_X - 44 - (#list - j) * MapUI.TRAIL_STEP end
    return list, from > 1
end

-- The stops: columns going right from the level just played (rows[1]: you;
-- rows[2]: each branch's first level; then the rest of its stretch; then the
-- next fork, still dark) - each branch a lane of its own
MapUI.LANES = { 132, 260 }
MapUI.COL0, MapUI.COL_STEP = 430, 110
function MapUI.nodes(run)
    local c = run.biomeChoice
    local here = run:themeFor(run.hole)
    local rows = { { { x = MapUI.YOU_X, y = MapUI.MID_Y, theme = here, level = run.hole, you = true } } }
    local per = require("levelgen.run").HOLES_PER_BIOME
    if c then
        for j = 1, per do
            local row = {}
            for k, t in ipairs(c.options) do
                row[k] = { x = MapUI.COL0 + (j - 1) * MapUI.COL_STEP, y = MapUI.LANES[k] or MapUI.LANES[1], theme = t,
                           level = run.hole + j, option = k, stretch = j > 1 }
            end
            rows[#rows + 1] = row
        end
        local fogX = MapUI.COL0 + per * MapUI.COL_STEP
        rows[#rows + 1] = { { x = fogX, y = MapUI.LANES[1], fog = true, level = run.hole + 1 + per },
                            { x = fogX, y = MapUI.LANES[2], fog = true, level = run.hole + 1 + per } }
    end
    for _, row in ipairs(rows) do
        for _, n in ipairs(row) do
            if not n.fog and not n.you then
                n.reward, n.chests = MapUI.reward(run, n.level, n.theme)
            end
            -- (a tap target: the stop and its label over it)
            n.hit = { x = n.x - 40, y = n.y - 52, w = 80, h = 80 }
        end
    end
    return rows
end

-- The level's character (levelgen/run.lua Run.pickFlavour: Flooded Halls,
-- The Furnace...), or nil
function MapUI.flavour(run, i, theme)
    local Run = require("levelgen.run")
    if not Run.pickFlavour then return nil end
    local ok, f = pcall(Run.pickFlavour, run.seed, i, theme) -- (theme: once flavours follow the biome)
    if not (ok and f and f.title) then return nil end
    return (f.title:lower():gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

function MapUI.best()
    local ok, v = pcall(function() return require("src.progress").setting("bestLevel", 0) end)
    return ok and tonumber(v) or 0
end

-- Everything on the map is drawn on a grid of PX design units: the paths
-- are chunky stepped pixels, the stops square plaques, the icons pixel art
local PX = 4
local function snap(v) return math.floor(v / PX + 0.5) * PX end

-- A path from (x1, y1) right to (x2, y2): an S of square pixels; dotted
-- (every other pixel) when it isn't the way picked
local function path(k, x1, y1, x2, y2, solid, col, alpha)
    local seen, n = {}, 0
    local mx = (x1 + x2) / 2
    local steps = math.ceil((math.abs(x2 - x1) + math.abs(y2 - y1)) / 2)
    Kit.setColor(col, alpha)
    for i = 0, steps do
        local t = i / steps
        local a, b, c2, d = (1 - t) ^ 3, 3 * (1 - t) ^ 2 * t, 3 * (1 - t) * t * t, t ^ 3
        local x = snap(a * x1 + b * mx + c2 * mx + d * x2)
        local y = snap(a * y1 + b * y1 + c2 * y2 + d * y2)
        local key = x * 4096 + y
        if not seen[key] then
            seen[key] = true
            n = n + 1
            if solid or n % 2 == 1 then
                love.graphics.rectangle("fill", k:x(x - PX / 2), k:y(y - PX / 2), PX * k.s, PX * k.s)
            end
        end
    end
end

-- The icons, pixel art (rows; drawn PX/2 per pixel)
local ICONS = {
    chest = { rows = { ".llllll.", "lLLLLLLl", "lLLyyLLl", "bbbyybbb", "bbbbbbbb", "bbbbbbbb" },
              pal = { l = Kit.hex("#c08552"), L = Kit.hex("#d89a62"), b = Kit.hex("#a0673a"), y = Kit.hex("#ffd23f") } },
    gold  = { rows = { "...y....", "..yYy.y.", ".yYYyyYy", "yYYdYYyy", "yddddddy" },
              pal = { y = Kit.hex("#ffd23f"), Y = Kit.hex("#ffe680"), d = Kit.hex("#c99a12") } },
    shop  = { rows = { "..yyyy..", ".yYYYYy.", "yYddddYy", "yYdYYdYy", "yYddddYy", ".yYYYYy.", "..yyyy.." },
              pal = { y = Kit.hex("#c99a12"), Y = Kit.hex("#ffd23f"), d = Kit.hex("#a07a10") } },
    fog   = { rows = { ".mmm.", "m...m", "...m.", "..m..", ".....", "..m.." }, pal = { m = Kit.hex("#a99cbf") } },
}
local function icon(k, kind, cx, cy, alpha)
    local ic = ICONS[kind]
    if not ic then return end
    local p = PX / 2 * k.s
    local w, h = #ic.rows[1] * p, #ic.rows * p
    require("src.pixelart").draw(ic.rows, math.floor(k:x(cx) - w / 2), math.floor(k:y(cy) - h / 2), ic.pal, p, nil, alpha)
end
MapUI.icon = icon

-- A stop: a box in its biome's colour (notched corners, src/hud_tile.lua);
-- mark: a strip along its foot (the one picked, where you are)
local function plaque(k, cx, cy, half, fill, mark, alpha)
    local x, y, s = snap(cx - half), snap(cy - half), snap(half * 2)
    k:box(x, y, s, s, fill, alpha)
    if mark then k:foot(x, y, s, s, mark, PX, alpha) end
end

local function pips(k, n, x, y, alpha)
    local col = DIFF[n][2]
    for i = 1, 3 do k:rect(x + (i - 1) * 10, y, 8, 8, i <= n and col or C.line, 0, nil, alpha) end
end

local REWARD_TEXT = { shop = "shop", chest = "chest", gold = "coins x2" }

function MapUI.layout()
    return { descend = { x = 874 - 18 - 170, y = 334, w = 170, h = 52 }, back = { x = 562, y = 338, w = 104, h = 44 } }
end

-- A faint rock texture (pixels a shade lighter, the same every frame)
local function rock(k, x0, y0, w, h)
    Kit.setColor(Kit.hex("#1e1434"))
    for gy = y0, y0 + h - PX, PX * 2 do
        for gx = x0, x0 + w - PX, PX * 2 do
            local v = math.sin(gx * 12.9898 + gy * 78.233) * 43758.5453
            if v - math.floor(v) < 0.07 then love.graphics.rectangle("fill", k:x(gx), k:y(gy), PX * 2 * k.s, PX * k.s) end
        end
    end
end

function MapUI.draw(run, u, w, h, env)
    env = env or {}
    local k = Kit.new(w, h)
    local L = MapUI.layout()
    local mx, my = k:toDesign(env.hotX, env.hotY)
    love.graphics.setColor(C.bg)
    love.graphics.rectangle("fill", 0, 0, w, h)
    rock(k, 0, 0, 874, 320)
    local rows = MapUI.nodes(run)
    local c = run.biomeChoice
    local chosen = c and c.chosen or 1
    local best = math.max(MapUI.best(), run.hole)
    k:text("BEST " .. best, 18, 14, 9, C.gold, nil, nil, 0.75)
    -- the levels along the top, over their column
    local seenCol = {}
    for _, row in ipairs(rows) do
        local n = row[1]
        if not seenCol[n.x] then seenCol[n.x] = true; k:text(tostring(n.level), n.x - 20, 70, 10, C.muted, "center", 40, 0.6) end
    end
    -- the way come so far: dimmed stops on the left (the biome's colour), a
    -- solid line to you
    local trail, cut = MapUI.trail(run)
    local DIM = 0.45
    local you = rows[1][1]
    if cut and trail[1] then k:text("...", trail[1].x - 32, MapUI.MID_Y - 6, 10, C.muted, nil, nil, DIM) end
    for i, n in ipairs(trail) do
        local nx = trail[i + 1] or you
        for x = n.x + 10, nx.x - (nx == you and 22 or 10), PX do k:rect(x, n.y - PX / 2, PX, PX, C.gold, 0, nil, DIM) end
    end
    for _, n in ipairs(trail) do
        local col = biome(n.theme)
        plaque(k, n.x, n.y, 10, col[1], nil, DIM)
        k:text(tostring(n.level), n.x - 10, n.y - 4, 8, C.text, "center", 20, DIM + 0.2)
    end
    -- the paths: you to each branch, along each lane, on to the next fork
    for r = 1, #rows - 1 do
        for _, a in ipairs(rows[r]) do
            for _, b in ipairs(rows[r + 1]) do
                if a.you or (a.option and (b.option == a.option or (b.fog and b.y == a.y))) then
                    local on = (a.you or a.option == chosen) and (b.option == chosen or (b.fog and a.option == chosen))
                    path(k, a.x + 22, a.y, b.x - 22, b.y, on, on and C.gold or C.muted, on and 1 or (b.fog and 0.25 or 0.45))
                end
            end
        end
    end
    -- the stops
    for _, row in ipairs(rows) do
        for _, n in ipairs(row) do
            local col = biome(n.theme)
            if n.fog then
                plaque(k, n.x, n.y, 14, Kit.hex("#1a1230"), nil, 0.6)
                icon(k, "fog", n.x, n.y, 0.6)
            elseif n.you then
                plaque(k, n.x, n.y, 20, C.bg, C.gold)
                local spec = run.slots and run.slots[1]
                if spec then require("src.balls.icon").draw(spec, k:x(n.x), k:y(n.y), 0.8 * k.s) end
            else
                local sel = n.option == chosen
                local a = (n.stretch and 0.6 or 1) * (sel and 1 or 0.75)
                local half = (sel and not n.stretch) and 20 or 16
                plaque(k, n.x, n.y, half, col[1], (sel and not n.stretch) and C.gold or nil, a)
                icon(k, n.reward, n.x, n.y, a)
                if not n.stretch then -- (the biome's name over its lane's first stop)
                    k:text(title(n.theme), n.x - 70, n.y - half - 20, 11, sel and col[3] or C.text, "center", 140, a)
                end
            end
        end
    end
    -- the strip at the foot: the picked branch in a word or two
    k:rect(0, 320, 874, 82, C.side)
    if c then
        local t = c.options[chosen]
        local col = biome(t)
        local lvl = run.hole + 1
        plaque(k, 34, 360, 12, col[1])
        icon(k, MapUI.reward(run, lvl, t), 34, 360)
        k:text(title(t), 56, 340, 15, col[3])
        local d = DIFF[MapUI.difficulty(lvl)]
        pips(k, MapUI.difficulty(lvl), 56, 366, 1)
        k:text(d[1], 92, 364, 11, d[2])
        local reward = MapUI.reward(run, lvl, t)
        icon(k, reward, 170, 370)
        k:text(REWARD_TEXT[reward], 184, 364, 10, C.gold, "left", 200)
    end
    local hotB, hotD = Kit.inside(L.back, mx, my), Kit.inside(L.descend, mx, my)
    k:rect(L.back.x, L.back.y + 6, L.back.w, L.back.h - 12, hotB and C.line or Kit.hex("#2a1d44"), 4)
    k:text("< SHOP", L.back.x, L.back.y + 16, 10, C.muted, "center", L.back.w)
    k:rect(L.descend.x, L.descend.y, L.descend.w, L.descend.h, C.green, 6)
    if hotD then k:box(L.descend.x, L.descend.y, L.descend.w, L.descend.h, C.text, 0.18) end
    k:text("DESCEND >", L.descend.x, L.descend.y + 17, 15, C.dark, "center", L.descend.w)
end

-- Pick a branch / descend / back to the shop
function MapUI.pressed(run, u, x, y, w, h)
    local k = Kit.new(w, h)
    local dx, dy = k:toDesign(x, y)
    local L = MapUI.layout()
    if Kit.inside(L.descend, dx, dy) then return MapUI.descend(run) end
    if Kit.inside(L.back, dx, dy) then run.state = "reward"; return true end
    for _, row in ipairs(MapUI.nodes(run)) do
        for _, n in ipairs(row) do
            if n.option and Kit.inside(n.hit, dx, dy) then run:chooseBiome(n.option); return true end
        end
    end
    return true
end

function MapUI.descend(run)
    run.state = "reward"
    if run:continue() then run:startHole() end
    return true
end

return MapUI
