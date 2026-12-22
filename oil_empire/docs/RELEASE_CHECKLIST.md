# Release checklist: 1.1.0

Checked on 2026-12-22. "Test" means an automated test on the real screens or rules (346 of 346 pass, 34 files). "Browser" means the web build in Chromium emulating a Pixel 7. "Screens" means rendered pictures looked at by eye.

| Item | Result | How it was checked |
|---|---|---|
| First launch | pass | Browser: menu, profile, story, lesson, home |
| Create a profile | pass | Test; browser: nickname typed through the page's keyboard field |
| Nickname rules (3–16, Latin, Cyrillic, bad characters) | pass | Test |
| All 15 avatars | pass | Test chooses each one; screens |
| Profile saved, restored | pass | Test; browser reload |
| Edit profile, once-a-day nickname rule | pass | Test |
| Home | pass | Test; screens by day and night, in four kinds of weather |
| All menus, tabs and locks | pass | Test, both languages |
| Buttons | pass, not exhaustive | Tests press the buttons of the main flows, not every button in every state |
| Upgrade cards and statuses | pass | Test |
| Levels and XP | pass | Test: every level pays once |
| Economy | pass | Test: shown profit equals earned profit; bot: 8.5 h, no dead end, no negative cash |
| Unlocks and announcements | pass | Test |
| Rewards, daily gift, boosts | pass | Test: paid once |
| Story and stage journeys | pass | Test; screens |
| Cafe, service area, stations, industry, logistics, cities | pass | Test |
| Late game: foreign countries, big rivals | partly | Rules tested; no full playthrough |
| Time away | pass | Test: limits, clock changes, no double credit |
| Saves: backup, damage, migration from old versions | pass | Test |
| Sounds load and are used | pass | Test |
| Sounds heard by a person | **not checked** | no audio device here |
| Layout 720×1280, 720×1600, 960×1280 | pass | Test, both languages |
| Scrolling by finger | pass | Test; browser |
| Android bundle and APK | pass | Built; target API 36, minimum 24, only `VIBRATE` |
| Start on Android | see below | Emulator |
| Speed on a real phone | **not checked** | no phone here |
| Upload signature | **owner** | `store/PUBLISHING.md` |

## Android emulator

Not finished yet.

## Before pressing "Publish"

1. Play the test APK on two or three real phones, one of them weak: speed, sound, touch, return from background.
2. Follow `store/PUBLISHING.md`.
