# Putting HumDash on the App Store and Google Play (phone only)

Both apps are built in the cloud by GitHub (the **Actions** tab of this repo). You never need a Mac or PC.
Open github.com in Safari (not the GitHub app) for the steps that say "GitHub".

## 1. Make the accounts (start now: approval takes 1–7 days)
- **Apple Developer**: install the **Apple Developer** app → Account → Enroll. £79/year, "Individual".
- **Google Play Console**: play.google.com/console → sign up as **Personal**. $25 once. Google checks your ID (a few days).
  New personal accounts must run a **closed test with 12 testers for 14 days** before the app can go public. Line up 12 friends with Android phones.
- **AdMob**: admob.google.com (free). Add two apps (Android, iOS) and in each make a **Rewarded** and an **Interstitial** ad unit.
  Send Claude the 2 app IDs and 4 ad unit IDs (they are not secret) and it will put them in the game.

## 2. Supabase (5 minutes)
Supabase → SQL Editor → paste the `delete_my_account` block from the end of `supabase.sql` → Run. (Both stores require account deletion to work.)

## 3. Android: make the upload key (once)
1. In your iPhone's Passwords app make a new strong password (20+ characters). Save it there as "HumDash upload key".
2. GitHub → this repo → Settings → Secrets and variables → Actions → **New repository secret**
   Name `ANDROID_KEYSTORE_PASSWORD`, value: that password.
3. GitHub → Actions → **Android upload key** → Run workflow. It makes the key and saves it in the repo, locked with your password.

## 4. Android: build and upload
1. GitHub → Actions → **Android app** → Run workflow (type the version, e.g. 1.0).
2. When it finishes (about 10 minutes), open the run → Artifacts → download the zip. It contains `app-release.aab`.
3. Play Console → Create app → Testing → Closed testing → Create release → upload the .aab.
4. Fill in the store listing from `store/listing.md`, screenshots from `store/screenshots/`, privacy policy:
   https://charliehumble0311-code.github.io/Humdash/privacy.html
5. After 14 days with 12 testers: Production → promote the release.

## 5. iPhone: connect GitHub to Apple (once, after Apple approves you)
1. appstoreconnect.apple.com → Apps → **+** → New App: name HumDash, bundle ID `com.humdash.game` (register it first at
   developer.apple.com → Identifiers if it is not listed), SKU `humdash`.
2. App Store Connect → Users and Access → Integrations → **App Store Connect API** → generate a key with **App Manager** access.
   Note the **Key ID** and **Issuer ID**, download the `.p8` file (you can only download it once).
3. developer.apple.com → Membership → note your **Team ID**.
4. GitHub → Settings → Secrets and variables → Actions, add four secrets:
   - `APPLE_TEAM_ID` – Team ID
   - `ASC_KEY_ID` – Key ID
   - `ASC_ISSUER_ID` – Issuer ID
   - `ASC_KEY_P8` – open the .p8 in the Files app, copy all its text (including the BEGIN/END lines) and paste it

## 6. iPhone: build and upload
1. GitHub → Actions → **iPhone app** → Run workflow. It builds, signs and uploads straight to App Store Connect (about 15 minutes).
2. The build appears in App Store Connect → TestFlight after processing. Try it on your phone with the TestFlight app.
3. App Store Connect → your app: fill in the text from `store/listing.md`, screenshots, privacy answers, age rating,
   add the build, then **Submit for Review** (usually 1–3 days).

## 7. The "Remove ads" purchase
In both stores create a **non-consumable** product, ID `humdash_remove_ads`, price £2.99 (text in `store/listing.md`).
Apple also needs the **Paid Apps agreement** and bank details (App Store Connect → Business).

## Updating the game later
After a "make it live", run **Android app** and **iPhone app** again with a higher version (e.g. 1.0.1). Build numbers go up automatically.
