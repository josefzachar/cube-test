-- src/unlocks.lua - Materials unlocked between runs (docs/BALL_MATERIALS.md
-- §8.4): variety, not power. Three from the start; each other material has
-- one task, and the first task not done yet is the next goal - shown on the
-- BALLS page of the menu and at the end of a run. A run's cards offer only
-- unlocked materials (levelgen/run.lua); the materials lab shows them all.
-- Saved with the player's progress (src/progress.lua: progress.json).
--
-- The tasks come from things the game already tells (src/events.lua), and
-- each one follows from the material before it.

local Events = require("src.events")
local Progress = require("src.progress")

local Unlocks = {}

Unlocks.START = { standard = true, heavy = true, wood = true }

Unlocks.TASKS = {
    { body = "pumice",    event = "wood_floated_win",  text = "reach a portal with the wooden ball after it floated" },
    { body = "sticky",    event = "burning_ball_lit",  text = "set something alight with a burning ball" },
    { body = "ice_block", event = "won_below_zero",    text = "reach a portal in the ice caves" },
    { body = "glass",     event = "heavy_broke_glass", text = "break glass with the metal ball" },
    { body = "sponge",    event = "run_level_10",      text = "reach level 10 of a run" },
    { body = "salt",      event = "salt_dissolved",    text = "dissolve rock salt with water" },
    { body = "clay",      event = "mud_made",          text = "make mud: spray water on sand" },
    { body = "coal",      event = "gas_burned",        text = "set gas alight" },
}
-- (the bullet and the growing ball are lab-only now - Materials.BY_BODY's
-- `lab`: no tasks; who unlocked them keeps them, they just aren't offered)

function Unlocks.isUnlocked(body)
    return Unlocks.START[body] == true or Progress.materials()[body] == true
end

-- Balls the player has had in a run (the shop's card says NEW BALL for one
-- not had yet): progress.json's setting "ballsHad"
function Unlocks.seen(body)
    if body == "standard" then return true end
    local had = Progress.setting("ballsHad", {})
    return type(had) == "table" and had[body] == true
end
function Unlocks.markSeen(body)
    if not body or Unlocks.seen(body) then return end
    local had = Progress.setting("ballsHad", {})
    if type(had) ~= "table" then had = {} end
    had[body] = true
    Progress.setSetting("ballsHad", had)
end

-- The first task not done yet (or nil: all unlocked)
function Unlocks.next()
    for _, t in ipairs(Unlocks.TASKS) do
        if not Unlocks.isUnlocked(t.body) then return t end
    end
end

function Unlocks.unlock(body)
    if Unlocks.isUnlocked(body) then return false end
    Progress.unlockMaterial(body)
    local name = string.upper(require("src.balls.materials").forBody(body).name)
    require("src.discoveries").toast("NEW MATERIAL: " .. name)
    Events.emit("material_unlocked", body)
    return true
end

-- An event: the tasks waiting for it are done (any order: a task further
-- down done first unlocks its material too)
function Unlocks.on(event)
    for _, t in ipairs(Unlocks.TASKS) do
        if t.event == event then Unlocks.unlock(t.body) end
    end
end

for _, t in ipairs(Unlocks.TASKS) do
    if t.event ~= "hole_in_one" and t.event ~= "wood_floated_win" and t.event ~= "won_below_zero" then
        Events.on(t.event, function() Unlocks.on(t.event) end)
    end
end

-- Reaching a portal: with what, where, how
Events.on("hole_won", function(score)
    local Game = require("src.game")
    if score and score.holeInOne then Unlocks.on("hole_in_one") end
    local ball, level = Game.ball, Game.level
    if level and (level.temperature or 15) < 0 then Unlocks.on("won_below_zero") end
    local Balls = require("src.balls")
    if ball and ball.bodyType == Balls.TYPES.WOOD and ball.floatedThisLevel then Unlocks.on("wood_floated_win") end
end)

return Unlocks
