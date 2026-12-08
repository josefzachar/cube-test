-- levelgen/lab_build.lua - The materials lab's ball builder: any material
-- with any upgrades (as many as you like - the lab has no slot limit), put
-- on a slot of the ball bar or added as a new one. The BUILD button opens
-- it over the lab, which waits meanwhile (Run.paused). Touch-friendly: big
-- tiles, no keys needed ([ ] , . still work on a keyboard).
--
-- The lab's balls keep through lab restarts and between sessions
-- (progress.json: settings.labSlots, Loadout.toString specs); RESET brings
-- the lab's own (levelgen/showcase.lua SLOTS).

local Loadout = require("src.loadout")
local Props = require("src.balls.props")
local Materials = require("src.balls.materials")

local LabBuild = {}

LabBuild.MAX_SLOTS = 16 -- (the ball bar's two rows)

-- A builder starting from `spec` (the ball in play)
function LabBuild.new(spec)
    local b = { body = spec and spec.body or "standard", on = {} }
    for _, id in ipairs(spec and spec.props or {}) do b.on[id] = (b.on[id] or 0) + 1 end
    return b
end

-- An upgrade's tile counts up: 0, 1, 2, 3 copies, 0 (one that doesn't stack: 0, 1)
function LabBuild.toggle(b, id)
    local top = Props.byId[id].stacks and Props.MAX_STACK or 1
    local n = (b.on[id] or 0) + 1
    b.on[id] = n <= top and n or nil
end
function LabBuild.setBody(b, body) b.body = body end

-- The spec it builds (upgrades in Props.LIST order; room for all of them)
function LabBuild.spec(b)
    local props = {}
    for _, p in ipairs(Props.LIST) do for _ = 1, b.on[p.id] or 0 do props[#props + 1] = p.id end end
    return { body = b.body, props = props, cap = math.max(#props, Loadout.START_CAP) }
end

-- Its traits in one line: the material's, then what the upgrades do
function LabBuild.traitLine(b)
    local words = { Materials.traitLine(b.body) }
    for _, p in ipairs(Props.LIST) do
        local n = b.on[p.id]
        if n then words[#words + 1] = string.lower(p.name) .. (n > 1 and (" x" .. n) or "") end
    end
    return table.concat(words, " · ")
end

---------------------------------------------------------------------------
-- The lab's balls: kept for restarts and sessions
---------------------------------------------------------------------------
function LabBuild.save(slots)
    local list = {}
    for i, s in ipairs(slots) do list[i] = Loadout.toString(s) end
    LabBuild.saved = list
    pcall(function() require("src.progress").setSetting("labSlots", list) end)
end

function LabBuild.load()
    local list = LabBuild.saved
    if not list then
        local ok, v = pcall(function() return require("src.progress").setting("labSlots") end)
        list = ok and type(v) == "table" and v or nil
    end
    if not list or #list == 0 then return nil end
    local slots = {}
    for _, str in ipairs(list) do
        local s = Loadout.parse(str)
        if s then slots[#slots + 1] = s end
    end
    return #slots > 0 and slots or nil
end

function LabBuild.clear()
    LabBuild.saved = nil
    pcall(function() require("src.progress").setSetting("labSlots", false) end)
end

-- Put `spec` on slot i of the run in play (i = #slots + 1: a new slot)
function LabBuild.apply(run, spec, i)
    local Game = require("src.game")
    local s = Game.session
    if not (s and s.slots) then return false end
    if i > #s.slots + 1 or i > LabBuild.MAX_SLOTS then return false end
    s.slots[i] = Loadout.copy(spec)
    run.slots[i] = Loadout.copy(spec)
    if s.lost then s.lost[i] = nil end
    Loadout.selectSlot(Game, i, true)
    LabBuild.save(run.slots)
    return true
end

---------------------------------------------------------------------------
-- The panel (virtual px of levelgen/run_ui.lua: w x h)
---------------------------------------------------------------------------
local function grid(n, x, y, w, cellW, cellH, gap)
    local cols = math.max(1, math.floor((w + gap) / (cellW + gap)))
    local cw = math.floor((w - (cols - 1) * gap) / cols)
    local rects = {}
    for i = 1, n do
        local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
        rects[i] = { x = x + c * (cw + gap), y = y + r * (cellH + gap), w = cw, h = cellH }
    end
    local rows = math.ceil(n / cols)
    return rects, y + rows * (cellH + gap)
end

function LabBuild.layout(w, h, top)
    local L = {}
    local x0, pw = 16, w - 32
    local y = top + 44
    local compact = w < 900
    L.bodies, y = grid(#Loadout.BODIES, x0, y, pw, compact and 120 or 150, compact and 74 or 84, 6)
    y = y + 26
    L.upgradesY = y - 22
    L.props, y = grid(#Props.LIST, x0, y, pw, compact and 130 or 160, 44, 6)
    y = y + 10
    -- the preview and the buttons
    L.preview = { x = x0, y = y, w = pw, h = 64 }
    local by = y + 72
    local bw = compact and math.floor((pw - 18) / 4) or 220
    L.apply = { x = x0, y = by, w = bw, h = 52 }
    L.add = { x = x0 + (bw + 6), y = by, w = bw, h = 52 }
    L.reset = { x = x0 + 2 * (bw + 6), y = by, w = bw, h = 52 }
    L.close = { x = x0 + 3 * (bw + 6), y = by, w = bw, h = 52 }
    L.bottom = by + 52
    return L
end

local function inside(r, x, y) return r and x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h end

-- A press at (x, y): what it does - "apply", "add", "reset", "close" or nil
-- (a tile toggles here)
function LabBuild.pressed(b, L, x, y)
    for i, r in ipairs(L.bodies) do
        if inside(r, x, y) then LabBuild.setBody(b, Loadout.BODIES[i]); return "tile" end
    end
    for i, r in ipairs(L.props) do
        if inside(r, x, y) then LabBuild.toggle(b, Props.LIST[i].id); return "tile" end
    end
    for _, k in ipairs({ "apply", "add", "reset", "close" }) do
        if inside(L[k], x, y) then return k end
    end
    return nil
end

-- Draw it. env: font(size), drawButton(r, label, col, hot, enabled), mx, my,
-- slot (the selected slot's number), canAdd
function LabBuild.draw(b, L, env)
    local BallIcon = require("src.balls.icon")
    local g = love.graphics
    g.setFont(env.font(22))
    g.setColor(1, 1, 1, 1)
    g.print("BUILD A BALL", 16, L.bodies[1].y - 38)
    g.setFont(env.font(13))
    g.setColor(0.7, 0.8, 0.9, 1)
    g.print("MATERIAL", 220, L.bodies[1].y - 30)
    -- materials
    for i, r in ipairs(L.bodies) do
        local body = Loadout.BODIES[i]
        local sel = body == b.body
        g.setColor(sel and 0.25 or 0.12, sel and 0.3 or 0.12, sel and 0.42 or 0.17, 0.95)
        g.rectangle("fill", r.x, r.y, r.w, r.h, 6, 6)
        g.setColor(sel and 1 or 0.4, sel and 0.85 or 0.45, sel and 0.3 or 0.5, 1)
        g.setLineWidth(sel and 3 or 1)
        g.rectangle("line", r.x, r.y, r.w, r.h, 6, 6)
        BallIcon.draw({ body = body, props = {} }, r.x + 22, r.y + 24, 1.1)
        g.setFont(env.font(14))
        g.setColor(1, 1, 1, 1)
        g.print(Loadout.bodyName(body) .. (Materials.forBody(body).lab and " (lab)" or ""), r.x + 42, r.y + 8)
        g.setFont(env.font(10))
        g.setColor(0.75, 0.85, 0.95, 1)
        g.printf(Materials.traitLine(body), r.x + 6, r.y + 42, r.w - 12)
    end
    -- upgrades
    g.setFont(env.font(13))
    g.setColor(0.7, 0.8, 0.9, 1)
    g.print("UPGRADES (any number; tap again: x2, x3)", 16, L.upgradesY)
    for i, r in ipairs(L.props) do
        local p = Props.LIST[i]
        local on = b.on[p.id]
        local c = p.color or { 1, 1, 1 }
        g.setColor(on and c[1] * 0.45 or 0.12, on and c[2] * 0.45 or 0.12, on and c[3] * 0.45 or 0.17, 0.95)
        g.rectangle("fill", r.x, r.y, r.w, r.h, 6, 6)
        g.setColor(c[1], c[2], c[3], on and 1 or 0.5)
        g.setLineWidth(on and 3 or 1)
        g.rectangle("line", r.x, r.y, r.w, r.h, 6, 6)
        g.setFont(env.font(14))
        g.setColor(1, 1, 1, on and 1 or 0.75)
        g.print(string.upper(p.name) .. (on and (" x" .. on) or ""), r.x + 8, r.y + 5)
        local t = Props.TRIGGERS[p.trigger or "always"]
        if t then
            g.setFont(env.font(10))
            g.setColor(t.color[1], t.color[2], t.color[3], on and 1 or 0.6)
            g.print(t.label, r.x + 8, r.y + 26)
        end
    end
    -- the preview
    local spec = LabBuild.spec(b)
    local pr = L.preview
    g.setColor(0.1, 0.1, 0.14, 0.95)
    g.rectangle("fill", pr.x, pr.y, pr.w, pr.h, 6, 6)
    BallIcon.draw(spec, pr.x + 34, pr.y + pr.h / 2, 1.6)
    g.setFont(env.font(16))
    g.setColor(1, 1, 1, 1)
    g.print(Loadout.name(spec), pr.x + 70, pr.y + 8)
    g.setFont(env.font(12))
    g.setColor(0.75, 0.85, 0.95, 1)
    g.printf(LabBuild.traitLine(b), pr.x + 70, pr.y + 34, pr.w - 80)
    -- the buttons
    g.setFont(env.font(15))
    local function button(r, label, col, enabled)
        env.drawButton(r, nil, col, inside(r, env.mx or -1, env.my or -1), enabled)
        g.setColor(1, 1, 1, enabled == false and 0.4 or 1)
        g.printf(label, r.x + 8, r.y + r.h / 2 - 9, r.w - 12, "center")
    end
    button(L.apply, "APPLY TO SLOT " .. tostring(env.slot or 1), { 0.5, 1, 0.5 }, type(env.slot) == "number")
    button(L.add, "ADD AS NEW SLOT", { 0.6, 0.85, 1 }, env.canAdd)
    button(L.reset, "RESET LAB", { 1, 0.6, 0.4 }, true)
    button(L.close, "CLOSE", { 0.8, 0.8, 0.8 }, true)
end

return LabBuild
