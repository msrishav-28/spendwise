# 02 — Current State (Verified Snapshot)

> Everything in this document was verified against the source at the baseline
> commit. File:line references are real. This is the honest starting point.

## What the app actually is today

The codebase is **stock, unmodified [Cashew](https://github.com/jameskokoska/Cashew)**
(open-source Flutter budgeting app by James Kokoska), version `5.4.3+416`
(`budget/pubspec.yaml:18`). No Spendwise/Splice/Supabase/Splitwise work has been
done in code. ~212 Dart files, ~113K LOC (excluding generated).

## Stack (as built)

| Layer | Technology | Evidence |
|-------|------------|----------|
| UI | Flutter (Material), custom navigation framework | `lib/main.dart`, `lib/widgets/navigationFramework.dart` |
| Local DB | **Drift / SQLite**, schema **v46** | `lib/database/tables.dart:29` (`schemaVersionGlobal = 46`) |
| State | Global singletons + `provider` + `GlobalKey`s | `database`, `sharedPreferences`, `appStateSettings` map (`main.dart:51–57`) |
| Auth | Firebase Auth + Google Sign-In | `lib/struct/firebaseAuthGlobal.dart` |
| Cloud sync | **Google Drive `appDataFolder`** (per-device SQLite + delete-logs merge) | `lib/struct/syncClient.dart:126–152` |
| Social ("shared budgets") | Cloud **Firestore** | `lib/struct/shareBudget.dart`, `firebaseAuthGlobal.dart:5` |
| Payments | `in_app_purchase`, **client-side** entitlement | `lib/pages/premiumPage.dart:45,717–723` |
| i18n | `easy_localization` | many `*.tr()` calls |
| Backend ownership | **Upstream author's Firebase project `budget-app-flutter`** | `lib/firebase_options.dart:49–75` |

## Confirmed facts (the things that matter)

1. **Zero Supabase code.** No `supabase_flutter` dependency in `pubspec.yaml`;
   zero matches for `supabase`/`postgrest`/`createClient` in `lib/`.
2. **Zero Splitwise/Groups code.** No `splitwise` references anywhere. The only
   splitting feature is a **local, single-user calculator**
   (`lib/pages/billSplitter.dart` — `BillSplitterItem`/`SplitPerson`, names +
   percentages, JSON-serialized locally; no persistence table, no network, no
   members/emails/settlements).
3. **Backend is not owned.** `firebase_options.dart` and
   `budget/android/app/google-services.json` point at upstream's
   `budget-app-flutter`. The Android OAuth clients are bound to **upstream's
   signing-certificate SHA-1 hashes** (`google-services.json:21,29`). Built with
   any other keystore → **Google Sign-In, Google-Drive sync, and Firestore
   shared-budgets all fail.** Cloud features are effectively non-functional for a
   real fork.
4. **Not rebranded.** `applicationId "com.budget.tracker_app"`
   (`android/app/build.gradle:44`, literally tagged `// TODO: Specify your own
   unique Application ID`), `android:label="Cashew"`
   (`AndroidManifest.xml:33`), pubspec `name: budget`, deep-link host
   `cashewapp.web.app` (`AndroidManifest.xml:52`), IAP IDs `cashew.pro.*`
   (`premiumPage.dart:34–42`), and **46 "Cashew" string references in `lib/`**.
5. **Release builds unconfigured.** Signing needs `key.properties` + a keystore
   that are absent (`build.gradle:29–33,67–74`); `storeFile` resolves to null.
6. **Premium is trivially bypassable** — entitlement is the local pref
   `appStateSettings["purchaseID"] != null` (`premiumPage.dart:717–723`); no
   server-side receipt validation.

## Existing systems we will reuse (assets, not liabilities)

These already exist and map directly onto Splitwise needs:

| Need (Splitwise) | Existing Cashew system | Where |
|------------------|------------------------|-------|
| Owe / owed balances | Credit/debt transaction types | `tables.dart:48–54` (`credit`, `debt`) |
| Loans between people | **Loan objectives** + `objectiveLoanFk` | `tables.dart:333`, `creditDebtTransactionsPage.dart` |
| Split a bill into line items | Local bill-splitter UI | `lib/pages/billSplitter.dart` |
| Collaborative data over the cloud | Shared-budget Firestore patterns | `lib/struct/shareBudget.dart`, `sharedBudgetSettings.dart` |
| Multi-device data merge | Delete-log + timestamp sync engine | `lib/struct/syncClient.dart:155–548` |
| Recurring entries | Subscriptions / upcoming-transaction engine | `lib/struct/upcomingTransactionsFunctions.dart` |
| Attachments (receipts) | Attachment upload | `lib/struct/uploadAttachment.dart` |
| Notifications | Local notifications + scheduler | `lib/struct/initializeNotifications.dart` |
| Page scaffolding & popups | `pageFramework` / `popupFramework` | `lib/widgets/framework/` |

## Risks carried into the build

- **Boot is fragile:** `main()` hard-`await`s `Firebase.initializeApp`
  (`main.dart:47`); a misconfigured backend can crash on launch. In release,
  `ErrorWidget` is replaced with a transparent box (`main.dart:143–146`) — crashes
  render as a blank screen, hiding failures from users *and* developers.
- **God-files:** `tables.dart` 7,667 lines, `addTransactionPage.dart` 5,207,
  `schema_versions.dart` 5,077, `iconObjects.dart` 4,545. High merge/maintenance
  risk; we add new tables/pages in **new files**, not by growing these.
- **396 `print()` statements** in `lib/` ship to release logs (potential PII).
- **Sensitive Android surface:** exported `NotificationListenerService`
  (`AndroidManifest.xml:87–92`), legacy external storage (`:32`) — Play-Store
  review hotspots.
- **No tests of substance** for core money logic (to be addressed; see
  [`09_TESTING_AND_REGRESSION.md`](09_TESTING_AND_REGRESSION.md)).

## What "done with the baseline" means

We start from a **known-good, committed Cashew baseline** (`git log` → the
baseline commit). Anything we add is measured against it. The fabricated docs
are removed from the working tree but remain in git history if ever needed.
