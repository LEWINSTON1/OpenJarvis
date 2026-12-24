# OIL EMPIRE — Economy & Balance

All values are in `data/` and can be tuned without code changes. Units: USD, liters (L), seconds. 1 barrel = 159 L (used from Stage 3).

## Core formulas

| Quantity | Formula | Code |
|---|---|---|
| Upgrade cost | `base_cost × growth_rate ^ current_level` (rounded to cents) | `Economy.upgrade_cost` |
| Pump rate (production) | `base_pump_rate × (1 + Σ pump_rate_bonus × level)` | `Economy.pump_rate` |
| Tank capacity | `base_tank_capacity + Σ tank_capacity_bonus_l × level` | `Economy.tank_capacity` |
| Sale profit | `quantity_sold × (selling_price − unit_cost)` | `Economy.profit` |
| Unit cost | weighted average purchase cost of fuel in the tank | `Economy.buy_fuel` |
| Fuel purchase | `floor(min(requested, free space, cash / wholesale))` whole liters | `Economy.buy_fuel` |

Invariants (enforced and tested): cash ≥ 0, 0 ≤ fuel ≤ capacity, no NaN/∞ after load, fuel sold ≤ fuel bought + starting fuel, revenue = liters × retail price, no sale without fuel in the tank.

## Stage 1 — Garage (`data/economy/garage.json`)

| Parameter | Value |
|---|---|
| Starting cash | $100 |
| Starting fuel | 120 L (of 150 L capacity) |
| Wholesale / retail price | $0.80 / $1.50 per L → margin $0.70/L (46.7 %) |
| Buy batch | 50 L ($40) |
| Customer interval | 1 every 8 s (7.5/min) |
| Demand pattern | 20, 25, 15, 30, 20, 18 L (avg 21.3 L), deterministic |
| Queue | 3 waiting (+1 at the pump); further arrivals drive away |
| Pump rate | 1.5 L/s base |
| Pull-in/pay overhead | 2 s per customer |

### Upgrades (`data/upgrades/garage_upgrades.json`)

| Upgrade | Base cost | Growth | Effect / level | Max | Prerequisite |
|---|---|---|---|---|---|
| Fuel dispenser | $40 | ×1.18 | +25 % pump rate | 20 | — |
| Storage tank | $60 | ×1.22 | +50 L capacity | 20 | Dispenser Lv 1 |
| Roadside sign (traffic) | $120 | ×1.25 | +20 % arrival rate | 5 | Dispenser Lv 6 |
| Fuel attendant (employee) | $250 | — | auto-restock below 30 % of the tank; wage $3/min | 1 | Tank Lv 1 |

### Throughput model (steady state, tank never empty)

Service time = 2 s + 21.3 L / pump rate; customers/min = 60 / max(service time, 8 s).

| Dispenser Lv | Pump L/s | Service s | Customers/min | Revenue/min | Gross profit/min | Next cost | Spent so far |
|---|---|---|---|---|---|---|---|
| 0 | 1.50 | 16.2 | 3.70 | $118 | $55 | $40.00 | $0 |
| 1 | 1.88 | 13.4 | 4.49 | $144 | $67 | $47.20 | $40 |
| 2 | 2.25 | 11.5 | 5.23 | $167 | $78 | $55.70 | $87 |
| 3 | 2.62 | 10.1 | 5.92 | $190 | $89 | $65.72 | $143 |
| 4 | 3.00 | 9.1 | 6.59 | $211 | $98 | $77.55 | $209 |
| 5 | 3.38 | 8.3 | 7.21 | $231 | $108 | $91.51 | $286 |
| 6 | 3.75 | 7.7 | 7.50 (cap) | $240 | $112 | — | $378 |

Observations:
* First upgrade is affordable immediately ($100 start), pays back in ≈3–4 min — a fast first "win".
* From level 6 the **arrival rate** (7.5/min), not the pump, is the bottleneck. Levels beyond 6 would give zero gain, so the dispenser is capped at 6 until Phase 2 adds the *customer traffic* upgrade that raises the arrival rate. This prevents "dead" purchases.
* A 150 L tank lasts ≈1.9 min at level 0 and ≈0.9 min at level 6. Manual restocking is the intended Stage 1 pressure; the **first employee** (auto-purchase, Phase 2) and tank upgrades relieve it. This also creates the natural reason to progress.
* Session target for Stage 1 → Stage 2 transition (Phase 2/3 tuning): ~20–30 min of active play.

### Phase 2: traffic and dispenser together

Arrival interval = 8 s / (1 + 0.2 × sign level). The two upgrades take turns as the bottleneck, so a player who alternates them always gets a gain:

| Dispenser | Sign | Pump L/s | Service s | Arrival every | Customers/min | Gross profit/min |
|---|---|---|---|---|---|---|
| 0 | 0 | 1.50 | 16.2 | 8.0 s | 3.70 | $55 |
| 6 | 0 | 3.75 | 7.7 | 8.0 s | 7.50 | $112 |
| 6 | 1 | 3.75 | 7.7 | 6.7 s | 7.80 | $117 |
| 9 | 1 | 4.88 | 6.4 | 6.7 s | 9.00 | $134 |
| 12 | 2 | 6.00 | 5.6 | 5.7 s | 10.50 | $157 |
| 15 | 3 | 7.12 | 5.0 | 5.0 s | 12.00 | $179 |
| 18 | 4 | 8.25 | 4.6 | 4.4 s | 13.08 | $195 |
| 20 | 5 | 9.00 | 4.4 | 4.0 s | 13.73 | $205 |

* The sign unlocks at dispenser Lv 6, exactly where arrivals become the limit.
* Even at dispenser Lv 19 with the sign maxed, service (4.47 s) is still slower than arrivals (4.0 s), so no dispenser level is "dead" (checked by `test_shipped_balance_caps_match_bottlenecks`).
* A fully upgraded garage earns ≈ 3.7× the starting profit; Stage 2 (more stations) takes over from there.

### Fuel attendant
* $250 (≈ 2–3 min of income when it unlocks), wage $3/min ≈ 3–5 % of gross profit at that stage — cheap convenience; its real value is that the garage keeps selling while the player is away.
* Wage is an operating expense paid every tick. If cash runs out the attendant stops working (no debt, cash never negative).

### Offline earnings (`garage.json → offline`)
* Credited in closed form with the same throughput model; capped at **8 h**; absences shorter than 60 s are not reported (gaps over 5 s while running, e.g. a frozen browser tab, are credited silently).
* Phase 1 of the calculation sells the fuel in the tank. Without an attendant sales stop there (150 L ≈ $105 margin), which is the incentive to hire. With one, phase 2 buys fuel at wholesale and pays wages while cash allows.
* Clock protection: time is measured from the latest time the game has ever seen; a clock set back gives nothing, and set-back-then-forward cannot pay the same hours twice.
* Checked against the step simulation: within 5 % over 1 hour (`test_offline_matches_live_simulation`).

### Tutorial missions (`data/missions/tutorial.json`)
10 missions, $20 → $500, total $1,380. They lead through every Stage 1 action in order (buy fuel → serve → upgrade → tank → hire → sign) and pay roughly one upgrade each.

## Stage 2 — Fuel Business (`data/stations/stations.json`)

Opens at $4,000 lifetime sales + dispenser Lv 6, costs $1,000 (≈ 8–10 min of a Lv-6 garage). Stations buy at the garage wholesale price ($0.80/L).

| Station | Price | Pumps | Pump L/s | Arrival every | Avg fill | Retail | Costs/min | Net profit/min | Payback |
|---|---|---|---|---|---|---|---|---|---|
| Roadside | $2,500 | 2 | 2.5 | 6.0 s | 30 L | $1.50 | $10 + $5/pump | $154 | 16 min |
| Highway | $10,000 | 3 | 3.0 | 4.0 s | 40 L | $1.60 | $25 + $8/pump | $315 | 32 min |
| City | $50,000 | 4 | 4.0 | 2.0 s | 30 L | $1.70 | $50 + $10/pump | $558 | 90 min |

Model: customers/s = min(1/interval, pumps / (2.5 s + fill / pump rate)). Upgrades (cost = station price × factor × growth^level):

| Upgrade | Effect / level | Max | Factor | Growth |
|---|---|---|---|---|
| Extra pump | +1 pump (6 total max) | 4 | 0.6 | ×1.6 |
| Fast pumps | +20 % pump rate | 15 | 0.15 | ×1.2 |
| Advertising | +20 % arrivals | 10 | 0.2 | ×1.3 |
| Storage | +50 % tank | 8 | 0.1 | ×1.25 |

Pumps/speed and advertising take turns as the bottleneck (like the garage's dispenser and sign). Each upgrade row shows the profit change, in red when zero or negative (e.g. a pump added while arrivals are the limit costs $5/min more and earns nothing). Fully upgraded: Roadside ≈ $590/min, Highway ≈ $1,370/min, City ≈ $2,110/min.

### Daily missions (`data/missions/daily.json`)
3 of 5 templates per day; stage 1 targets ≈ 10–15 min of play for $50–80 each, stage 2 ≈ $400–600.

### Achievements (`data/missions/achievements.json`)
11 goals, $250 → $20,000; the larger ones mark milestones of stage 2 (3 stations, $1M sales).

## Stages 3–4 — Oil and refinery (`data/industry/industry.json`)

Stage 3 opens at 2 stations + $60K sales and costs $10,000; stage 4 at 3,000 bbl produced + 4 wells, $30,000.
1 barrel = 159 L. Market: crude $50/bbl, gasoline $0.75/L, diesel $0.80/L (bulk, below the $0.80 stations pay).

| Field | Price | Wells | First well | Next well | bbl/min per well (Lv 0) | Running cost per well | First well net/min | Payback |
|---|---|---|---|---|---|---|---|---|
| Prairie | $15,000 | 4 | $4,000 | ×1.5 | 3.0 | $15/min | $135 | 30 min |
| Desert | $90,000 | 6 | $16,000 | ×1.45 | 7.5 | $30/min | $345 | 46 min |
| Offshore | $400,000 | 8 | $60,000 | ×1.4 | 18.0 | $70/min | $830 | 72 min |

Pumpjack: +25 % output per level (10 levels), cost = well cost × 0.3 × 1.35^level. Crude storage: 400 bbl + 400 per level ($3,000 × 1.5^level).

**Refinery** ($45,000): 15 bbl/min, 45 % gasoline + 30 % diesel → $91.80 of products per barrel ($41.80 more than crude), $80/min running cost. With the full Prairie field (13.5 bbl/min) it adds ≈ $484/min (payback ≈ 93 min). Upgrades: capacity +25 % ($13.5K × 1.4^lv, 12 levels), efficiency +1.25 pt yield up to 95 % ($11.3K × 1.5^lv), product tanks +50 % ($4.5K × 1.3^lv). Capacity beyond the crude supply earns nothing and is shown in red, so the player alternates wells and refinery.

## Stages 5–6 — Logistics, research, prestige (`data/logistics/logistics.json`, `data/research/research.json`)

Market prices changed in 0.5.0: gasoline $0.62/L, diesel $0.68/L (refined value $76.80/bbl, +$26.80 over crude), refinery $30K. With the Prairie field (13.5 bbl/min) the refinery adds ≈ $280/min (payback ≈ 107 min).

**Trucks**: $20,000 × 1.35^n, 3,000 L, $20/min, 10 s loading + 60 s each way to a station (×1.5 / ×2 / ×3 for North / Coast / Capital). Depot: 2 trucks + 2 per level ($40K × 2^lv, 4 levels → 10 trucks). Upgrades: tank +25 % ($15K × 1.5^lv, 8 levels), engine +15 % speed ($12K × 1.5^lv, 8 levels).

**Own supply**: a station supplied by truck pays no wholesale ($0.80/L); the refinery gives up $0.62/L at the market, so each liter is worth $0.18 more. A Highway station (≈ 7.6 L/s) gains ≈ $80/min; one truck (3,000 L per ≈ 130 s round trip ≈ 23 L/s) can serve 2–3 stations.

**Contracts**: 3,000–12,000 L, gasoline $1.00/L or diesel $1.10/L × (1 + region bonus 0 / 10 / 25 %), 20–50 min (more for farther regions), +15 % bonus for the whole volume. Diesel to the Capital: $1.375/L vs $0.68 at the market, +$0.70/L; a truck makes ≈ 3,000 L per 370 s → ≈ $320/min per truck after its running cost.

**Research**: 12 projects, $50K–$1M, 5–60 min each (≈ $3.06M and ≈ 4.3 h for everything).

**Prestige**: Reputation = floor(10 × √(run revenue / $5M)); +2 % to all sales prices per point. Stage 6 needs $5M revenue this run, so the first sale gives at least 10 points (+20 %). $20M → 20 points, $45M → 30.

Estimated pace (not play-tested): ≈ $3–5K/min of income in stage 5 → stage 6 after ≈ 15–25 h of play including offline time.

## Market — prices, rivals, oil exchange (`data/economy/market.json`)

**Your price.** One price level r for the network (0.70–1.50, 2 % steps). Garage price = $1.50 × r, station price = type price × r (both × research/Reputation bonuses).

**Customers.** demand = clamp((A / r)^2.5, 0.25, 2.0), where A is the rivals' average price level. Arrival intervals are divided by demand (garage and stations).

- When customers are the limit, profit per minute ∝ r^−2.5 × (price − cost), highest at price = 2.5/1.5 × cost: $1.33 for the garage ($0.80 fuel), r ≈ 0.89. At the standard price profit is within about 2 % of that, so the default stays sound.
- When pumps are the limit (a queue), more customers cannot be served: raising the price earns more. This is the intended decision.
- Stations on own supply pay no wholesale: lower prices sell more of your own fuel. Their pumps cap the gain, and the fuel has a market value at the refinery.

**Rivals.** Each rival's level = base × (1 + 0.05·sin(2πk/20) + swing·noise(seed, k)), k = 3-minute period; bases 0.95 / 1.00 / 1.05 average exactly 1, so period 0 is the standard market.

**Commodities.** Bulk price = standard × (1 + swing·(0.65·sin(2πk/cycle) + 0.35·noise)), k = 2-minute period; crude ±18 %, products ±14 %.

**Traders.** Quotes are market × (1 + bias ± swing·noise), per trader, per period. Bids include the Reputation bonus. Each trader takes or sells 60–300 bbl per period (lots of 50 bbl).

- Arbitrage between traders is possible but small and capped by those limits.
- The gain is real cash, but only the profit counts toward revenue stats and Reputation (a purchase credit offsets resale revenue).

**Offline.** The garage and stations use the time-weighted average demand. Industry uses the average commodity prices.

## Version 1.0 (`data/empire/*.json`)
* **Levels:** XP to reach level L = 14·(L−1)² + 50·(L−1). XP is derived from lifetime statistics (e.g. 10·revenue^0.4) plus rewards.
* **Rival companies:** a rival sells at most what its stations can pump, like the player. They grow from 5–7 stations to 13–16 and then level off at about $20–25K profit a minute.
* **Company prices:** the profit shown before a purchase is what the player's own objects would add, at the player's prices and next to what the player already has there. A test buys all ten companies and compares.

### Measured pace (`tools/balance_bot.tscn`)
A simple bot that always plays, claims everything and buys the best payback (no offline time, no price tuning):

| Play time | Level | Stage | Profit/min |
|---|---|---|---|
| 0:06 | 5 | 1 | $200 |
| 0:23 | 6 | 2 | $225 |
| 2:00 | 10 | 3 | $1.1K |
| 3:33 | 15 | 3 | $5.9K |
| 4:14 | 17 | 4 | $11K |
| 5:01 | 19 | 5 | $16K |
| 6:37 | 23 | 6 | $38K |
| 8:05 | 27 | 6 | $82K |

Longest gap between two purchases: 17–20 minutes. The balance never went negative. Foreign countries and the purchase of the three big rivals were not reached in the 8.5 simulated hours.

### 1.1.0
* Highway station $10,000 (was $15,000); stage 3 asks for $45,000 of sales (was $60,000). The bot (8.5 h of play) reaches stage 3 at 1:24, stage 4 at 3:44, stage 5 at 4:33, stage 6 at 6:22 and level 30 at 8:27, with 51 enterprises and $139K a minute at the end. Its longest wait between purchases is 22 minutes, at 3:10.
* Stage rewards (first time only): 40 XP + 1 gold barrel (stage 2), 80 + 1, 120 + 2, 180 + 2, 300 + 3 (stage 6).
* Boosts (1 gold barrel each, only while the game is open): sales +50 % 10 min, customers +40 % 10 min, oil +60 % 15 min; at most one hour ahead.
* Daily gift: cash is 0.5–1.0 of the next level's cash reward.

### 2.0.0
Bot, 7 h of active play. It ignores strategies, station managers, daily offers and the season, so a player who uses them is faster.

| | 1.3.0 | 2.0.0 |
|---|---|---|
| Stage 2 | 0:12 | 0:13 |
| Stage 3 | 1:22 | 0:55 |
| Stage 4 | 3:34 | 3:09 |
| Stage 5 | 4:20 | 4:11 |
| Stage 6 | 5:58 | 6:01 |
| Profit/min at 1:00 | $468 | $858 |
| Profit/min at 3:30 | $9.5K | $7.7K |
| Profit/min at 7:00 | $75K | $88K |

The slow stretch before stage 3 is half an hour shorter; the end of the seven hours is unchanged. The longest wait between purchases is still about 20 minutes (at 2:48).

### 2.1.0
Land: $600 to $320,000 a plot (`data/empire/land.json`). The cost of an enterprise in every comparison ("Where to invest", Mark's advice) includes the land it still needs. Bot, 7 h: stage 3 at 0:55, stage 4 at 3:09, stage 5 at 4:11, stage 6 at 6:02, $89K a minute at 7:00, longest wait 20 minutes. The pace is the one of 2.0.0: the price of land and the effects of the new enterprises balance out.
