# Two Cents for Android

An Android app for the same Two Cents budget you use on iPhone, iPad and Mac. It signs
in with your Apple ID and reads and writes your budget in iCloud directly, through
CloudKit Web Services. There's no Two Cents server in between.

## What it does

- **Budget:** what's left this month, each category's spending against its limit
  (including rollover and percent-of-income limits), and who spent what.
- **Activity:** every expense in a month, by day. Tap one to change or delete it.
- **Add expense:** amount, where, category (it suggests the merchant's usual category,
  like the iPhone app), date and note.
- **Settings:** your name for the expenses you log, which budget to show if you have
  more than one, sync now and sign out.

Categories, income, bills, goals and the other planning tools are set up in the iPhone
or Mac app; Android shows their effect on the budget.

## How it reaches iCloud

Two Cents keeps its data in Core Data, which mirrors every object to a CloudKit record
(`CD_Expense`, `CD_BudgetCategory`, …, with `CD_` fields). The Android app reads and
writes those same records:

- A budget you created is in your **private** database. Once you share it, Core Data
  moves it into its own `com.apple.coredata.cloudkit.share.…` zone and shares the whole
  zone.
- A budget someone shared with you is that zone in your **shared** database. Accept the
  invite on an Apple device first; after that it shows up for your Apple ID everywhere.
- New expenses go into the budget's zone, so they're shared automatically, and Core Data
  on iPhone imports them like any other change.

`core/` is plain Kotlin (no Android) with the CloudKit client
(`cloudkit/CloudKitClient.kt`), the record mapping (`model/Model.kt`, kept in step with
`Shared/Model.swift`), the budget math (`budget/BudgetMath.kt`, a port of
`BudgetStore.summary` and `carry`) and the sync (`sync/BudgetSync.kt`). `app/` is the
Jetpack Compose app.

When the Core Data model gains an entity or attribute the Android app should use, add it
to `core/model/Model.kt` too. Android ignores fields it doesn't know, so older Android
builds keep working.

## Setup (once)

The app has two iCloud environments, each with its own API token, because a token only
works in the environment it was made in:

| Build | iCloud environment | Gradle property | CI secret |
| --- | --- | --- | --- |
| Release | Production (TestFlight and App Store data) | `twocents.cloudkitApiToken` | `CLOUDKIT_API_TOKEN` |
| Debug | Development (Debug builds from Xcode) | `twocents.cloudkitApiTokenDev` | `CLOUDKIT_API_TOKEN_DEV` |

For each environment:

1. In the [CloudKit Console](https://icloud.developer.apple.com/), open the
   `iCloud.com.bismanautomations.twocents` container, pick the environment, go to
   **Tokens & Keys** and click **New API Token**.
2. Name it (for example "Android"). Under **Sign in Callback** choose **URL Redirect**
   and enter `cloudkit-icloud.com.bismanautomations.twocents://signin`. CloudKit only
   accepts `https://` or this `cloudkit-<container>://` form.
3. Save, and copy the token.
4. Put it in `Android/local.properties` (not committed):

   ```
   twocents.cloudkitApiToken=YOUR_PRODUCTION_TOKEN
   twocents.cloudkitApiTokenDev=YOUR_DEVELOPMENT_TOKEN
   ```

   For CI, add `CLOUDKIT_API_TOKEN` as a repository secret: **Google Play** compiles it
   into the release bundle. **Build** compiles in no token, because anyone can download
   the debug APK it keeps from this public repository; that APK opens to the "no iCloud
   API token" screen. To try sign-in, build on your computer with the tokens in
   `local.properties`, or install the Google Play internal testing build.

To try the real budget without a release key, build `prodDebug`
(`./gradlew :app:assembleProdDebug`), a debug build that uses Production and its token.
(`twocents.debugUsesProduction=true` points the plain debug build at Production too.)

If Apple's page says **Authentication Error**, check the token for that environment in the
CloudKit Console: it must be made with that environment selected, its Sign in Callback
must be URL Redirect to `cloudkit-icloud.com.bismanautomations.twocents://signin`, and
Allowed Origins must not leave the app out.

## Build

```
cd Android
./gradlew :core:test          # iCloud client, sync and budget math tests
./gradlew :app:assembleDebug  # needs the Android SDK
```

Or open `Android/` in Android Studio. The **Build** workflow's Android job (the shared
`android-build.yml` in BisMan-Catholic/.github) runs the unit tests and lint, and builds a
debug APK and an unsigned release bundle, on every push and pull request that touches
`Android/`.
The version is `ckVersionName` in `gradle.properties`, the same as `MARKETING_VERSION` in
`project.yml` (the **Versions** workflow checks); CI sets the version code to the run number.

## Google Play

Publishing a release (the `vX.Y.Z` tag) runs **Google Play**, which uploads a signed release
bundle to the internal testing track as a draft. **Google Play assets**, run by hand, makes
the listing's icon, feature graphic and screenshots from a made-up budget
(`StoreScreenshotData.kt`, opened by `PlayStoreScreenshotsTest` in debug builds only) and
attaches them to the run. The release build gets its CloudKit token from the
`CLOUDKIT_API_TOKEN` secret. The setup is in [docs/RELEASING.md](../docs/RELEASING.md#android-and-google-play).

To make the screenshots on your own emulator, start one and run
`bash scripts/capture_play_store_screenshots.sh` (it needs the `android` command-line tool
from the Android SDK and Python with Pillow); `scripts/generate_play_store_graphics.py`
makes the icon and feature graphic.

## Notes

- **Sign-in:** Apple's page opens in a browser tab and sends you back with a web auth
  token. The token changes after every request; the app keeps the newest one encrypted
  with an Android Keystore key. It lasts about two weeks if you tick "Keep me signed in"
  (Apple has said less when you sign in with Face ID or Touch ID), and the app asks you
  to sign in again when it ends.
- **The callback scheme** can be claimed by another app on the phone. A verified App
  Link on an https domain (with `/.well-known/assetlinks.json`) is safer if this goes to
  the Play Store.
- **Permissions:** if you were given view-only access to a shared budget, iCloud refuses
  changes and the app says so.
