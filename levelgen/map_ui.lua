-- levelgen/map_ui.lua - The way down (design "I1"): where the run forks
-- into two biomes (Run:offerBiomes - a stretch of Run.HOLES_PER_BIOME
-- levels in the one chosen) it is shown as a map flowing down: you on top,
-- the two branches, each biome's stretch below, the next fork still dark.
-- Each stop: its biome, how hard (3 pips, by how deep the level is), what
-- it holds (hidden upgrade chests: the generator's p.hiddenChests; a golden
-- level: coins x2; the shop after every level). A side panel tells the
-- picked stop; DESCEND goes. "best run: level N" is the deepest level
-- reached (progress.json).
--
-- No new rules: the stops show what the run already has.
--
--   MapUI.nodes(run)                 the stops (rows, design units)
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
function MapUI.reward(run, i)
    local Run = require("levelgen.run")
    local ok, p = pcall(Run.holeParams, run.seed, i, run.mode)
    if not ok then return "shop" end
    if p.surprise == "golden" then return "gold" end
    if (p.hiddenChests or 0) > 0 then return "chest", p.hiddenChests end
    return "shop"
end

-- The stops: rows going down from the level just played
function MapUI.nodes(run)
    local c = run.biomeChoice
    local here = run:themeFor(run.hole)
    local rows = { { { x = 270, y = 44, theme = here, level = run.hole, you = true } } }
    local xs = { 150, 390 }
    local per = require("levelgen.run").HOLES_PER_BIOME
    if c then
        local r1, r2 = {}, {}
        for k, t in ipairs(c.options) do
            r1[k] = { x = xs[k], y = 144, theme = t, level = run.hole + 1, option = k }
            if per > 1 then r2[k] = { x = xs[k] + (k == 1 and 10 or -10), y = 244, theme = t, level = run.hole + 2, option = k, stretch = true } end
        end
        rows[2] = r1
        if #r2 > 0 then rows[3] = r2 end
        rows[#rows + 1] = { { x = 210, y = 330, fog = true, level = run.hole + 1 + per }, { x = 330, y = 330, fog = true, level = run.hole + 1 + per } }
    end
    for _, row in ipairs(rows) do
        for _, n in ipairs(row) do
            if not n.fog and not n.you then n.reward, n.chests = MapUI.reward(run, n.level) end
            -- (a tap target: the node and its label)
            n.hit = { x = n.x - 26, y = n.y - 26, w = 150, h = 52 }
        end
    end
    return rows
end

function MapUI.best()
    local ok, v = pcall(function() return require("src.progress").setting("bestLevel", 0) end)
    return ok and tonumber(v) or 0
end

-- A curve from (x1, y1) down to (x2, y2): the design's cubic
local function curve(k, x1, y1, x2, y2, dashed, col, width, alpha)
    local pts = {}
    local my = (y1 + y2) / 2
    for i = 0, 16 do
        local t = i / 16
        local a, b, c2, d = (1 - t) ^ 3, 3 * (1 - t) ^ 2 * t, 3 * (1 - t) * t * t, t ^ 3
        local x = a * x1 + b * x1 + c2 * x2 + d * x2
        local y = a * y1 + b * my + c2 * my + d * y2
        pts[#pts + 1] = k:x(x); pts[#pts + 1] = k:y(y)
    end
    Kit.setColor(col, alpha)
    love.graphics.setLineWidth(math.max(1, width * k.s))
    if dashed then
        for i = 1, #pts - 2, 4 do love.graphics.line(pts[i], pts[i + 1], pts[i + 2], pts[i + 3]) end
    else
        love.graphics.line(pts)
    end
    love.graphics.setLineWidth(1)
end

-- The reward icons (design: shop coin, chest, gold heap, fog)
local function icon(k, kind, cx, cy, size, alpha)
    local s = size / 16
    local function r(x, y, w, h, col) k:rect(cx + x * s, cy + y * s, w * s, h * s, col, 0, nil, alpha) end
    if kind == "shop" then
        Kit.setColor(Kit.hex("#ffd23f"), alpha)
        love.graphics.circle("fill", k:x(cx), k:y(cy), 6 * s * k.s)
        Kit.setColor(Kit.hex("#a07a10"), alpha)
        love.graphics.setLineWidth(math.max(1, 1.5 * s * k.s))
        love.graphics.circle("line", k:x(cx), k:y(cy), 3 * s * k.s)
        love.graphics.setLineWidth(1)
    elseif kind == "chest" then
        r(-7, -4, 14, 10, Kit.hex("#a0673a")); r(-7, -6, 14, 4, Kit.hex("#c08552")); r(-1.5, -3, 3, 4, Kit.hex("#ffd23f"))
    elseif kind == "gold" then
        Kit.setColor(Kit.hex("#ffd23f"), alpha)
        love.graphics.polygon("fill", k:x(cx - 7 * s), k:y(cy + 6 * s), k:x(cx - 2 * s), k:y(cy - 2 * s), k:x(cx + 1 * s), k:y(cy + 1 * s),
            k:x(cx + 4 * s), k:y(cy - 4 * s), k:x(cx + 7 * s), k:y(cy + 6 * s))
    elseif kind == "fog" then
        k:text("?", cx - 8, cy - 8, 13, C.muted, "center", 16, alpha)
    end
end

local function pips(k, n, x, y, alpha)
    local col = DIFF[n][2]
    for i = 1, 3 do k:rect(x + (i - 1) * 9, y, 7, 7, i <= n and col or C.line, 0, nil, alpha) end
end

local REWARD_TEXT = {
    shop = "The shop after the level",
    chest = "An upgrade chest, hidden off the route",
    gold = "A golden level: coins count twice",
}
local REWARD_SHORT = { shop = "shop next", chest = "hidden chest", gold = "gold x2" }

function MapUI.layout()
    return { descend = { x = 874 - 18 - 150, y = 344, w = 150, h = 46 }, back = { x = 558, y = 344, w = 100, h = 46 } }
end

function MapUI.draw(run, u, w, h, env)
    env = env or {}
    local k = Kit.new(w, h)
    local L = MapUI.layout()
    local mx, my = k:toDesign(env.hotX, env.hotY)
    love.graphics.setColor(C.bg)
    love.graphics.rectangle("fill", 0, 0, w, h)
    -- the deep: a gradient down the map
    for i = 0, 19 do
        local t = i / 19
        k:rect(0, i * 402 / 20, 540, 402 / 20 + 1, { C.top[1] + (C.deep[1] - C.top[1]) * t, C.top[2] + (C.deep[2] - C.top[2]) * t, C.top[3] + (C.deep[3] - C.top[3]) * t, 1 })
    end
    local rows = MapUI.nodes(run)
    local c = run.biomeChoice
    local chosen = c and c.chosen or 1
    -- the depth ruler
    k:rect(44, 20, 1, 370, { 1, 1, 1, 0.12 })
    k:text("level", 6, 12, 9, C.muted)
    for _, row in ipairs(rows) do k:text(tostring(row[1].level), 4, row[1].y - 5, 10, C.muted, "right", 32) end
    local best = math.max(MapUI.best(), run.hole)
    for x = 44, 530, 6 do k:rect(x, 388, 2, 1, C.gold, 0, nil, 0.6) end
    k:text("best run: level " .. best, 52, 374, 10, C.gold, nil, nil, 0.8)
    -- the paths
    local function link(a, b, alpha)
        local on = (a.you or a.option == chosen) and b.option == chosen and not b.fog
        curve(k, a.x, a.y + 18, b.x, b.y - 18, not on, on and C.gold or { 1, 1, 1, 0.28 }, on and 3.5 or 2.5, alpha)
    end
    for r = 1, #rows - 1 do
        for _, a in ipairs(rows[r]) do
            for _, b in ipairs(rows[r + 1]) do
                if a.you or b.fog or a.option == b.option then link(a, b, b.fog and 0.5 or 1) end
            end
        end
    end
    -- the stops
    for _, row in ipairs(rows) do
        for _, n in ipairs(row) do
            local col = biome(n.theme)
            if n.fog then
                Kit.setColor(Kit.hex("#1a1230"), 0.55)
                love.graphics.circle("fill", k:x(n.x), k:y(n.y), 14 * k.s)
                Kit.setColor(C.line, 0.55)
                love.graphics.circle("line", k:x(n.x), k:y(n.y), 14 * k.s)
                icon(k, "fog", n.x, n.y, 16, 0.55)
            elseif n.you then
                Kit.setColor(C.bg)
                love.graphics.circle("fill", k:x(n.x), k:y(n.y), 19 * k.s)
                Kit.setColor(C.gold)
                love.graphics.setLineWidth(3 * k.s)
                love.graphics.circle("line", k:x(n.x), k:y(n.y), 19 * k.s)
                love.graphics.setLineWidth(1)
                local spec = run.slots and run.slots[1]
                if spec then require("src.balls.icon").draw(spec, k:x(n.x), k:y(n.y), 0.8 * k.s) end
                k:text("you · " .. title(n.theme), n.x + 28, n.y - 6, 11, C.gold)
            else
                local sel = n.option == chosen
                local dim = n.stretch and 0.75 or 1
                local r = sel and not n.stretch and 21 or (n.stretch and 16 or 18)
                Kit.setColor(col[1], dim)
                love.graphics.circle("fill", k:x(n.x), k:y(n.y), r * k.s)
                Kit.setColor(sel and C.gold or col[2], dim)
                love.graphics.setLineWidth((sel and not n.stretch and 3 or 2) * k.s)
                love.graphics.circle("line", k:x(n.x), k:y(n.y), r * k.s)
                love.graphics.setLineWidth(1)
                icon(k, n.reward, n.x, n.y, 18, dim)
                local lx = n.x + r + 8
                k:text(title(n.theme), lx, n.y - 12, 11, sel and col[3] or C.text, nil, nil, dim)
                pips(k, MapUI.difficulty(n.level), lx, n.y + 3, dim)
                k:text(REWARD_SHORT[n.reward] or "", lx + 30, n.y + 1, 9, C.muted, nil, nil, dim)
            end
        end
    end
    -- the side panel: the picked stop
    k:rect(540, 0, 334, 402, C.side)
    k:rect(540, 0, 2, 402, C.line)
    k:text("THE WAY DOWN", 558, 16, 16, C.gold)
    k:text(tostring(math.floor(run.coins)) .. " coins", 676, 18, 12, C.gold, "right", 94) -- (clear of MENU)
    if c then
        local t = c.options[chosen]
        local col = biome(t)
        local lvl = run.hole + 1
        local box = { x = 558, y = 46, w = 298, h = 130 }
        k:rect(box.x, box.y, box.w, box.h, col[1], 10)
        k:rect(box.x, box.y, box.w, box.h, col[2], 10, 2)
        k:text(title(t), box.x + 12, box.y + 10, 15, col[3])
        local per = require("levelgen.run").HOLES_PER_BIOME
        k:text(per > 1 and ("levels " .. lvl .. "-" .. (lvl + per - 1)) or ("level " .. lvl), box.x, box.y + 12, 10, C.legend, "right", box.w - 12)
        local blurb = Themes.BLURB[t] or ""
        k:text(blurb:sub(1, 1):upper() .. blurb:sub(2) .. ".", box.x + 12, box.y + 36, 11, C.text, "left", box.w - 24)
        local d = DIFF[MapUI.difficulty(lvl)]
        k:text(d[1], box.x + 12, box.y + 70, 12, d[2])
        local reward = MapUI.reward(run, lvl)
        k:rect(box.x + 12, box.y + 92, box.w - 24, 1, col[2])
        icon(k, reward, box.x + 22, box.y + 110, 16)
        k:text(REWARD_TEXT[reward], box.x + 36, box.y + 104, 10, C.gold, "left", box.w - 48)
    end
    -- the legend
    local lg = { { "shop", "shop: spend coins" }, { "chest", "hidden upgrade chest" }, { "gold", "golden level: coins x2" } }
    for i, e in ipairs(lg) do
        local x, y = 558 + ((i - 1) % 2) * 150, 192 + math.floor((i - 1) / 2) * 24
        icon(k, e[1], x + 8, y + 7, 14)
        k:text(e[2], x + 20, y + 2, 9, C.legend)
    end
    pips(k, 2, 708, 220, 1)
    k:text("how hard", 738, 218, 9, C.legend)
    -- the way on
    k:text("Depth " .. run.hole .. " · best " .. best, 558, 322, 10, C.muted)
    local hotB, hotD = Kit.inside(L.back, mx, my), Kit.inside(L.descend, mx, my)
    k:rect(L.back.x, L.back.y, L.back.w, L.back.h, hotB and C.line or C.side, 8)
    k:rect(L.back.x, L.back.y, L.back.w, L.back.h, C.line, 8, 1)
    k:text("< SHOP", L.back.x, L.back.y + 15, 13, C.text, "center", L.back.w)
    k:rect(L.descend.x, L.descend.y, L.descend.w, L.descend.h, C.green, 8)
    if hotD then k:rect(L.descend.x, L.descend.y, L.descend.w, L.descend.h, C.text, 8, 2) end
    k:text("DESCEND >", L.descend.x, L.descend.y + 15, 15, C.dark, "center", L.descend.w)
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
