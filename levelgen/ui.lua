-- levelgen/ui.lua - Minimal immediate-mode widgets for the generator tool

local UI = {}

local COL = {
    panel = { 0.13, 0.13, 0.15 },
    text = { 0.90, 0.90, 0.92 },
    dim = { 0.60, 0.60, 0.65 },
    header = { 0.55, 0.80, 1.00 },
    track = { 0.25, 0.25, 0.29 },
    fill = { 0.30, 0.55, 0.90 },
    hover = { 0.32, 0.32, 0.37 },
    button = { 0.24, 0.24, 0.28 },
    accent = { 0.95, 0.75, 0.25 },
}
UI.COL = COL

local state = {
    mx = 0, my = 0, down = false, pressed = false, released = false,
    active = nil,        -- id of the slider being dragged
    hoverHint = nil,
}

function UI.setFont(font) UI.font = font end

-- Call once per frame before drawing widgets
function UI.beginFrame(input)
    state.mx, state.my = input.mx, input.my
    state.down, state.pressed, state.released = input.down, input.pressed, input.released
    state.hoverHint = nil
    if not state.down and not state.released then state.active = nil end
end

function UI.endFrame()
    if state.released then state.active = nil end
end

function UI.hint() return state.hoverHint end
function UI.isDragging() return state.active ~= nil end

local function hovered(x, y, w, h)
    return state.mx >= x and state.mx < x + w and state.my >= y and state.my < y + h
end

local function text(str, x, y, color)
    love.graphics.setColor(color or COL.text)
    love.graphics.print(str, math.floor(x), math.floor(y))
end
UI.text = text

function UI.button(label, x, y, w, h, opts)
    opts = opts or {}
    local hot = hovered(x, y, w, h)
    local bg = opts.active and COL.fill or (hot and COL.hover or COL.button)
    love.graphics.setColor(bg)
    love.graphics.rectangle("fill", x, y, w, h, 4, 4)
    local fw = UI.font:getWidth(label)
    text(label, x + (w - fw) / 2, y + (h - UI.font:getHeight()) / 2, opts.disabled and COL.dim or COL.text)
    if hot and opts.hint then state.hoverHint = opts.hint end
    return hot and state.pressed and not opts.disabled
end

-- Horizontal slider. Returns value, changed (this frame), committed (released)
function UI.slider(id, def, value, x, y, w)
    local h = 34
    local hot = hovered(x, y, w, h)
    if hot and def.hint then state.hoverHint = def.hint end
    local trackY = y + 22
    local changed, committed = false, false
    if hot and state.pressed then state.active = id end
    if state.active == id then
        local t = math.max(0, math.min(1, (state.mx - x) / w))
        local v = def.min + t * (def.max - def.min)
        v = math.floor(v / def.step + 0.5) * def.step
        v = math.max(def.min, math.min(def.max, v))
        if math.abs(v - value) > 1e-9 then value = v; changed = true end
        if state.released then committed = true end
    end
    local fmt = def.step >= 1 and "%d" or "%.2f"
    text(def.label, x, y + 2, COL.text)
    local valStr = string.format(fmt, value)
    text(valStr, x + w - UI.font:getWidth(valStr), y + 2, state.active == id and COL.accent or COL.dim)
    love.graphics.setColor(COL.track)
    love.graphics.rectangle("fill", x, trackY, w, 6, 3, 3)
    local t = (value - def.min) / (def.max - def.min)
    love.graphics.setColor(COL.fill)
    love.graphics.rectangle("fill", x, trackY, w * t, 6, 3, 3)
    love.graphics.setColor(hot and COL.accent or COL.text)
    love.graphics.circle("fill", x + w * t, trackY + 3, 6)
    return value, changed, committed, h
end

-- Select: click the left half for the previous option, right half for the next
function UI.select(def, value, x, y, w)
    local h = 44
    local hot = hovered(x, y + 18, w, 24)
    if hovered(x, y, w, h) and def.hint then state.hoverHint = def.hint end
    local idx = 1
    for i, o in ipairs(def.options) do if o == value then idx = i end end
    local changed = false
    if hot and state.pressed then
        local dir = state.mx < x + w / 2 and -1 or 1
        idx = (idx - 1 + dir) % #def.options + 1
        value = def.options[idx]
        changed = true
    end
    text(def.label, x, y + 2)
    love.graphics.setColor(hot and COL.hover or COL.button)
    love.graphics.rectangle("fill", x, y + 18, w, 24, 4, 4)
    text("<", x + 8, y + 22, COL.dim)
    text(">", x + w - 16, y + 22, COL.dim)
    local fw = UI.font:getWidth(value)
    text(value, x + (w - fw) / 2, y + 22)
    return value, changed, h
end

function UI.toggle(def, value, x, y, w)
    local h = 26
    local hot = hovered(x, y, w, h)
    if hot and def.hint then state.hoverHint = def.hint end
    local changed = false
    if hot and state.pressed then value = not value; changed = true end
    love.graphics.setColor(value and COL.fill or COL.track)
    love.graphics.rectangle("fill", x, y + 4, 34, 18, 9, 9)
    love.graphics.setColor(COL.text)
    love.graphics.circle("fill", value and x + 25 or x + 9, y + 13, 7)
    text(def.label, x + 44, y + 6)
    return value, changed, h
end

function UI.header(label, x, y, w)
    text(label, x, y + 6, COL.header)
    love.graphics.setColor(COL.header[1], COL.header[2], COL.header[3], 0.3)
    love.graphics.line(x, y + 24, x + w, y + 24)
    return 30
end

return UI
