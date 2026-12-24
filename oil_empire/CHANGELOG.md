# Changelog — OIL EMPIRE

All notable changes are documented here. Format: [Keep a Changelog](https://keepachangelog.com/), versions: SemVer.

## [2.1.1] — 2026-12-24

### Fixed
- **Tabs on Home stopped opening after the first one** in browsers that number every touch anew (iPhone). The pinch zoom missed the finger lifted while a drawer opened and took every later touch for a second finger.

## [2.1.0] — 2026-12-24 — The land beside the motorway

### Added
- **A new main map.** A six-lane motorway with a central barrier, crash rails, lamps, sign gantries, billboards, slip roads and a bridge runs behind the garage. Cars, vans, lorries, tankers and coaches keep their lanes and speeds. Customers really leave the motorway, refuel and drive back onto it.
- **Land.** 16 plots in four rows south of the garage. Each has a size, a price, a level and a neighbour that must be yours first. A plot is wild, then on sale, then a building site, then an enterprise with its drive, lamps, parking and hedge.
- **Building by touch.** Tap a plot: what fits, prices, expected income, required levels; the chosen building stands there see-through until you confirm. Standing enterprises can move to another free plot for free.
- **Seven enterprises:** rest zone, warehouse, head office, restaurant, dispatch centre, tank farm, shipping terminal. The restaurant and terminal earn from customers; the rest zone, warehouse, head office, dispatch centre and tank farm help the whole company while staffed (`data/empire/sites.json`).
- The garage starts old and patched, is renovated after 9 upgrades and modern after 24; larger canopy at pump level 12, more tanks at tank levels 8 and 16.
- Free camera on Home: drag in any direction, pinch or wheel to zoom, a button for the wide view and back. The place is remembered. While a plot's menu is open the camera keeps the plot in sight.
- Drivers may go on to the cafe, shop or restaurant after refuelling. Vehicles keep their distance.

### Changed
- An up-swipe on the picture moves the map; near the lower edge it still opens the drawer.
- A new enterprise costs its price plus the land when no free plot fits.
- Saves move to format 7. Older saves keep everything and get the land under their buildings for free.

## [2.0.0] — 2026-12-24 — The living oil empire

### Added
- **The company as a corporation:** levels, credit rating (C to AAA), place among the rivals, assets, employees, net profit, growth chart and ranking. Four strategies change how the whole company works.
- **"Where to invest":** every purchase on sale compared by how fast it pays back, taken from the same formulas as the simulation. The map has modes for profit, rivals and investments.
- **Events with options:** 22 events at the station, in the business and on the oil market, each with choices whose price and effect are shown first. Events also happen while the game is closed, with their safest answer.
- **Station managers:** hire one per station; they bring customers and, if allowed, upgrade the station with at most a quarter of the cash.
- **Technology tree:** 26 projects in five branches: fuel, logistics, production, management, brand.
- **Reasons to come back:** days in a row, three offers a day for game money, seasonal tasks with a chest.
- **Production chain:** profit of every link and where the chain loses money.
- Two cities (a motorway junction and a transport hub), the roles operator and mechanic, an emblem built from shape, symbol and two colours.
- **Living world:** vehicles turn in from the road, use the wash (through the tunnel), shop, workshop, chargers, lorry park and hotel, and drive on; how many depends on the customers really served. Mechanic, operator, manager and station managers walk on the site once hired. Road traffic follows demand. A tour bus and a festival are seen when you accept them.
- Sounds of their own for the wash, workshop, lorries, cafe, pumpjacks, refinery, events and corporation levels.
- Mark names the largest loss in the chain and the best purchase you can afford.

### Changed
- Stage 3 asks for $30,000 of sales (was $45,000), stage 4 for 3 wells (was 4), the highway station costs $7,000 (was $10,000).
- "New enterprise" slides in above the bottom bar and no longer covers tabs.
- Saves move to format 6; older saves are converted and keep everything.

### Fixed
- Savings on salaries, building and supplies were shown as an increase.
- Staff loaded from a save could lose the pay-rise value.

## [1.3.0] — 2026-12-24 — Sound, keyboard, honest achievements

### Fixed
- **No sound in the browser.** The music and effects buses were added at run time; the engine's web version then loses the link from the master bus to the speakers. The buses now come from `default_bus_layout.tres`.
- **No keyboard for the nickname in the browser.** The engine focuses its own hidden field a moment after the touch, and phones open the keyboard only during the touch. The page now holds a real text field exactly over the drawn one (`tools/web/pe_page.js`).
- **Achievements that could not be claimed looked claimable.** Undone cards showed a "Claim" button and no level. One rule (`Missions.status`) now decides between locked, in progress, waiting for a level, ready and claimed.
- Music stops in the background and comes back with the game.

### Added
- New original music: a day theme and a calmer night theme, written for phone speakers, playing from the title screen on; new road ambience.
- New sounds: money spent, building, experience, achievement, reward, window open and close, notice, avatar choice.
- Switches for music and for effects next to the three volume sliders.
- Achievement cards list every requirement ("Level 10, now 6", "Enterprises 3 / 3") and jump when they become ready; ready ones come first. New: First Business Empire, Full Chain.
- The amount spent floats up at every purchase; the portrait turns over when an avatar is chosen.
- Under the nickname Home shows by turns the stage and what the next level opens.

### Changed
- Music volume of old saves goes from the former default 50% to 70% once; a volume set by the player stays.

## [1.2.0] — 2026-12-23 — New look

Candidate for the first public release.

### Added
- **New visual identity:** navy glass, cream paper and coloured plates instead of white cards; every section has its own colour and its own kind of card (tickets, medals, staff passes, enterprise files, a road of levels, a pipeline, a skill board). Glossy raised buttons with a meaning per colour: green buys, orange acts, gold rewards, violet spends rare things, red dismisses.
- 39 illustrations rendered from the game's own 3D models and 76 icons with volume, all original.
- New bottom bar with large icons, a raised medallion for the open section and locks on closed ones.
- World map drawn anew: islands, city models, roads with trucks, clouds.
- Every upgrade level now shows in the world: more dispensers, lamps, flags, tanks on your stations; a scaffold with a crane at every purchase.
- Offline report with the sum counting up.
- Foundation for rewarded ads, store purchases and seasonal events (`docs/MONETIZATION.md`). Nothing of it is visible: no provider is connected.

### Changed
- All windows, cards, menu, welcome screen and settings redesigned. Rules, prices and saves are unchanged.
- Level 50 title is now Petroleum Empire Founder.

### Fixed
- Industry screen was wider than the display.
- The announcement of a new enterprise covered open windows; notices covered window titles.

## [1.1.0] — 2026-12-22 — Studio update

### Added
- **Player profile:** welcome screen with a required nickname (3–16 letters, digits, space, `_ - .`, Latin and Cyrillic) and 15 original avatars; profile screen with statistics; editing (avatar any time, nickname once a day). Portrait and nickname appear on Home, in the title bar, level-up window, notices, history, reports and Mark's lines.
- **Full-screen Home:** the 3D station fills the screen; pins show what can be bought or needs care; pages Upgrades, Fuel, Territory, Business slide up from below. Empty land is green, lots for sale carry a sign.
- **Stage journeys:** clouds close, the camera moves to the new place, Mark explains it, the stage reward (XP, gold barrels) is paid once.
- **Interactive lesson** with Mark that waits for the real action, can be skipped and repeated from Settings.
- **Level progression** screen, animated level-up with the new title; **finance report** by line of business; **history** of the last 80 events.
- **Daily gift** (circle of seven) and three **temporary bonuses** for gold barrels.
- Announcement for every new kind of enterprise; rewards fly to the top bar; balance counts up smoothly with the amount shown.
- Upgrade cards show level, next value, profit gained per minute, payback time and why something cannot be bought.
- Master volume; sounds for journeys, level-up and new enterprises. Privacy policy inside the game.
- Android: adaptive and monochrome icon, splash, bundle preset, `tools/build_android.sh`; store texts, screenshots and banner in `store/`.

### Changed
- One orange title bar on all screens; Settings moved from the tabs to the gear on Home, so the six tabs are larger.
- Highway station $15,000 → $10,000, stage 3 needs $45,000 of sales instead of $60,000: the bot no longer saves for 24 minutes with nothing to do.
- The world under an open window is not redrawn.

### Fixed
- The browser build could not open the phone's keyboard.
- The garage sold its fuel while a new player was still choosing a nickname and listening to the story.

## [1.0.0] — 2026-12-22 — PETROLEUM EMPIRE

### Added
- **Story:** Mark, the former owner, sells you the garage once, on the first start, and becomes your first manager: avatar, advice, hints about problems and affordable upgrades; trained to level 5 he can become regional director.
- **Player level** with XP, titles, a "NEW LEVEL!" window, cash, skill points, gold barrels every 5 levels and a permanent price bonus. Systems open by level; closed tabs and features show a lock with what is needed. "Road to the empire" lists everything and the five chapters.
- **Skills:** 24 perks in three branches (Business, Production, Logistics) with links, prerequisites and exact percentages.
- **Staff:** manager, engineer, accountant, logistician, regional manager, production director, and barista, cashier, cook, administrator for the cafe; each with a name, face, talent, wage, experience and training.
- **Cafe** by the garage: 5 sizes that look different, 9 products with your own prices, 9 ingredients, auto-restock for a fee, queues and lost guests.
- **Service area:** shop, car wash, truck park, service centre, truckers' hotel, EV chargers; each with workers, levels and income, standing in the 3D world. New garage upgrades: parking, modern equipment, automatic checkout.
- **World map:** ten cities of six types in two parts of the world, each with population, demand, competition, land and fuel prices; buy land and build stations, cafes, warehouses, depots, rigs, refineries, terminals, offices.
- **Living world:** morning, day, evening, night, seven kinds of weather with visuals; they change demand, cafe taste and delivery speed. Game time speed in Settings.
- **Events** with a duration and real effects, some with a decision.
- **Rival companies** (Blue Fuel, Rocket Gas, Sunny Petrol) with capital, debts and staff that open stations, change prices, buy trucks, take contracts, react to you, and offer partnership or their business when you dominate.
- **Buying companies:** seven small ones and the three rivals; cash, loan or shares of 25 %; talks with offers, counter-offers and trade-ins. Debts come along.
- **Reputation and brand:** six parts make the 0–100 rating; name, logo and colour repaint your buildings and trucks.
- Company tab with every enterprise, fuel chain in Industry, weekly tasks, long-term goals, a fuller "While you were away" window, About window with the version.
- `tools/balance_bot.tscn`, `tools/screenshot_empire.tscn`.

### Changed
- The game's title is PETROLEUM EMPIRE. The save folder keeps its old name, so progress stays.
- The permanent bonus for selling the company is now called **Legacy**; "Reputation" is the company's rating.
- Stages 2–6 also need a player level. Older saves keep every stage they had and get a level from their statistics.

### Fixed
- The profit shown for a company on sale was up to four times what the buyer got; rivals sold more fuel than their pumps could handle.
- A test that broke off with a script error counted as passed; the runner now fails it.
- Pages rebuilt while their own button was being handled.

## [0.7.0] — 2026-12-22 — Fuel prices, rivals, oil exchange, refuelling bubble, new music

### Added
- **Refuelling bubble.** A round bubble over every car being filled, with a green ring that closes as the fuel goes in. At the garage it shows the real fill (liters pumped ÷ liters wanted), so the dispenser upgrade makes it close faster; at stations it runs for the station's real service time (faster with its pump speed upgrade).
- **Your fuel price** (Home → Fuel price, from stage 1): − / + in 2 % steps between 70 % and 150 % of the standard price; applies to the garage and every station. Shows the price per liter, the effect on customers, and the margin per liter. "Match the rivals' average" button.
- **Rival companies** (Blue Falcon Fuel, Rocket Gas, Sunny Petrol — fictional): each sets its own price and changes it every 3 minutes of play; the card shows their prices, whether they went up or down, and a dot telling whether you are cheaper. Customers compare: demand = (rivals' average ÷ your price)^2.5, between ×0.25 and ×2.
- **Moving oil prices:** crude, gasoline and diesel bulk prices change every 2 minutes (±14–18 %); the Industry stock list shows each price's last change.
- **Oil exchange** (Industry, stage 3+): a price chart of crude and three trading companies (North Star Trading, Gulf Barrel Co., Steppe Oil — fictional) that buy your crude or sell you theirs at their own quotes, a limited amount each period. Green marks a quote better than the market. Buy cheap crude for your refinery, sell when they pay more.
- All prices are pure functions of the game clock, so they are the same after a reload; time away is credited with the time-weighted average of the prices.
- **Audio:** a new cheerful music loop (marimba melody, bouncy bass, light drums; replaces the calm loop), birds in the background ambience, and new sounds: a pump bell when a car is full (on Home), a horn when a fuel truck leaves (Industry/Company), a pop when something new appears in the world, coins for sales and trades.
- 24 tests (253 total): market rules, trades and their limits, save/load, offline averaging, the price card and exchange buttons on real screens, the bubble's fill, and that every sound the code plays exists.

### Changed
- Reselling crude bought from a trader counts toward revenue goals and Reputation only for the gain over its cost (buying and reselling cannot farm them).

### Fixed
- Selling oil played no sound (the code asked for a "coins" sound that did not exist).

## [0.6.0] — 2026-12-22 — Visual pass: a living 3D cartoon world

### Added
- **One 3D world for the whole company** (`scripts/ui/world/`): a road running through the gas station plots, the garage, the truck depot, the oil fields, the refinery and the sea, in a bright low-poly cartoon style (toon lighting, soft shadows). Every model is original, built from Godot's primitive meshes (`Kit`), and merged per model into one mesh with vertex colours, so a frame costs about 80–230 draw calls.
- **Every screen looks at it**: Home (the garage), Stations (the station plots), Industry (fields and refinery), Company (the whole empire from above) and the main menu. A sideways swipe moves the view along the road; up/down swipes still scroll the screen.
- **The world mirrors the game**:
  - customer cars at the garage follow the simulation exactly (arrive, queue, fill up with fuel running through the hose, pay with a coin and a "+$" text, leave or give up);
  - garage upgrades show: the tank grows, the pump island gets a canopy and then a big branded roof with lights, a roadside billboard grows with customer traffic, the hired attendant walks by the pump;
  - each owned station appears on its plot with its real number of pumps; customers drive in at the station's real arrival rate; plots for sale have a sign;
  - every well is a pumpjack (offshore ones on platforms at sea) that rocks only while the wells really produce; crude tanks follow storage; the refinery burns its flare and smokes while refining; before it is built its lot is a construction site with a turning crane;
  - every fuel truck is where the logistics state says: parked at the depot, loading at the refinery, driving to a station, out east to a contract client, back home.
- **Life**: passing traffic in both directions, pedestrians, dogs, cows and sheep grazing, chickens, ducks on the pond, birds flying in flocks, drifting clouds with their shadows, a turning windmill, trees, flowers and houses.
- **Effects**: purchases pop in with a springy bounce and confetti; sales hop out as gold coins with a floating amount.
- **Cartoon UI**: rounded Nunito font (SIL Open Font License, `assets/fonts/`), brighter palette, chunky buttons with a darker lip that sink when pressed, cards with a soft lip, tinted resource counters, an orange outlined logo.
- **Settings → Graphics → High quality** (on by default): turning it off removes shadows and edge smoothing for slow phones.
- 8 tests for the world (229 total): plots, pumps, wells, refinery, pumpjacks that stop without production, truck positions along their route, sideways pan vs. scroll, the graphics setting, and that passing cars do not pile up.

### Removed
- The flat 2D garage drawing (`scripts/ui/garage/`), replaced by the 3D world (same behaviour, now in 3D).

## [0.5.1] — 2026-12-22 — Finger scrolling

### Fixed
- **Screens could not be scrolled with a finger** on phones (reported on Home and Missions): Godot's drag-to-scroll only receives touches that pass through the content, and every card and button stops them, so only the thin side margins scrolled. New `TouchScroll` container (used by all six screens) watches input before the GUI: a swipe that starts anywhere — on a card, a label or a button — scrolls, with a short fling; a tap (or a tap that moves less than 14 px) still presses the button; a swipe over a button never presses it and does not leave it drawn as pressed. An open dialog keeps the screen beneath still.
- Home: the garage scene now scrolls together with the cards, so a swipe on the picture works too and the cards get more room.
- Checked with real touch events in phone emulation (Pixel 7) and with 5 new tests that send real input events through a phone-sized viewport (221 tests).

## [0.5.0] — 2026-12-22 — Phase 5: Logistics, research, prestige (stages 5–6)

### Added
- **Stage 5 "Logistics"** (100,000 L gasoline refined + 3 stations, $100K) and **stage 6 "Oil Empire"** ($5M revenue this run + 100,000 L delivered by truck, $500K).
- **Fleet** (`data/logistics/logistics.json`, `Logistics`), in the Industry tab:
  - Fuel trucks ($20K, ×1.35 each; 3,000 L; 10 s loading + 60 s each way to a station; $20/min). Depot (2 trucks, +2 per level), upgrades for tank size and engine.
  - First-come delivery queue; each truck card shows what it carries, where and how long it takes.
  - **Own supply**: a switch on every station card. Own-supply stations get gasoline from your refinery by truck and pay no wholesale price; auto-sell keeps one truckload per truck in the refinery tanks.
  - Cargo that cannot be delivered (tank filled meanwhile, contract expired) returns to the refinery; if its tank is full, it is sold to the bulk market. Nothing is created or lost.
- **Delivery contracts** in three regions (North, Coast, Capital: farther = longer trips, higher prices): 3 offers (same on every device), up to 2 active, paid per delivered liter plus a 15 % bonus for the whole volume in time; expired contracts pay nothing more.
- **Research** (`data/research/research.json`, `Research`): 12 projects with dependencies (customers, station prices, well output, refinery capacity, truck speed and capacity, running costs, contract prices, +4 h offline time). One at a time, paid up front, runs on game time and offline. Kept on prestige.
- **Prestige** (`Prestige`, Company tab, stage 6): "Sell the company" for Reputation = floor(10 × √(revenue this run / $5M)); each point adds +2 % to every sales price, forever. The confirmation lists exactly what is reset and what is kept; the save is archived before the sale. Stage requirements count from the start of the current run.
- **Company tab**: Reputation, the sale card and the research tree.
- Offline earnings include trucks and contracts (stations, industry and fleet stepped together in 10-second steps; matches live play within 2 %).
- 7 achievements, analytics events `first_truck`, `research_completed`, `prestige_activated`.
- Save format v5 with a v4 → v5 migration.
- 36 new tests (216 total).

### Changed
- Balance: bulk gasoline $0.62/L (was $0.75), diesel $0.68/L (was $0.80), refinery $30K (was $45K), so supplying your own stations is worth more than selling to the market.
- Navigation: up to 6 tabs share the width equally with smaller labels; a test checks that no label is cut in either language.
- Timers read "46 s", "10 min", "2 min 05 s".

### Fixed
- With 6 tabs the navigation bar was wider than the screen (748 px in English, 865 px in Russian): every screen became wider than the display and buttons on the right were cut off. Found on screenshots.

## [0.4.0] — 2026-12-22 — Phase 4: Oil extraction and refinery (stages 3–4)

### Added
- **Stage 3 "Oil Extraction"** (2 stations + $60K sales, $10,000) and **stage 4 "Refinery"** (3,000 bbl produced + 4 wells, $30,000).
- **Industry tab** (appears with stage 3), driven by `data/industry/industry.json` and the pure `Industry` module:
  - Oil fields: Prairie ($15K, 4 wells), Desert ($90K, 6 wells, 2.5× output), Offshore ($400K, 8 wells, 6×); each needs the previous one.
  - Wells with pumpjack levels (+25 % per level, 10 levels) and running costs; crude storage in barrels (400 bbl, +400 per level). A full storage stops the wells.
  - Refinery ($45K): 15 bbl/min, 45 % gasoline + 30 % diesel per barrel (159 L), product tanks, running costs. Upgrades: capacity, efficiency (yield up to 95 %, ratio kept), product tanks. Capacity above the crude supply is shown in red.
  - Bulk market prices for crude ($50/bbl), gasoline ($0.75/L) and diesel ($0.80/L); auto-sell switch and a Sell button per product. Auto-sell keeps 2 minutes of crude for the refinery.
  - Statuses: working, storage full, no crude, no cash (a part that cannot pay its running cost stops; cash never goes negative).
- Offline earnings include the oil industry (same step function in one-minute steps, matches live play within 0.1 %); the offline report shows oil revenue separately.
- Home statistics show crude in storage and crude produced from stage 3.
- 6 achievements, daily mission targets for stages 3–4, analytics events `first_oil_well` and `first_refinery`.
- Save format v4 with a v3 → v4 migration.
- 29 new tests (180 total).

### Changed
- The offline report's "Station costs" row is now "Running costs" (it includes wells and the refinery).

## [0.3.0] — 2026-12-22 — Phase 3: Stage 2 Fuel Business

### Added
- **Business stages** (`data/progression/stages.json`, `Progression`): stage 2 "Fuel Business" opens at $4,000 sales revenue + dispenser Lv 6, for $1,000. Home shows a card with the requirements and their progress. Tabs appear with their stage (Stations from stage 2).
- **Gas stations** (`data/stations/stations.json`, `Stations`): Roadside ($2,500), Highway ($15,000) and City ($50,000), each needing the previous one. 2–4 pumps (up to 6), automatic fuel purchases at wholesale, operating costs per minute. A station that cannot pay its costs closes for the moment ("No cash"); cash never goes negative.
- Station upgrades: extra pump, fast pumps, advertising (traffic), storage. Each shows its effect on the station's profit per minute, in red when it would not help.
- **Daily missions**: 3 per day from 5 templates, targets and rewards by stage, reset at local midnight, claim once per day, protected against clock changes.
- **Achievements**: 11 long-term goals (revenue, customers, liters, stage, stations, upgrades, daily missions), announced when reached, reward claimed once.
- Missions tab: Daily / Getting started / Achievements sections; finished tutorial moves to the bottom.
- Offline earnings include stations (shared cash, closed form per business unit).
- Save format v3 with a v2 → v3 migration.
- 38 new tests (151 total).

### Changed
- `OfflineProgress` uses one two-phase calculation for the garage and every station.
- Lifetime profit in stats is net of wages and station costs.

## [0.2.0] — 2026-12-22 — Phase 2: Stage 1 completion & offline

### Added
- **Fuel attendant** (first employee, $250): restocks the tank below 30 %, paid $3/min; stops working when unpaid, never causes debt.
- **Roadside sign** upgrade: +20 % customer arrivals per level (5 levels), unlocks at dispenser Lv 6.
- **Offline earnings**: closed-form calculation, 8 h cap, summary screen ("Welcome back!"), clock-tamper protection, saved right after crediting. Gaps over 5 s while running (frozen browser tab, background) are credited silently.
- **Tutorial missions**: 10 missions with cash rewards, Missions tab with a badge, current goal on the home screen. Rewards can be claimed once.
- **Audio**: `AudioManager` with Music and SFX buses; original synthesized click, cash, pour, upgrade, reward and error sounds, music loop and road ambience (`tools/gen_audio.py`).
- Settings: music and effects volume, vibration, analytics consent.
- `AnalyticsManager`: consent-gated (off by default), allow-listed events, identifier-only parameters, pluggable backend; no data leaves the device in this version.
- Save format v2 with a v1 → v2 migration (old saves load and are credited for time away since they were saved).
- 45 new tests (113 total), including an offline-vs-live comparison and UI tests for missions, hiring, offline dialog and settings.

### Changed
- Dispenser level cap raised from 6 to 20 (useful together with the sign).
- Business stats show wages paid; lifetime profit is net of wages.

### Fixed
- Found by tests during development: offline formula paid wages that could not have been afforded; missing `COMMON_OK` translation.

## [0.1.1] — 2026-12-22 — Browser build

### Added
- Web export preset (no threads) and `tools/build_web.sh`, which packs the engine binaries into a script file so the game runs on hosts that only serve text files.
- Test that every EN/RU character exists in the built-in font (the browser has no system font fallback).

### Fixed
- "→" in upgrade effects showed as a box in the browser; replaced with "›".
- Upgrade requirement showed "Lv. 1.0" instead of "Lv. 1".

## [0.1.0] — 2026-12-21 — Phase 1: Foundation & Garage

### Added
- Godot 4.7 project (portrait, GL Compatibility), folder structure per spec.
- Autoloads: `GameManager`, `SaveManager`, `LocalizationManager`, `Settings`.
- Pure domain modules: `GameConfig`, `GameState`, `Economy`, `Upgrades`, `GarageSim`, `SaveCodec`, `NumberFormat`.
- Data files: `data/economy/garage.json`, `data/upgrades/garage_upgrades.json`, `data/localization/strings.csv` (EN/RU).
- Main menu, garage home screen with procedural isometric scene and car animations, settings screen.
- Fuel purchasing, automatic customer service and sales, dispenser and tank upgrades.
- Save system: versioned envelope, SHA-256 checksum, temp-verify-rename writes, rolling backup, corrupt-file quarantine, newer-version write protection, migration chain, autosave/pause/exit saves, archive before new game.
- Reusable UI components: resource counter, upgrade card, confirmation dialog, toast; theme with type variations.
- Original SVG icons and app icon.
- Test runner + 67 automated tests (unit, integration, UI flow); screenshot tool.
- Docs: development plan, architecture, economy balance, TODO.

### Balance
- Starting fuel raised from 60 L to 120 L after testing showed the tank ran dry in < 1 minute.
- Dispenser upgrade capped at level 6 in Phase 1 (beyond it, arrivals — not pumping — limit sales).
