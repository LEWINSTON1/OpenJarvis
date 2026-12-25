# Release checklist: 2.1.1

Checked on 2026-12-24. "Test" means an automated test on the real screens or rules (409 of 409 pass, 39 files). "Browser" means the web build in Chromium emulating a Pixel 7. "Screens" means rendered pictures looked at by eye.

| Item | Result | How it was checked |
|---|---|---|
| First launch | pass | Browser: menu, profile, story, lesson, home |
| Create a profile | pass | Test; browser: tap, typing, caret, delete, Enter in the page's own field; Android emulator: screen keyboard opens, Cyrillic, caret, delete, Done |
| Keyboard on a real phone, iPhone included | **not checked** | no phone here |
| Nickname rules (3–16, Latin, Cyrillic, bad characters) | pass | Test |
| All 15 avatars | pass | Test chooses each one; screens |
| Profile saved, restored | pass | Test; browser reload |
| Edit profile, once-a-day nickname rule | pass | Test; browser: renamed through the profile |
| Achievements: never ready while the level or anything else is missing, paid once | pass | Test runs every achievement with each requirement missing; screens |
| Home | pass | Test; screens by day and night, in four kinds of weather |
| All menus, tabs and locks | pass | Test, both languages |
| Buttons | pass, not exhaustive | Tests press the buttons of the main flows, not every button in every state |
| Upgrade cards and statuses | pass | Test |
| Levels and XP | pass | Test: every level pays once |
| Economy | pass | Test: shown profit equals earned profit; bot: 7 h, stage 3 at 0:55, stage 6 at 6:02, longest wait between purchases 20 min |
| Unlocks and announcements | pass | Test |
| Rewards, daily gift, boosts | pass | Test: paid once |
| Story and stage journeys | pass | Test; screens |
| Cafe, service area, stations, industry, logistics, cities | pass | Test |
| Late game: foreign countries, big rivals | partly | Rules tested; no full playthrough |
| 2.0: corporation, strategies, investments, events, station managers, offers, streak, season, technology tree | pass | Test on the shipped data; screens in Russian |
| 2.1: start with the old garage, one pump, empty land beside the motorway | pass | Test (no land, no buildings); screens |
| 2.1: buying land: level, neighbour, money, paid once | pass | Test |
| 2.1: tap a plot, preview, build the cafe; shop and wash on chosen plots; customers come | pass | Test on the real screen; screens |
| 2.1: plots, lanes and routes do not overlap; one enterprise per plot; all 14 fit | pass | Test |
| 2.1: placement saved; 1.3.0 and 2.0 saves keep money, level, enterprises and get their land | pass | Test; a save written by the real 1.3.0 code; browser: 2.0 updated to 2.1 |
| 2.1: garage, canopy and tanks change with upgrades | pass | Screens of three stages |
| 2.1: pan, zoom, remembered camera | pass | Test; browser with emulated one- and two-finger touches |
| 2.1: cost of the picture | measured | 290 to 550 draw calls, 0.2 to 0.37 M triangles with shadows; half the triangles in the economical graphics setting; frame rate on a phone **not checked** |
| 2.0: vehicles use the wash and other sites, hired people on site | pass | Screens; tests of the visit rate |
| Time away | pass | Test: limits, clock changes, no double credit |
| Saves: backup, damage, migration from old versions | pass | Test |
| New design on every main screen and window | pass | Screens in Russian, store pictures in English; browser |
| Each upgrade level of the garage and own stations shows in the world | pass | Test |
| Every icon named in the code exists | pass | Test |
| Rewarded ads, purchases | **not in the game** | Foundation only: reward once per confirmed video, tested with a stand-in provider |
| Sounds load and are used | pass | Test |
| Music and sounds reach the speakers | pass | Measured: browser −15 to −18 dB (1.2.0: silence); Android emulator: active track with signal |
| Audio switches, kept after a restart | pass | Browser, measured: music off −31 dB (ambience only), both off silence, same after reload; test |
| Sound stops in the background and returns | pass | Android emulator: player paused, then started |
| Sounds heard by a person | **not checked** | no audio device here |
| Layout 720×1280, 720×1600, 960×1280 | pass | Test, both languages |
| Scrolling by finger | pass | Test; browser |
| Android bundle and APK | pass | Built; target API 36, minimum 24, only `VIBRATE` |
| Start on Android | pass | Emulator, Android 14; see below |
| Speed on a real phone | **not checked** | no phone here |
| Upload signature | **owner** | `store/PUBLISHING.md` |

## Android emulator

Android 14, x86_64, software rendering, no hardware acceleration; the x86_64 build of the same project.

* With the ANGLE video driver (OpenGL ES 3.1): the game installs and starts, the 3D world is drawn, no shader errors. By touch: settings, language, profile, story. Going to the background writes the save and its backup; after a forced stop "Continue" is offered, the profile and money are back, and the time-away window appears on Home.
* With the emulator's old driver (SwiftShader 4.0, OpenGL ES 3.0) the engine's 3D shader does not link: "active uniforms exceed GL_MAX_FRAGMENT_UNIFORM_VECTORS (261)". A real phone with such a low limit could show the interface without the 3D world. None was tested, so check an old phone in the closed test.
* The start took 1.5 to 3 minutes there. This says nothing about a real phone.
* 1.2.0 was run again on 2026-12-23 with the ANGLE driver: menu, profile, story and Home by touch; save and backup written in the background; after a forced stop "Continue" restored the profile and money and showed the time-away window. No script or shader errors in the log. Later stages were not played there. The emulator reported its own system as not responding several times: it is that slow.

* 1.3.0 was run on 2026-12-24: nickname by the screen keyboard (a small test keyboard, because this image has none; the emulated hardware keyboard was switched off, since with one the engine keeps the screen keyboard closed), story, background and return. 1.2.0 opened the keyboard there too, so the reported fault was in the browser version.

## Before pressing "Publish"

1. Play the test APK on two or three real phones, one of them weak: speed, sound, touch, return from background.
2. Follow `store/PUBLISHING.md`.
