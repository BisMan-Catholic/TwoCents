# Releasing Two Cents

## One-time setup

### 1. Organization setup

The App Store Connect API key, the `ASC_*` and `APPLE_TEAM_ID` organization secrets, the `xcode-27` runner and the `app-store` approval environment are set up once for every BisMan Catholic app. See **One-time setup** in [BisMan-Catholic/.github](https://github.com/BisMan-Catholic/.github#one-time-setup).

### 2. CloudKit production schema

TestFlight and App Store builds use the **Production** CloudKit environment, which only has record types that were deployed from Development. That includes the system `cloudkit.share` type, which Development only gets once a share has been saved. Without it, inviting a spouse fails with *"Cannot create new type cloudkit.share in production schema"*.

1. Connect your iPhone to your Mac, unlock it, and run:
   ```sh
   TEAM_ID=YOUR_TEAM_ID scripts/setup-cloudkit-schema.sh
   ```
   This builds and installs a Debug copy and launches it in schema setup mode. That mode uses a throwaway store, creates every record type plus a temporary share, then cleans up. The script then opens the CloudKit Console.
2. In the console, go to **Development → Deploy Schema Changes… → Deploy**.
3. Reinstall Two Cents from TestFlight, since the script replaced it with the Debug copy.

Do this again whenever the data model changes. A Debug build's **Settings → Developer → Initialize CloudKit Schema** does the same thing from inside the app.

## Data model changes

The Core Data model is defined in code in `Shared/Model.swift` and versioned (`BudgetModel.v1`, `BudgetModel.v2`, `BudgetModel.shared` = v3 for 1.2). To change it:

1. Add a new version in `make(version:)`. Only *add* optional or defaulted attributes, entities and relationships; never rename or remove anything (CloudKit Production can't drop fields).
2. Add a migration stage in `PersistenceController.stagedMigrationManager()`.
3. Run `scripts/setup-cloudkit-schema.sh`, then deploy the CloudKit schema to Production **before** shipping the build.

If a store ever fails to migrate, the app deletes the local copy and downloads everything from iCloud again.

**1.2 adds model version 3** (Income, Goal, GoalContribution, and new category and expense fields, including the receipt image, which syncs as an asset). Before releasing 1.2, run the Debug build's **Initialize CloudKit Schema** (or `scripts/setup-cloudkit-schema.sh`) and deploy the schema to Production, the same as for 1.1.

**1.3 adds model version 4** (Expense.paymentCard and excludeFromBudget, Income.externalID). Deploy the CloudKit schema again before releasing 1.3.

**1.4 adds model version 5** (PaySchedule and Debt record types; new fields on Household, BudgetCategory, Expense, RecurringBill, Goal and GoalContribution). Initialize the CloudKit schema from a 1.4 Debug build and deploy it to Production before releasing 1.4, or 1.3 and older devices won't see the new data and 1.4 devices can't save it.

**1.4 also adds model version 6** (MerchantRule.displayName, for merchant names). Version 5 shipped to TestFlight first, so it stays as its own migration stage. Initialize the CloudKit schema again from a Debug build that has version 6 and deploy it before releasing 1.4.

**1.5 adds model version 7** (the PurchaseCheck record type and Household.purchaseCheckCents, for Purchase Check). Initialize the CloudKit schema from a 1.5 Debug build and deploy it to Production before releasing 1.5. If other 1.5 features change the model too, they go in the same version 7 as long as no 1.5 build has reached TestFlight testers.

## Apple Card import (FinanceKit)

The Apple Card import uses FinanceKit, which needs a managed entitlement from Apple:

- Apple grants it only to **organization** developer accounts. The **Account Holder** requests it at <https://developer.apple.com/contact/request/financekit/>.
- Without the entitlement, any FinanceKit call crashes the app. So the code in `App/AppleCardImport.swift` only compiles when the `FINANCEKIT` Swift flag is set. Release builds leave it out, and Settings shows no Apple Card section. CI sets the flag so the code keeps building.

Once Apple approves the request for the app's bundle ID:

1. In `project.yml`, add to the TwoCents target's `entitlements.properties`:
   `com.apple.developer.financekit: [financial-data]`
2. In the same target's `settings.base`, add:
   `SWIFT_ACTIVE_COMPILATION_CONDITIONS: $(inherited) FINANCEKIT`
3. Run TestFlight. Settings → Apple Card appears on iPhones where Wallet has Apple Card, Apple Cash or Savings.

`NSFinancialDataUsageDescription` is already in the Info.plist.

## Platforms

- **iPhone**, with the **Apple Watch** app embedded: one archive and upload, done by the TestFlight workflow's main job.
- **Mac**: a separate archive with the same bundle ID (universal purchase), done by the workflow's `mac` job. The app record in App Store Connect needs the **macOS** platform added once (App Store Connect → the app → Add Platform → macOS).

## Shipping a version

Releases follow the shared steps in [BisMan-Catholic/.github](https://github.com/BisMan-Catholic/.github#releases):

1. On the release branch, update `MARKETING_VERSION` in `project.yml` and `ckVersionName` in `Android/gradle.properties` to the same version (the **Versions** workflow checks they match), and date the `## [X.Y.Z] - YYYY-MM-DD` section in `CHANGELOG.md`, with its link at the bottom.
2. **Merge the release branch to main.** **Draft Release** creates or refreshes the draft `vX.Y.Z`, whose notes are just that version's CHANGELOG section and a **Full Changelog** link.
3. **Review the draft and publish it.** Publishing creates the tag. **TestFlight** checks the tag against `project.yml` and the CHANGELOG, uploads the iPhone app (with the Apple Watch app inside) and the Mac app, then runs **Screenshots**. The same tag runs **Google Play**, which uploads the Android app (see below).
4. Test in TestFlight, then run **App Store Release** with the version (and the build number, if not the latest). It submits the iPhone app by default; pick **all** or **macOS** to submit the Mac app too.

Builds from a release branch before it merges: run **TestFlight** by hand from **Actions → TestFlight → Run workflow** on that branch. **Screenshots** can also be run by hand on any branch (untick **upload** to only capture them).

## Screenshots

After every TestFlight upload, the **Screenshots** workflow runs (you can also run it by hand from the Actions tab, on any branch). Its settings are in `.github/workflows/screenshots.yml`; the steps are the shared ones. It launches the app in screenshot mode (an in-memory budget with demo data, no iCloud) on the newest iPhone Pro and Pro Max simulators. `UITests/ScreenshotTests.swift` captures:

- **App:** Budget, Activity, People, Add Expense
- **iMessage:** the real Two Cents Messages views shown inside a Messages-style conversation

The images are attached to the workflow run as **app-store-screenshots-X.Y.Z**, then uploaded to App Store Connect with `fastlane upload_screenshots`, replacing the previous set. The iMessage screenshots are uploaded afterwards by the shared Screenshots workflow (`imessage-screenshots: true`), since deliver doesn't know their sizes. A screenshot problem never fails the TestFlight run. If the upload step fails (for example, fastlane doesn't support a new screen size yet), download the artifact and drag the images into App Store Connect.

To change the demo data, edit `Shared/ScreenshotMode.swift`. To change which screens are captured, edit `UITests/ScreenshotTests.swift`.

From 1.3, Two Cents supports iPad (`TARGETED_DEVICE_FAMILY = 1,2`), so App Store Connect needs **13-inch iPad** screenshots for both the app and the iMessage app. The Screenshots workflow captures them on the newest 13-inch iPad Pro simulator. iPad support can't be removed after it ships.

**iPhone Duo:** the full-screen layout needs the iOS 27.1 SDK (Xcode 27.1); the **Build** run shows which SDKs the runner has. The workflow also captures iPhone Duo screenshots, but fastlane doesn't upload that size yet, so they're saved in the run's artifact (`screenshots-duo`) for dragging into App Store Connect. Screenshots there add an "iPhone Duo" badge to the product page.

To capture screenshots without uploading them, run the Screenshots workflow by hand and untick **upload** (only possible once the workflow is on main), or push a commit to a `release/*` branch with `[screenshots]` in its message.

## Custom product pages

Four extra product pages (iMessage, Faith and Giving, Apple Card Import, Goals and Reports) can be created once the app is live. See [CUSTOM_PRODUCT_PAGES.md](CUSTOM_PRODUCT_PAGES.md).

## Android and Google Play

The Android app (`Android/`, application ID `com.bismanautomations.twocents`) ships with the same version and tag as the Apple apps. Two workflows call the shared ones in BisMan-Catholic/.github:

- **Google Play** (`android-play.yml`) runs on every `v*` tag, or by hand. It checks that the tag matches `ckVersionName` and has a dated CHANGELOG section and is on `main`, builds the release bundle signed with the upload key, keeps it on the run for 30 days, and uploads it to the **internal testing** track as a draft. Moving a build to closed testing or production is done in Play Console.
- **Google Play assets** (`android-play-assets.yml`), run by hand, makes the 512 px icon, the 1024×500 feature graphic and phone, 7-inch tablet, 10-inch tablet and foldable screenshots, and attaches them to the run. It never uploads; drag them into Play Console's store listing. The screenshots come from `PlayStoreScreenshotsTest`, which opens a debug build on a made-up budget (`StoreScreenshotData.kt`, no iCloud). The scripts it runs are in `Android/scripts/`.

One-time setup:

1. The organization secrets `PLAY_UPLOAD_KEYSTORE`, `PLAY_UPLOAD_KEYSTORE_PASSWORD`, `PLAY_UPLOAD_KEY_ALIAS`, `PLAY_UPLOAD_KEY_PASSWORD` and `PLAY_SERVICE_ACCOUNT_JSON` (see BisMan-Catholic/.github). In Play Console, give the service account release access to Two Cents.
2. The repository secret **`CLOUDKIT_API_TOKEN`** (the Production CloudKit API token, already used by the Build workflow). **Google Play** passes it to the release build, which compiles it in so the app can sign in to iCloud. If it's missing, the run warns about it and the uploaded app can't sign in.
3. Create the app in Play Console with the package name `com.bismanautomations.twocents` and Play App Signing on, and upload the first bundle by hand (Google Play doesn't accept the first one from the API). Download it from a **Google Play** run by hand (the run's upload step fails until the app exists), or build it with the upload key. Later bundles go up from the workflow.
4. Before the first release to testers, fill in the store listing, the Data safety form (the app sends the budget only to the person's own iCloud) and the content rating.

## Before the first submission

Fill in the store listing in App Store Connect:

- Description, keywords and support URL
- Check the uploaded screenshots for the app *and* the iMessage app
- Review notes: sharing needs two Apple Accounts, and Apple Pay logging is a Shortcuts automation the user sets up
- The EU trader status declaration under Business, needed to distribute in the EU
