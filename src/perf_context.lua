-- src/perf_context.lua - What was going on in a frame, for the profiler's
-- counters (src/perf.lua): how much of the world is awake and where.
-- Cheap: walks the chunk list (a few hundred entries), no cells.

return function(Game)
    local level = Game and Game.level
    if not level or Game.currentMode == Game.MODES.MENU then return { mode = "menu" } end
    local c = {}
    local ps = level.perfStats or {}
    c.cellsSim = ps.sandWaterCellsCount or 0
    -- active chunks (cells simulated this frame), on screen and off it
    local cs = level.chunkSize
    local vx1, vy1, vx2, vy2 = level.viewMinX, level.viewMinY, level.viewMaxX, level.viewMaxY
    local on, off = 0, 0
    for _, ch in ipairs(level.chunks or {}) do
        if ch.curMinX <= ch.curMaxX then
            if vx1 and ch.curMaxX >= vx1 and ch.curMinX <= vx2 and ch.curMaxY >= vy1 and ch.curMinY <= vy2 then
                on = on + 1
            else
                off = off + 1
            end
        end
    end
    c.chunksOn, c.chunksOff = on, off
    if Game.world then
        c.bodies = Game.world:getBodyCount()
        c.contacts = Game.world:getContactCount()
    end
    c.particles = level.visualSandCells and #level.visualSandCells or 0
    c.boulders = level.boulders and #level.boulders or 0
    c.ball = Game.ball and (Game.ball:isMoving() and "moving" or "resting") or "-"
    return c
end
