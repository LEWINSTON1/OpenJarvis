# OIL EMPIRE — Development Plan

Status date: 2026-12-21 · Current phase: **Phase 1 (complete, see "Phase 1 exit report")**

## 0. Environment inspection (performed 2026-12-21)

| Item | Result |
|---|---|
| OS / CPU | Linux x86_64 cloud container, 4 cores, 15 GiB RAM |
| Disk | ~60 GB free |
| Godot | **Not pre-installed.** Downloaded official `Godot_v4.7.2-stable_linux.x86_64` from the godotengine GitHub release (verified `--version` → `4.7.2.stable.official.ed1daf0bf`). Newest tag available: `4.8-stable`. |
| JDK | OpenJDK **21.0.13** (`/usr/lib/jvm/java-21-openjdk-amd64`) |
| Gradle | **8.14.3** (`/opt/gradle`) — Godot's Android template ships its own Gradle wrapper, so this is only a fallback |
| Android SDK | **Not installed.** `dl.google.com` (SDK command-line tools, platforms, build-tools) is blocked by this environment's network policy. Android export is therefore **blocked** until the host is allowed or the build runs on a developer machine. |
| Git | 2.43.0 |
| Display | `xvfb-run` available → real (software-rendered) runs and screenshots are possible |
| Project dir | Repository `OpenJarvis` (unrelated Python project). The game lives in the self-contained sub-folder `oil_empire/` so it does not interfere with the existing code. |

## 1. Recommended dependency versions

| Dependency | Recommendation | Reason |
|---|---|---|
| Godot | **4.7.2-stable** (pin) | Newest *patch* release of a mature minor line. 4.8-stable is a fresh `.0` minor; move to 4.8.x once its first patch lands and the AdMob/Billing plugins publish 4.8 builds. |
| Renderer | GL Compatibility | Widest Android device coverage (OpenGL ES 3.0); the game is 2D, Forward+/Mobile features are not needed. |
| JDK | 17 or 21 (Temurin/OpenJDK) | Godot 4.7 Android Gradle build supports JDK 17+. JDK 21 is installed here. |
| Android SDK | cmdline-tools latest, platform-tools, build-tools **35.0.x**, platform **android-35/36**, NDK version required by the Godot export template | Google Play requires apps to target a recent API level (API 35 since Aug 2025; expect **API 36** for updates after Aug 2026 — verify in Play Console before release). |
| AdMob | **poingstudios/godot-admob-android v4.1.0** (latest tag) | Most maintained Godot 4 AdMob plugin (v2 Android plugin architecture). *Must verify* the release asset targets Godot 4.7 before integration (Phase 6). |
| Billing | **godot-sdk-integrations/godot-google-play-billing 3.3.0** (official, latest tag) | Maintained under the Godot org; wraps Play Billing Library 7+. Verify compatibility with Godot 4.7 in Phase 6. |
| Test framework | Built-in minimal runner (`tests/`) | Avoids an extra dependency (GUT) while the needs are simple; can migrate to GUT later if required. |

## 2. Phases

Every phase ends with: full test run, headless smoke run, a rendered screenshot check, README/CHANGELOG/TODO update.

### Phase 1 — Foundation & Garage ✅
- Project skeleton, folder structure, autoloads, theme, localization pipeline (EN/RU CSV).
- Data-driven config (`data/economy/garage.json`, `data/upgrades/garage_upgrades.json`).
- Pure domain modules: `GameState`, `Economy`, `Upgrades`, `GarageSim`, `SaveCodec`.
- Main menu, garage (home) screen with isometric garage, settings screen.
- Fuel purchasing, automatic customer service & sales, dispenser + tank upgrades.
- Versioned, checksummed, atomic save with backup + corruption recovery; save on pause/exit/autosave.
- Automated unit + integration + UI-flow tests.

### Phase 2 — Stage 1 completion & Offline progression ✅
- First employee (automation of fuel purchase at a threshold), customer traffic upgrade.
- `OfflineManager`: analytic (closed-form) offline simulation, 8 h cap, time-jump protection, offline summary screen.
- Audio bus layout, button/upgrade/cash SFX, ambient loop, music & SFX volume settings.
- Tutorial missions (first `MissionManager` slice).

### Phase 3 — Stage 2 Fuel Business ✅
- Multiple dispensers & tanks, additional stations (`Stations` tab), auto-purchase contracts, employees.
- `ProgressionManager` with stage unlock conditions; navigation reveals tabs as stages unlock.
- Daily missions, first achievements.

### Phase 4 — Stage 3 & 4: Oil extraction + Refinery ✅ (animations moved to the visual pass)
- `ProductionManager` with independent modules (well/pumpjack, crude storage, refinery with ratios).
- Crude (bbl, 159 L) → gasoline/diesel conversion, storage limits, input starvation.
- `Industry` tab, pumpjack & refinery animations.

### Phase 5 — Stage 5 & 6: Logistics, Research, Prestige ✅ (stage 6 extras listed in TODO.md)
- Trucks, delivery queue & contracts, regions; distribution centers.
- `ResearchManager` (tree with dependencies), `PrestigeManager` (Reputation).
- `Company` tab, long-term & prestige achievements.

### Phase 6 — Monetization & Analytics (all optional at runtime)
- `AdsManager` (AdMob rewarded only, test unit IDs, reward only on SDK `user_earned_reward`, cooldowns, offline doubling).
- `BillingManager` (Play Billing: remove forced ads, bundles, cosmetics; purchase acknowledgement; server-side verification hook).
- `AnalyticsManager` abstraction with consent gate (UMP), no PII.
- Every system must degrade gracefully when the plugin is absent (desktop, tests).

### Phase 7 — Android release
- Android SDK setup, export preset, adaptive icon, release keystore (outside Git), AAB build, target API check.
- Privacy policy, Data safety form, store listing EN/RU, screenshots.
- Performance pass on low-end device, final balance pass.

## 3. Technical risks

| Risk | Impact | Mitigation |
|---|---|---|
| Android SDK host blocked in this environment | Cannot build/verify APK/AAB here | Request `dl.google.com` access or build on a developer machine; keep export config in Git, keystore outside Git. |
| AdMob plugin lagging Godot releases (binary `.aar` + GDExtension/v2 plugin per engine version) | Integration blocked on engine upgrade | Pin engine; wrap behind `AdsManager` interface with a no-op/mock backend; integrate in its own phase; verify plugin release notes target 4.7. |
| Rewarded ad reward granted without completion / duplicated | Policy violation, economy exploit | Grant only from the SDK's reward callback; one-shot reward tokens; tests for validation. |
| Play Billing: unacknowledged purchases auto-refund after 3 days; spoofed purchases | Revenue loss / fraud | Acknowledge/consume per Billing Library rules; verify purchase token server-side (Play Developer API) before granting non-trivial entitlements. |
| UMP/GDPR consent before ads & analytics | Store rejection, legal | Use Google UMP consent flow via plugin before initializing ads; analytics consent gate. |
| Save corruption on Android process kill | Lost progress | Temp-file + verify + rename, rolling backup, corrupt-file quarantine (implemented Phase 1). |
| Device clock manipulation for offline income | Economy exploit | Cap offline duration, ignore negative deltas, track monotonic play time, flag large forward jumps (Phase 2). |
| Float precision of huge idle numbers | Display / accounting glitches | `float` (64-bit) everywhere, sanitize non-finite values, compact formatting; revisit big-number type if late-game exceeds 1e15. |
| Russian strings longer than English | Broken layouts | Wrapping labels, flexible containers, UI-flow test renders both languages. |

## Phase 1 exit report

See README.md → "Current status" and CHANGELOG.md `0.1.0`. Next phase: **Phase 2** (see TODO.md).
