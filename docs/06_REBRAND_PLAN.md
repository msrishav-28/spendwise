# 06 — Rebrand: Cashew → Spendwise

> Identity/name change **only**. Cashew's colors, fonts, icons, and layouts are
> retained (explicit constraint). Status: **PLANNED — nothing renamed yet** (46
> "Cashew" refs still in `lib/`).

## Naming decisions

| Item | From | To |
|------|------|----|
| Product name | Cashew | **Spendwise** |
| Android `applicationId` | `com.budget.tracker_app` | `com.spendwise.app` |
| iOS bundle id | `com.budget.tracker-app` | `com.spendwise.app` |
| Pubspec `name:` | `budget` | keep `budget` *(internal Dart package name — renaming it touches every `package:budget/...` import; defer unless required. Decide in ADR.)* |
| App label | `Cashew` | `Spendwise` |
| IAP product IDs | `cashew.pro.{monthly,yearly,lifetime,life}` | `spendwise.pro.{...}` *(must match the new store listings)* |
| Deep-link host | `cashewapp.web.app` | `spendwise.app` (a domain we own) |
| `MaterialApp` title / keys | `'Cashew'`, `'CashewAppMain'` | `'Spendwise'`, `'SpendwiseAppMain'` |

> **Important:** the Dart import package name (`package:budget/...`) is separate
> from the user-facing brand. Renaming the Dart package is high-churn and
> low-value; default is to **keep** `budget` as the internal package id and only
> change user-facing identity. Logged as a decision in
> [`10_DECISIONS_AND_RISKS.md`](10_DECISIONS_AND_RISKS.md).

## Touch points (verified locations to change)

### Code (`budget/lib/`)
- `main.dart:115` — `key: ValueKey('CashewAppMain')` → Spendwise.
- `main.dart:116` — `title: 'Cashew'` → `'Spendwise'`.
- `pages/premiumPage.dart:34–42` — `productIDs` map (`cashew.pro.*`).
- `pages/premiumPage.dart:486–489` — hardcoded Play Store URLs containing
  `sku=cashew.pro.*&package=com.budget.tracker_app`.
- Remaining brand strings — run `grep -rn -i "cashew" budget/lib` (was **46**
  refs across ~16 files incl. `aboutPage.dart` (7), `showChangelog.dart` (6),
  `settingsPage.dart`, `accountsPage.dart`, `languageMap.dart`,
  `uploadAttachment.dart`, etc.). Replace user-facing copy; **review each** —
  some may be legacy backup-file prefixes or sync keys that must NOT change
  (changing a stored-data key can break existing users' data/sync).

### Android (`budget/android/`)
- `app/build.gradle:44` — `applicationId` (and remove the `// TODO` once done).
- `app/src/main/AndroidManifest.xml:33` — `android:label="Cashew"`.
- `app/src/main/AndroidManifest.xml:2` — `package="com.budget.tracker_app"`.
- `app/src/main/AndroidManifest.xml:52–53` — deep-link host `cashewapp.web.app`.
- Kotlin package dir `app/src/main/kotlin/com/example/budget/` and widget
  providers — align package path with new id (careful, additive/tested).
- Launcher icons under `app/src/main/res/mipmap-*` — **keep Cashew's icon art**
  (design unchanged) unless a new icon is supplied.

### iOS (`budget/ios/`)
- Bundle id, display name in `Info.plist` / Xcode project (mirror Android).

### Firebase/Google → our own project
- `lib/firebase_options.dart` and `android/app/google-services.json` currently
  point to upstream `budget-app-flutter`. Replace with **our** project's config
  **and** register **our** signing-cert SHA-1 in our GCP project so Google
  Sign-In works (this is the #1 blocker for cloud features today). If we move
  social to Supabase, Firebase remains only for the legacy Drive-sync Google
  credential until that path is retired.

### Store / web (later, at ship time)
- New Play Console + App Store listings, new IAP products matching the new IDs,
  new privacy policy URL, `spendwise.app` domain + `assetlinks.json` /
  `apple-app-site-association` for deep-link verification.

### Docs
- Rewrite/remove the upstream `README.md` (still describes "Cashew") — replace
  with a Spendwise README pointing to `docs/`.

## Data-safety rule for the rename

Some "cashew" strings are **stored-data keys / file-name prefixes** (e.g. sync
backup filenames, shared-pref keys). **Renaming those silently corrupts existing
installs.** Procedure:
1. Classify each of the 46 hits as **display copy** (safe to change) vs
   **stored key / protocol string** (do NOT change, or migrate with a
   compatibility shim).
2. Change display copy freely.
3. For stored keys, either keep the old key or add a migration that reads the
   old key and writes the new one. Track in the task list.

## Order (do not rebrand before owning the backend)

Rebrand is **Phase 2** in the roadmap — *after* we own a backend/signing identity
(Phase 1), because the app id, OAuth SHA-1, and Firebase/Supabase config must all
be set up together to avoid a half-renamed app whose login is broken.
