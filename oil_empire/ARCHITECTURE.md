# PETROLEUM EMPIRE — Architecture

> 1.1: `scripts/empire/profile.gd` (nickname, avatar, journal), `boosts.gd` (bonuses, daily gift) and `ledger.gd` (finance report) are pure rule classes like the rest. Home (`screens/game_screen.gd`) is a full-screen `WorldWindow` with a top bar, dock and drawer; all other screens share `components/screen_bar.gd`. `ui/profile/` holds the profile, level, finance, history and bonus sheets; `ui/empire/` the stage journey (`stage_cutscene.gd`), `unlock_banner.gd` and `guide_overlay.gd`. The save format stays v5: missing blocks get defaults.

Godot 4.7 · GDScript · GL Compatibility renderer · portrait 720×1280 reference (stretch `canvas_items`, aspect `expand`).

## Layering

```
┌──────────────────────────── Presentation (scripts/ui) ───────────────────────────┐
│ main.gd (root, navigation, toasts, back button, safe area)                        │
│ screens/  MainMenuScreen · GameScreen · MissionsScreen · SettingsScreen           │
│ components/ ResourceCounter · UpgradeCard · MissionCard · ConfirmDialog ·         │
│             InfoDialog · Toast · UIFx                                             │
│ garage/   GarageView (isometric scene) · Iso (projection & primitives)            │
│ ui_theme.gd (palette, type scale, Theme + type variations)                        │
└───────────────▲─────────────── signals ───────────────┬──────── action calls ────┘
                │                                       ▼
┌──────────────────────────── Services (autoloads) ─────────────────────────────────┐
│ GameManager  — owns GameConfig + GameState, fixed-step loop, actions, signals     │
│ SaveManager  — atomic/verified/backed-up persistence                              │
│ LocalizationManager — active language, runtime switching                          │
│ Settings     — player preferences (separate from progress)                        │
│ AudioManager — plays; buses are in default_bus_layout.tres (not at run time)      │
│ AnalyticsManager — consent-gated, allow-listed events, pluggable backend          │
└───────────────▲───────────────────────────────────────┬───────────────────────────┘
                │ pure function calls                    │
┌──────────────────────────── Domain (pure, RefCounted, unit-tested) ───────────────┐
│ core/       GameConfig (data loading + validation) · GameState (plain data)       │
│ economy/    Economy   (prices, purchases, sales, sanitizing, formulas)            │
│ economy/    Staff     (attendant wages + auto-restock)                            │
│ progression/Upgrades  (cost, prerequisites, purchase, effect aggregation)         │
│ progression/Missions  (tutorial + achievements, claim-once rewards)               │
│ progression/Daily     (daily set per local day, baseline progress)                │
│ progression/Progression (stages, unlock conditions, features)                     │
│ progression/Conditions  (shared condition evaluation)                             │
│ production/ Stations  (steady-state gas stations, upgrades, purchases)            │
│ production/ Industry  (oil fields, wells, crude storage, refinery, market sales)  │
│ production/ Logistics (trucks, delivery queue, own supply, contracts, regions)    │
│ progression/Research  (tree, one project at a time, modifiers)                    │
│ progression/Prestige  (Reputation, run reset, run-scoped stage requirements)      │
│ production/ GarageSim (deterministic customer/dispenser simulation)               │
│ production/ OfflineProgress (closed-form time away, clock-tamper guards)          │
│ systems/    SaveCodec (envelope, checksum, versions, migrations) · NumberFormat   │
└───────────────────────────────────────────────────────────────────────────────────┘
                ▲
                │ JSON
          data/ economy/garage.json · upgrades/garage_upgrades.json · missions/*.json
                · progression/stages.json · stations/stations.json · industry/industry.json
                · logistics/logistics.json · research/research.json
                · localization/strings.csv
```

Rules:
* Domain classes never touch nodes, signals, files (except `GameConfig` reading `res://data`) or the clock. All take `(state, config, …)` explicitly → deterministic and testable headless.
* UI never mutates `GameState`; it calls `GameManager` actions and listens to its signals.
* Balance numbers live only in `data/`. Strings live only in `strings.csv`.
* Autoloads are limited to true global services (6 as of Phase 2).

## Mapping to the specified managers

| Spec manager | Implementation | Status |
|---|---|---|
| GameManager | `GameManager` autoload | ✅ |
| EconomyManager | `Economy` (pure) driven by `GameManager` | ✅ (single-currency) |
| ProductionManager | `GarageSim` (first production module) | ✅ garage only; modules for wells/refinery in Phase 4 |
| UpgradeManager | `Upgrades` (pure) + `UpgradeCard` | ✅ |
| SaveManager | `SaveManager` autoload + `SaveCodec` | ✅ |
| LocalizationManager | `LocalizationManager` autoload | ✅ |
| OfflineManager | `OfflineProgress` (pure) driven by `GameManager` | ✅ (garage) |
| MissionManager | `Missions` (pure) + `MissionCard` / `MissionsScreen` | ✅ tutorial; daily missions in Phase 3 |
| AnalyticsManager | `AnalyticsManager` autoload | ✅ layer; no provider until Phase 6 |
| ProgressionManager | `Progression` + `Conditions` (pure), `StageCard` | ✅ stages 1–2 |
| AchievementManager | `Missions` (achievements share the claim store) | ✅ |
| ProductionManager (stations) | `Stations` (pure) + `StationsScreen` | ✅ stage 2 |
| ProductionManager (oil, refinery) | `Industry` (pure, step-based; offline runs it in 1-min steps) + `IndustryScreen` | ✅ stages 3–4 |
| Logistics | `Logistics` (pure, step-based; offline steps stations + industry + fleet together, 10 s) + `LogisticsPanel` | ✅ stage 5 |
| ResearchManager | `Research` (pure) + `CompanyScreen` | ✅ |
| PrestigeManager | `Prestige` (pure) + `CompanyScreen` + `ConfirmDialog`; `GameManager.activate_prestige` archives the save first | ✅ |
| (market) | `Market` (pure): your price, rivals, commodity prices, crude traders; `PricingCard`, `ExchangeCard`, `PriceChart` | ✅ 0.7 |

**1.0 systems** live in `scripts/empire/` as pure static classes over `(state, cfg)`; their numbers and lists are in `data/empire/*.json`, so new cities, products, objects, staff roles, perks, events and companies are data, not code. `Bonuses.collect(state, cfg)` sums every percentage effect (research, Legacy, levels, perks, staff, events, weather, brand, cities) into `cfg.mod(stat)`; nothing else applies a bonus. Pages are built from `LiveBox` (built once, `live()` closures refresh the values). See `docs/PLAN_1.0.md` for the decisions and what is prepared for 1.1–2.0.

**Modifiers.** Research and Reputation bonuses are summed by `Research.modifiers(state, cfg)` and stored on the config with `GameConfig.set_modifiers()`; the pure modules read them with `cfg.mod(stat)`. `GameManager.refresh_modifiers()` recomputes them whenever a game starts or loads, research completes, a prestige happens, the player changes the fuel price, or the market clock crosses a price period. `Market.modifiers()` adds `price_ratio`, `demand` and `market_crude/gasoline/diesel` to the same dictionary. Offline credit swaps in `Market.average_modifiers()` for the absence, then restores them.
| ResearchManager / PrestigeManager | — | Phase 5 |
| (levels, perks, story) | `Player`, `Perks`, `Advisor` + `LevelUpDialog`, `SkillsPage`, `LockInfo`, `IntroOverlay` | ✅ 1.0 |
| (people) | `Personnel` + `StaffPage`, `StaffCards` | ✅ 1.0 |
| (cafe, service area) | `Cafe`, `Sites` + `ServiceBox`, `CafePanel`, `ServiceLot` (3D) | ✅ 1.0 |
| (cities) | `Cities` + `MapScreen`, `WorldMap`, `CityPanel` | ✅ 1.0 |
| (living world) | `Clockwork` (time, weather), `Events` + `WorldSky`, `EventDialog` | ✅ 1.0 |
| (rivals, M&A) | `Companies`, `Deals`, `Finance`, `Brand` + `MarketPage`, `DealSheet`, `BrandPage` | ✅ 1.0 |
| (overview) | `Business` (enterprises, total profit, chain, capitalization) + `EnterprisesPage`, `ChainCard` | ✅ 1.0 |
| AdsManager / BillingManager | — | Phase 6 |
| (audio) | `AudioManager` autoload | ✅ |

New managers will follow the same split: pure rules class + (only if global) a thin autoload facade.

## Design system (`scripts/ui/`)

| Part | Where |
|---|---|
| Colours, fonts, text sizes, button variations | `ui_theme.gd` (`SECTION` = colour of each tab) |
| Volumetric boxes: gradient, lip, rim, gloss, shadow | `ui_skin.gd` |
| Cards | `components/game_card.gd`: `paper` (cream), `glass` (dark, coloured), `tint` |
| Illustrations and state badges | `components/art_panel.gd`, pictures in `assets/art/` |
| Building blocks | `components/ui_kit.gd`: `art_head`, `section`, `plaque`, `grid`, `tabs` |

Button colours have meanings: Buy green, Accent orange, Gold reward, Violet rare resource, Danger red, Ghost slate. Illustrations are rendered from the game's own models by `tools/art/render_models.tscn`; icons by `tools/art/gen_icons_3d.py`.

## Monetization (`scripts/monetization/`)

Interfaces and rules without any SDK, see `docs/MONETIZATION.md`.

## 3D world (`scripts/ui/world/`)

Presentation only: it reads `GameManager.state` and listens to its signals, never changes game state.

| Part | Role |
|---|---|
| `WorldHub` (SubViewport, created by `main.gd`) | Owns the one World3D: environment, sun, ground, road, decoration, life; runs every actor; `refresh()` re-syncs locations on purchases. `VIEWS` lists camera presets. |
| `WorldWindow` (Control) | A screen's window onto the world: its own SubViewport sharing the hub's World3D, an isometric orthographic camera on a preset, sideways pan, floating texts. |
| `GarageLot`, `StationsArea`, `IndustryArea`, `FleetArea` | One per location: `sync(celebrate)` rebuilds what changed (popping it in), `tick(dt)` animates. `FleetArea.truck_place()` computes a truck's position from its logistics state. |
| `Actors` | Moving things: `Vehicle` (path following), `Walker` (people/animals), `Flyer` (birds), `Drifter` (clouds), `Pop`, `Burst`, `Coin`, `Puff`. |
| `Kit`, `Toon` | Models from primitive meshes and the cartoon palette/materials. `Kit.baked(key, builder)` merges a model into one vertex-coloured mesh shared by key; static decoration is merged into 30 m chunks. |

`ServiceLot` plans visits from `Sites.flow` (`visit_interval`), so the traffic at a site is a sample of its real customers; `STAFF_AT` places hired roles. Sounds of a place play only while its view is active.

### The land (2.1)
`Land` (rules) keeps `state.land = {owned: [plot], on: {building: plot}}`; `data/empire/land.json` holds the plots. Positions come only from that file: `ServiceLot.center(plot)`, `plot_size`, `lane_z`. A new enterprise needs an entry in `sites.json` (with `plot` size and either customers or `mods`), a feature in `levels.json`, a row in `ServiceLot.KINDS` (spots, people, sound), a model in `ServiceKit.site`, an icon and strings; nothing else changes. `Highway` owns the motorway: `build` (static), `way_in` / `way_out` (routes of customers) and `tick` (passing traffic, only around `hub.focus_x`). `WorldHub._keep_distance` holds back a vehicle with another one close ahead.

`WorldWindow` views with `z` and `zoom` pan freely and zoom; `focus_on` keeps a plot in the uncovered part of the screen.

## Decisions (2.0)

`Corporation`, `Offers`, `Season`, `StationManagers`, `Investments` are static rule classes over `(state, cfg)`. A strategy, an offer or a technology changes the game only through `Bonuses.collect`. `Investments.options` recomputes profit with the purchase made, so its figures cannot drift from the simulation; each row carries the `GameManager` action that buys it.

Input: `TouchScroll` (vertical) and `WorldWindow` (horizontal) both watch input before the GUI; each yields when the swipe goes the other way.

## Simulation

* `GameManager._process` accumulates real time (each frame capped at 0.5 s) and advances `GarageSim.step` in fixed 0.1 s steps.
* `GarageSim.step` splits each step at customer-arrival instants, so results are independent of step size (tested: 0.1 s vs 0.5 s steps give identical results).
* Each step is bounded (`MAX_ITERATIONS = 64` events) → no infinite loops even with corrupt config or huge deltas.
* The simulation is deterministic (demand follows a configured pattern, no RNG), which keeps saves reproducible and allows a closed-form offline calculation in Phase 2.
* Each tick runs `Staff.step` (wage, auto-restock) before `GarageSim.step`.
* Time away: `GameManager` compares the wall clock with `GameState.last_active_unix` every frame and on load; gaps go to `OfflineProgress` (closed form) instead of being simulated. A real absence is saved immediately after it is credited, so a crash or reload cannot pay it twice. `GameManager.clock` is injectable for tests.
* `step()` returns events (`arrived`, `service_started`, `served`, `lost`) that `GameManager` re-emits as signals; `GarageView` animates cars purely from these events and can rebuild itself from state (`reconcile()`).

## Persistence

Save file `user://oil_empire_save.json`:

```json
{ "format": "oil_empire_save", "version": 1, "saved_at": 1797873980,
  "checksum": "<sha256 of payload>", "payload": "{\"state\": {...}}" }
```

* **Write:** `.tmp` → read back & verify → copy valid main → `.bak` → rename `.tmp` over main. The main save is never missing or half-written.
* **Load:** main → backup → new game. A damaged main is quarantined as `.corrupt-<time>` (never deleted). A save from a *newer* version blocks all writes (`writes_blocked`) so an old build cannot destroy it.
* **Migrations:** `SaveCodec.default_migrations()` maps `version → Callable(dict) -> dict`; applied in sequence. Version 1 is the first released format (no migrations yet; the chain is tested with injected migrations).
* **When:** after every upgrade, every 30 s, on `APPLICATION_PAUSED`, `APPLICATION_FOCUS_OUT`, window close and quit from the menu. Nothing is ever saved before a game is loaded/started (`GameManager.booted`), so a blank state can't overwrite real progress.
* New game / reset archives the previous save as `…before-new-game-<time>` first.
* Settings (`user://settings.cfg`) are stored separately and survive resets.

## Localization

`data/localization/strings.csv` (`keys,en,ru`) is imported by Godot into `strings.en.translation` / `strings.ru.translation`, registered in `project.godot`. Static labels use keys directly (Godot auto-translates); formatted text uses `tr(key).format({...})` and refreshes on `NOTIFICATION_TRANSLATION_CHANGED`, so switching language needs no restart. Tests check: every key has EN+RU, placeholders match, every key referenced in code/data exists.

## Testing

`tests/run_tests.sh` → `godot --headless res://tests/test_runner.tscn`. Minimal in-house runner (`TestCase` base, `test_*` methods, `await` supported, exit code 0/1). Suites: unit (economy, upgrades, garage simulation, game state, save codec, number format, localization) and integration (SaveManager on disk, GameManager flow, UI flow pressing real buttons). `tools/screenshot.tscn` renders the real UI under Xvfb for visual checks.

## Folder structure

```
oil_empire/
  project.godot           scenes/main.tscn
  scripts/{core,economy,production,progression,systems,monetization,analytics,ui}
  data/{economy,buildings,upgrades,research,missions,localization}
  assets/{sprites,icons,animations,audio}
  addons/                 (empty — AdMob/Billing plugins in Phase 6)
  tests/{framework,unit,integration}
  tools/                  (dev-only, excluded from release export)
  docs/screenshots/
```
