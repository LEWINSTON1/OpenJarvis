# Plan for 1.0.0 (PETROLEUM EMPIRE)

Extends the existing game; every old mechanic stays. New rule classes are
pure static functions over `(state, cfg)` like the existing ones, their
numbers live in `data/empire/*.json`, and every percentage effect goes
through one place, `Bonuses.collect()`, into `GameConfig.mod(stat)`.

| Step | Content | Rules | UI |
|---|---|---|---|
| 1 | Levels/XP, locks, level-up window, perks, intro, Mark | `Player`, `Perks`, `Advisor` | Home level card, lock cards, roadmap, Company > Skills |
| 2 | Staff | `Personnel` | Company > Staff |
| 3 | Cafe and service-area objects | `Cafe`, `Sites` | Home > Service area, Cafe screen |
| 4 | Map, cities, land, city enterprises | `Cities` | Map tab |
| 5 | Day/night, weather, events with decisions | `Clockwork`, `Events` | Home world strip, 3D light and weather |
| 6 | Rival companies, M&A, negotiations, loans, reputation, brand | `Companies`, `Deals`, `Finance`, `Brand` | Company > Deals, Brand |
| 7 | Production chain, weekly tasks, long-term goals, eras, offline report | `Business`, `Daily` (weekly scope) | Industry, Missions, Home |
| 8 | Names, version, balance, tests, docs, web build | | Settings |

## Decisions
- **Stages vs levels.** The six business stages remain (they are investments
  the player pays for) and each now also needs a player level. New systems
  open by level only. Players of old saves keep everything a stage gave them.
- **Five eras** of the specification are goals on top of that, derived from
  what the company owns (`data/empire/levels.json`, `eras`).
- **XP is derived** from the lifetime statistics plus rewards, so it cannot be
  counted twice, works offline and gives old saves a fair level at once.
- **"Reputation"** is now the company's 0-100 rating. The permanent prestige
  points that used to carry that name are shown as **Legacy**.
- **Save format** stays at version 5: every new block has defaults, so older
  saves load unchanged.
- `application/config/name` stays "OIL EMPIRE" because Godot derives the save
  folder from it; only the shown title changes.

## Prepared for later versions
- 1.1 new cities / cafe products / objects: add entries to `cities.json`,
  `cafe.json`, `sites.json`.
- 1.2 fuels and chains: `Business.chain()` returns the chain as data.
- 1.3 shares and credit: `Finance` (loans) and company stakes in `Companies`.
- 1.4 countries: cities carry a `country`; international ones a trade bonus.
