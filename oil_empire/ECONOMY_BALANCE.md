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
| Fuel dispenser | $40 | ×1.18 | +25 % pump rate | 6 (Phase 1 cap) | — |
| Storage tank | $60 | ×1.22 | +50 L capacity | 20 | Dispenser Lv 1 |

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

## Pending balance work
* Customer traffic upgrade & employee automation (Phase 2) — recompute the table above.
* Offline earnings: closed-form using the same throughput model, capped at 8 h and by tank contents/auto-purchase budget.
* Later stages: crude (bbl) → refinery ratios, logistics capacity, research multipliers, prestige Reputation curve.
