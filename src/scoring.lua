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

-- The hole's pot: what holing out with `strokes` shots pays. 10 at par, 5
-- more per shot under it, 5 less per shot over it, never less than
-- Scoring.MIN_POT; a hole in one adds 10. Shown while playing (it shrinks
-- with every shot).
Scoring.PER_STROKE = 5
Scoring.MIN_POT = 2
function Scoring.pot(strokes, par)
    if not par then return 10 end
    return math.max(Scoring.MIN_POT, 10 + Scoring.PER_STROKE * (par - strokes))
end

-- Coins for finishing a hole: the pot, +10 for a hole in one
function Scoring.coins(r)
    local coins = Scoring.pot(r.strokes, r.par)
    if r.holeInOne then coins = coins + 10 end
    return coins
end

return Scoring
