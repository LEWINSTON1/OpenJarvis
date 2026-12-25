# Publishing Petroleum Empire on Google Play

The game is **built, not published**. The steps below need the owner.

## 1. Upload key (once)

```bash
keytool -genkeypair -v -keystore ~/petroleum-upload.jks -alias upload -keyalg RSA -keysize 4096 -validity 10000
```

Keep the file and password outside the repository and make a backup. `.jks` and `.keystore` files are ignored by Git.

## 2. Signed bundle

```bash
export ANDROID_HOME=/path/to/android-sdk
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=~/petroleum-upload.jks
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=upload
read -rs GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD && export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD
tools/build_android.sh aab build/petroleum-empire.aab
jarsigner -verify build/petroleum-empire.aab
```

Or sign the unsigned bundle: `jarsigner -keystore ~/petroleum-upload.jks petroleum-empire-2.1.1-unsigned.aab upload`

## 3. Play Console

1. Create a developer account (one-time fee, identity check) and an app: name *Petroleum Empire*, game, free. The package `com.petroleumempire.game` cannot change after the first upload; change it in `export_presets.cfg` (both Android presets) before that if you own another domain.
2. Turn on Play App Signing (default).
3. Store listing: texts in `store/listing/`, pictures in `store/graphics/` (icon 512, banner 1024×500, eight 1080×1920 screenshots per language).
4. Privacy policy: fill the bracketed fields in `store/legal/privacy_policy.md`, put it on a public page, paste the link.
5. App content: ads **no**; app access **no restrictions**; content rating questionnaire: no violence, gambling, chat or purchases; target audience: your decision (13+ avoids the Families requirements).
6. Data safety: **no data collected, no data shared**.
7. Upload to *Internal testing* first and play on real phones. New personal developer accounts must also run a closed test before production; the Console shows the current number of testers and days.
8. Production: staged rollout.

## Permissions

| Permission | Why |
|---|---|
| `VIBRATE` | feedback on purchases; can be turned off |

No internet permission.

## Versions

| Version | Code | Contents |
|---|---|---|
| 1.1.0 | 10100 | first release candidate |
| 1.2.0 | 10200 | new look |
| 1.3.0 | 10300 | sound, keyboard, achievements; candidate for the first public release |
| 2.0.0 | 20000 | the living oil empire: corporation, decisions, events, living world |
| 2.1.0 | 20100 | the new main map: motorway, land, buildings on plots |
| 2.1.1 | 20101 | tabs open again after touches on iPhone |

Raise `version/code` and `version/name` in both Android presets and `config/version` in `project.godot` for each upload.

## Not in this version

Rewarded ads, purchases and the consent dialog they need. Adding them changes the policy, Data safety and the content answers.
