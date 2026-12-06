#!/usr/bin/env python3
# tools/economy_sim.py - Monte Carlo of a story run's coins (8 holes) and what
# they buy at the stand, to set Run.PROP_PRICES / interest (levelgen/run.lua).
# The income model follows src/scoring.lua (pot), levelgen/run.lua (coins
# hanging in each hole, surprises) and src/chaos.lua; how well a player plays
# and how many coins they pick up are guesses (PROFILES). Run: python3 tools/economy_sim.py
import random, statistics as st, sys
LEVEL_COINS = [4,4,4,5,5,6,7,8]          # coins hanging in hole i
PROFILES = {   # strokes - par distribution, share of hanging coins picked up
  "weak":    ({1:.3,2:.3,3:.25,4:.15}, .3),
  "average": ({-1:.15,0:.35,1:.3,2:.2}, .5),
  "good":    ({-2:.1,-1:.35,0:.35,1:.2}, .7),
}
def pick(d):
    r=random.random()
    for k,p in d.items():
        r-=p
        if r<=0: return k
    return k
def hole_income(i, prof, interest_on):
    diff, rate = PROFILES[prof]
    d = pick(diff)
    pot = max(2, 10 + 5*(-d))
    if random.random() < .02: pot += 10           # hole in one
    if random.random() < .07: pot *= 2            # golden hole
    n = LEVEL_COINS[i]*(3 if random.random()<.08 else 1)
    gold = sum(random.random()<rate for _ in range(n))
    if random.random() < .3: gold += random.randint(3,8)   # barrel chain bonus
    if random.random() < .15: gold += random.randint(3,8)  # gold ore
    return pot + gold
def run(prof, prices, interest, holes=8, policy="greedy"):
    coins, props, maxball, log = 0, 0, 0, []
    for i in range(holes):
        if interest: coins += min(interest[1], coins // interest[0])
        coins += hole_income(i, prof, interest)
        if i == holes-1: break                     # no stand after the last hole
        # the stand: buy while affordable (greedy), or keep 30 for the interest (saver)
        while props < len(prices) and coins >= prices[props]:
            if policy=="saver" and interest and coins - prices[props] < 30 and i < holes-3: break
            coins -= prices[props]; props += 1
        log.append(props)
    return props, log, coins
def report(name, prices, interest, policy="greedy", N=4000):
    print(f"\n== {name}  prices {prices}  interest {interest}  ({policy})")
    for prof in PROFILES:
        res=[run(prof,prices,interest,policy=policy) for _ in range(N)]
        fin=[r[0] for r in res]
        at3=[r[1][2] for r in res]; at5=[r[1][4] for r in res]
        four=sum(1 for r in res if r[0]>=4)/N
        left=st.mean(r[2] for r in res)
        print(f"  {prof:8s} properties after hole 3 {st.mean(at3):.1f}, after 5 {st.mean(at5):.1f}, at the end {st.mean(fin):.1f}  | 4+: {four*100:3.0f} %  | coins left {left:.0f}")
random.seed(1)
FREE=None
# today: one free pick per hole (7 stands) -> 7 props regardless of skill
print("before: one free card after every hole -> 7 properties at the end for everyone (+ the shop)")
report("flat 20", [20]*8, None)
report("rising A", [10,20,35,55,80,110,140,170], None)
report("rising B (the game)", [12,22,34,48,64,82,102,124], None)
report("rising B + interest (tried, dropped: too hard to explain)", [12,22,34,48,64,82,102,124], (10,5))

# A second ball (a new body): after which hole can a player who saves for it
# first afford it? (a ball body has a flat price)
def first_ball(prof, price, holes=8):
    coins = 0
    for i in range(holes - 1):
        coins += hole_income(i, prof, None)
        if coins >= price: return i + 1
    return None
print("\n== a second ball: the hole after which it is affordable (saving for it)")
for price in (15, 25, 35, 45):
    row = []
    for prof in PROFILES:
        hs = [first_ball(prof, price) for _ in range(4000)]
        after1 = sum(1 for h in hs if h == 1) / len(hs)
        ok = [h for h in hs if h]
        row.append(f"{prof} {st.mean(ok):.1f} (after hole 1: {after1*100:3.0f} %)")
    print(f"  price {price:3d}: " + ",  ".join(row))
