-- src/scoring.lua - A hole's result against its par
--
-- Par comes from the level file (`"par"`); generated levels get it from the
-- level generator's bot, so finishing under par means beating the bot.

local Scoring = {}

local TERMS = {
    [-4] = "CONDOR", [-3] = "ALBATROSS", [-2] = "EAGLE", [-1] = "BIRDIE",
    [0] = "PAR", [1] = "BOGEY", [2] = "DOUBLE BOGEY", [3] = "TRIPLE BOGEY",
}

-- strokes: shots taken; par: number or nil (level without par)
-- Returns { strokes, par, diff, term, beatBot, holeInOne }
function Scoring.result(strokes, par)
    local r = { strokes = strokes, par = par, holeInOne = strokes == 1 }
    if par then
        r.diff = strokes - par
        r.term = TERMS[r.diff] or (r.diff > 0 and ("+" .. r.diff) or tostring(r.diff))
        r.beatBot = strokes < par
    end
    if r.holeInOne then r.term = "HOLE IN ONE" end
    r.coins = Scoring.coins(r)
    return r
end

-- Coins for finishing a level: the same however many shots it took (a pot
-- that shrank with every shot made no sense in the long levels and nagged in
-- the short ones), +10 for a hole in one
Scoring.LEVEL_COINS = 10
function Scoring.coins(r)
    local coins = Scoring.LEVEL_COINS
    if r.holeInOne then coins = coins + 10 end
    return coins
end

return Scoring
