# OIL EMPIRE — TODO

## Phase 1 — Foundation & Garage ✅ (2026-12-21)
- [x] Environment inspection, dependency recommendations, plan/architecture/balance docs
- [x] Project skeleton, folder structure, 4 autoloads, theme
- [x] Data-driven config with validation
- [x] Garage simulation (customers, queue, dispenser, tank), fuel purchasing, sales
- [x] Upgrades: dispenser speed, storage tank (with prerequisite)
- [x] Main menu, garage home screen (isometric), settings screen
- [x] EN/RU localization with runtime switching
- [x] Versioned, checksummed, atomic save with backup, corruption quarantine, migrations, autosave
- [x] Automated tests (67) + screenshot tool

## Phase 2 — Stage 1 completion & offline ✅ (2026-12-22)
- [x] Fuel attendant: auto-restocks below 30 % of the tank, wage as operating expense
- [x] Roadside sign (customer traffic); dispenser cap raised to 20 (no dead levels)
- [x] Offline earnings: closed form, 8 h cap, clock-tamper guards, summary screen, silent credit for short gaps
- [x] Audio: Music/SFX buses, original generated SFX/music/ambience, volume sliders (0 = mute)
- [x] 10 tutorial missions, Missions tab with badge, claim-once rewards stored in the save
- [x] Analytics layer: consent (off by default), allow-listed events, no free text, no provider yet
- [x] Vibration on taps (Android, optional setting)
- [x] Save format v2 with v1 → v2 migration; 113 automated tests

## Phase 3 — Stage 2 Fuel Business ✅ (2026-12-22)
- [x] ProgressionManager (`Progression`): data-driven stages, unlock conditions + cost, tabs appear progressively
- [x] Gas stations with several pumps, tanks, automatic fuel purchases, operating costs (Stations tab)
- [x] Station upgrades (pumps, speed, advertising, storage)
- [x] Daily missions, achievements
- [x] Offline earnings for stations; save v3 + migration; 151 tests

## Phase 4 — Oil extraction & refinery ✅ (2026-12-22)
- [x] Stages 3–4 with unlock conditions; Industry tab
- [x] Oil fields, wells, pumpjacks, crude storage (bbl, 159 L)
- [x] Refinery: crude → gasoline + diesel, configurable yields, capacity, product storage, input starvation
- [x] Bulk market sales with auto-sell; offline credit; save v4; 180 tests
- [x] Pumpjack and refinery animations — 3D world (0.6.0)

## Phase 5 — Logistics, research, prestige ✅ (2026-12-22)
- [x] Stages 5–6; trucks, depot, fleet upgrades, delivery queue
- [x] Own supply for stations from your refinery
- [x] Delivery contracts in 3 regions
- [x] Research tree with dependencies (12 projects); prestige with Reputation; Company tab
- [x] Offline for fleet and contracts; save v5; 216 tests
- [x] Stage 6 content beyond prestige: refineries in cities, foreign countries, company acquisitions, regional markets (1.0.0)
- [x] Truck and refinery animations — 3D world (0.6.0)

## Version 1.0.0 — PETROLEUM EMPIRE ✅ (2026-12-22)
- [x] Story, levels, locks, skills, staff, cafe, service area, map, day/night, weather, events, rivals, M&A, brand, goals (`docs/PLAN_1.0.md`)
- [x] Balance bot, honest company figures, test runner fails on script errors

## Phase 6 — AdMob rewarded ads, Play Billing, consent (UMP), analytics backend (Shop tab)
## Phase 7 — Android release
- [x] SDK, presets, adaptive icon, splash, APK, unsigned AAB, store texts and pictures EN/RU, privacy policy, Data safety answers
- [ ] Owner: upload key, developer account, policy URL, test on real phones, closed test, publication (`store/PUBLISHING.md`)

## Version 1.1.0 ✅ (2026-12-22): see `CHANGELOG.md`

## Version 1.2.0 ✅ (2026-12-23): see `CHANGELOG.md`

## Version 1.3.0 ✅, 2.0.0 ✅, 2.1.0 ✅ (2026-12-24): see `CHANGELOG.md`
Open after 2.1: no free turning of buildings; own stations, oil fields and the refinery are not on the plots; vehicles crossing at the avenue may touch for a moment.
Open after 2.0: the wait of about 20 minutes near 2:50; 3D scenes for city enterprises; events of the time away use the safest answer.

## Known limitations (1.0.0)
- City enterprises, rivals and purchased companies are shown on the map and in lists, not as 3D scenes.
- "Production objects" bought with a company become objects in cities (rig, refinery, depot); they work on their own and do not feed the Industry tab's tanks.
- Pace is measured with a bot up to 8.5 h of active play (stage 6 after about 6.5 h); foreign countries and buying the big rivals are only covered by tests, not by a full playthrough.
- Rivals run in ticks of 2 minutes and use the same city demand, but have no car-by-car simulation.
- Time away: weather, events and rivals are credited in simplified form (averages).

## Known limitations carried over
- Offline earnings use the average customer (closed form), so they can differ from live play by a few percent. With an attendant, fuel left in the tank after an absence is approximate.
- Rewarded "double offline earnings" is not offered yet: it needs the AdMob plugin (Phase 6). `OfflineProgress.apply` already accepts a multiplier.
- Audio is not verified by ear: the level at the speakers is measured in Chromium, tests check buses, volumes and persistence; the browser plays sound only after the first tap.
- Vibration was not tested on a device.
- Simulation keeps running while the menu/settings are open (intended idle behaviour) but is paused when the app is closed.
- Tabs: Home, Stations, Map, Industry, Company, Missions; closed ones show a lock; Settings is the gear on Home. Research is the "Science" page of Company; the Shop tab comes with monetization (Phase 6).
- Only stations can be own-supplied with gasoline; the garage keeps buying wholesale. Diesel is used by contracts and the market only.
- Research finished during an absence takes effect from the return (offline earnings use the bonuses you had when you left).
- Contracts have no penalty for expiring (only the bonus is lost).
- Pacing of stages 5–6 is estimated from the numbers (see ECONOMY_BALANCE.md), not play-tested: reaching stage 6 should take roughly 15–25 h of play including offline time.
- Stations are not drawn as isometric scenes yet: they run on the steady-state model and are shown as cards. The garage keeps its car-by-car simulation and has a single dispenser (multiple pumps exist at stations).
- After an absence a station's tank holds about what it held before (offline buys what is sold); live play keeps it topped up. Totals agree within 2 %.
- Daily missions: moving the device clock forward brings the next day's set early (offline credit for the jump stays capped at 8 h).
- Number formatting uses "$1,234 / 12.3K" for both languages (not locale-specific grouping).
- Cars visually overlap briefly when many events happen at once (e.g. after a long frame); gameplay is unaffected.
- 3D world: performance measured on desktop OpenGL (80–230 draw calls, 70–120K triangles per screen; Company overview about 350 / 195K) and checked in Chromium phone emulation (software rendering), not on a real phone yet. Weak phones can turn off Settings → Graphics → High quality.
- Station customers in the 3D world are drawn at the station's arrival rate but are not tied one-to-one to the station simulation (stations are simulated in aggregate); garage customers are exact.
- Only up to 6 trucks are drawn (the depot holds up to 10); the rest are counted in the Fleet card.
- Trucks returning from a trip that started before the game was loaded drive back from the east.
- Tested on desktop Linux (headless + Xvfb software rendering) only; not yet on a physical Android device.
- Offline credit uses average prices over the absence (exact for linear parts, an approximation where a station runs out of fuel mid-way).
- Sound: all sounds are synthesized by `tools/gen_audio.py` and `tools/gen_music.py`; not checked on phone speakers yet.
