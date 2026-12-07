-- src/scoring.lua - A level's result: the shots, the coins

local Scoring = {}

-- strokes: shots taken. Returns { strokes, holeInOne, term, coins }
-- (no par: a level pays the same however many shots it took - the run has
-- no limit, so a par meant nothing; the level generator's tool still shows
-- the bot's par as a developer's number)
function Scoring.result(strokes)
    local r = { strokes = strokes, holeInOne = strokes == 1 }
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
