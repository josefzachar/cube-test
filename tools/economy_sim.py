#!/usr/bin/env python3
# tools/economy_sim.py - Monte Carlo of a run's coins and what they buy at the
# shop, to set the prices in levelgen/run.lua (Run.price / PRICE_*). Keep the
# two in sync.
#
# Income (per level): a level pays 10 (src/scoring.lua), +10 a hole in one;
# coins hanging in level i (levelgen/run.lua p.coins = 2 + min(i, 8)), a share
# picked up by skill; a golden level pays x2, a hoard has 3x the coins; bonuses
# for a mess (src/chaos.lua, at most 30 a level); gold ore. How well a player
# plays is a guess (PROFILES).
#
# Prices go by DEPTH (the level just cleared), never by what you own - selling
# a ball with upgrades for a new one made the next upgrade cheap (an
# exploit). The question: with prices by depth, does a player end up with
# about as many upgrades by level 5 / 10 / 15 as with the old prices by
# upgrades owned (12, 22, 34, 48, 64, 82, 102, 124)?
#
# Run: python3 tools/economy_sim.py
import random, statistics as st

PROFILES = {  # share of hanging coins picked up, chance of a bonus, hole in one
    "weak":    (.3, .2, .01),
    "average": (.5, .35, .02),
    "good":    (.7, .5, .04),
}
OLD = [12, 22, 34, 48, 64, 82, 102, 124]
SLOTS = 2 * 4  # upgrades two balls can hold in the end (Loadout.SLOTS x MAX_PROPS)

def income(i, prof):
    rate, bonus, h1 = PROFILES[prof]
    c = 10 + (10 if random.random() < h1 else 0)
    hanging = 2 + min(i, 8)
    if random.random() < .06: hanging *= 3                       # hoard
    c += sum(random.random() < rate for _ in range(hanging))
    if random.random() < bonus: c += min(30, random.randint(4, 18))  # chaos bonuses
    if random.random() < .12: c += random.randint(3, 8)              # gold ore
    if random.random() < .07: c *= 2                                 # golden level
    return c

# the game's curve (levelgen/run.lua Run.price): base at level 2, a step a
# level up to level 10, then a smaller step
def depth_price(level, base=18, step=6, late=5, knee=10):  # = levelgen/run.lua Run.PRICE_*
    level = max(2, level)
    p = base + step * (min(level, knee) - 2) + late * max(0, level - knee)
    return int(round(p))

def run(prof, pricing, levels=15, markup=0):
    coins, owned, log = 0, 0, {}
    for i in range(1, levels + 1):
        coins += income(i, prof)
        bought = 0
        for _card in range(3):                    # the shop's 3 cards, greedy
            if owned >= SLOTS: break
            price = OLD[min(len(OLD) - 1, owned)] if pricing == "old" else depth_price(i) + bought * markup
            if coins < price: break
            coins -= price; owned += 1; bought += 1
        log[i] = owned
    return log

def report(name, pricing, markup=0, N=4000):
    print(f"\n== {name}" + (f"  (+{markup} for a 2nd buy in one shop)" if markup else ""))
    for prof in PROFILES:
        res = [run(prof, pricing, markup=markup) for _ in range(N)]
        row = "  ".join(f"L{L}: {st.mean(r[L] for r in res):.1f}" for L in (3, 5, 10, 15))
        print(f"  {prof:8s} upgrades owned  {row}")

random.seed(1)
print("depth prices:", {L: depth_price(L) for L in (2, 3, 5, 8, 10, 12, 15, 20)})
report("old: by upgrades owned", "old")
report("new: by depth", "depth")
report("new: by depth", "depth", markup=6)  # (a markup for a 2nd buy in one shop: hardly matters - not used)
