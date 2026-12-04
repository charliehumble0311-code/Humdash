# Putting HumDash on the App Store and Google Play

What's already done in this repo (branch `app-store`):
- `android/` and `ios/` app projects (Capacitor 8), app ID `com.humdash.game`, landscape only, app icons and splash screens.
- Ads (Google AdMob) and the "Remove ads" purchase are built into the game. They only switch on inside the apps, never on the website.
- Account deletion in Settings (both stores require it).
- Privacy policy: `privacy.html`.
- Store text: `store/listing.md`. Screenshots: `store/screenshots/`.

What only you can do is below, in order.

## 1. Turn on account deletion on the server (5 minutes)
Supabase dashboard → SQL Editor → paste the `delete_my_account` block from the end of `supabase.sql` → Run.

## 2. Make the accounts
- **Apple Developer Program**: developer.apple.com/programs, £79/year. Use "Individual" unless you have a company.
- **Google Play Console**: play.google.com/console, $25 one-off. New personal accounts must run a closed test with 12 testers for 14 days before going public.
- **AdMob**: admob.google.com (free). Add two apps (Android and iOS), and for each make a **Rewarded** ad unit and an **Interstitial** ad unit.

## 3. Put in your real ad IDs
The game currently uses Google's public test IDs, which show "Test Ad".
- In `index.html`: in `ADCFG`, set `test:false` and replace the four `rew`/`int` ad unit IDs.
- `android/app/src/main/AndroidManifest.xml`: replace the `APPLICATION_ID` value with your Android AdMob **app** ID (the one with `~`).
- `ios/App/App/Info.plist`: replace `GADApplicationIdentifier` with your iOS AdMob app ID.
- In AdMob → Privacy & messaging, create a GDPR consent message (UK/EU) and an IDFA message (iOS). The game shows them automatically.

## 4. Build
Needs Node 20+. On each build:
```
npm install
npm run sync        # copies the game into www/ and into both apps
```
- **Android** (Windows, Mac or Linux): install Android Studio, run `npm run android`, then Build → Generate Signed Bundle → Android App Bundle. Keep the keystore file and password safe; you need them for every update.
- **iPhone** (needs a Mac with Xcode): run `npm run ios`, pick your team under Signing & Capabilities, add the **In-App Purchase** capability, then Product → Archive → Distribute. No Mac? A cloud build service such as Codemagic or Ionic Appflow can build and upload it for you.

## 5. Set up the purchase
In both stores, create a **non-consumable** product with ID `humdash_remove_ads`, price £2.99 (copy from `store/listing.md`). Apple also needs the Paid Apps agreement and bank details signed in App Store Connect.

## 6. Fill in the store pages
Use `store/listing.md` for the text, age rating and privacy answers, `store/screenshots/` for images, and this as the privacy policy URL:
https://charliehumble0311-code.github.io/Humdash/privacy.html
(it goes live on the website with the next "make it live").

## 7. Submit
- Google: upload the .aab to the closed test track, get 12 testers, then promote to Production after 14 days.
- Apple: upload from Xcode, attach the build in App Store Connect, submit for review (usually 1–3 days).

## Updating the game later
Change the game, then `npm run sync` and build again. Bump the version: `versionCode`/`versionName` in `android/app/build.gradle`, and Version/Build in Xcode.
