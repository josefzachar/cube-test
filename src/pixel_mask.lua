-- src/pixel_mask.lua - A small grid of "pixels" that makes up a rigid body
--
-- Used by destructible rigid bodies (boulders): explosions remove pixels, the
-- rest is split into connected pieces and each piece gets collision boxes.
-- (The idea comes from Noita, which builds its rigid bodies out of pixels.)
--
-- A mask is { cols, rows, cells, count }: cells[i] is a colour index (or nil
-- for an empty pixel), i = r * cols + c + 1 for column c and row r (0-based).

local PixelMask = {}

function PixelMask.new(cols, rows)
    return { cols = cols, rows = rows, cells = {}, count = 0 }
end

function PixelMask.index(m, c, r)
    return r * m.cols + c + 1
end

function PixelMask.set(m, c, r, value)
    local i = r * m.cols + c + 1
    if m.cells[i] == nil and value ~= nil then
        m.count = m.count + 1
    elseif m.cells[i] ~= nil and value == nil then
        m.count = m.count - 1
    end
    m.cells[i] = value
end

-- Column and row of pixel index i
function PixelMask.colRow(m, i)
    local c = (i - 1) % m.cols
    return c, (i - 1 - c) / m.cols
end

-- Split into 4-connected pieces. Returns a list of masks (same size as m),
-- largest first. Deterministic: pieces with the same size keep scan order.
function PixelMask.components(m)
    local cols, rows, cells = m.cols, m.rows, m.cells
    local seen, pieces = {}, {}
    for i = 1, cols * rows do
        if cells[i] ~= nil and not seen[i] then
            local piece = PixelMask.new(cols, rows)
            local stack = { i }
            seen[i] = true
            while #stack > 0 do
                local j = stack[#stack]
                stack[#stack] = nil
                piece.cells[j] = cells[j]
                piece.count = piece.count + 1
                local c = (j - 1) % cols
                local r = (j - 1 - c) / cols
                local function visit(k)
                    if cells[k] ~= nil and not seen[k] then
                        seen[k] = true
                        stack[#stack + 1] = k
                    end
                end
                if c > 0 then visit(j - 1) end
                if c < cols - 1 then visit(j + 1) end
                if r > 0 then visit(j - cols) end
                if r < rows - 1 then visit(j + cols) end
            end
            piece.order = #pieces + 1
            pieces[#pieces + 1] = piece
        end
    end
    table.sort(pieces, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.order < b.order
    end)
    return pieces
end

-- Cover the pixels with few axis-aligned rectangles (greedy: take the longest
-- run in a row, then grow it down while the rows below have the same run).
-- Returns a list of { c, r, w, h } in pixels.
function PixelMask.rects(m)
    local cols, rows, cells = m.cols, m.rows, m.cells
    local used, out = {}, {}
    for r = 0, rows - 1 do
        for c = 0, cols - 1 do
            local i = r * cols + c + 1
            if cells[i] ~= nil and not used[i] then
                local w = 1
                while c + w < cols and cells[i + w] ~= nil and not used[i + w] do w = w + 1 end
                local h = 1
                while r + h < rows do
                    local base = (r + h) * cols + c + 1
                    local full = true
                    for k = 0, w - 1 do
                        if cells[base + k] == nil or used[base + k] then full = false; break end
                    end
                    if not full then break end
                    h = h + 1
                end
                for rr = r, r + h - 1 do
                    for k = 0, w - 1 do used[rr * cols + c + k + 1] = true end
                end
                out[#out + 1] = { c = c, r = r, w = w, h = h }
            end
        end
    end
    return out
end

return PixelMask
