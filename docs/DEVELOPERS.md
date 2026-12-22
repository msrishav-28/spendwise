# Spendwise Developers Guide

[![Flutter](https://img.shields.io/badge/Flutter-3.44.0-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
[![Dart](https://img.shields.io/badge/Dart-3.12.0-0175C2?logo=dart&logoColor=white)](https://dart.dev/)
[![Drift](https://img.shields.io/badge/Drift-2.33.0-2E7D32)](https://drift.simonbinder.eu/)
[![Android Gradle](https://img.shields.io/badge/AGP-8.5.2%20%7C%20Gradle%208.7%20%7C%20Kotlin%202.0.21-3DDC84?logo=android&logoColor=white)](https://developer.android.com/)
[![Playwright](https://img.shields.io/badge/Playwright-Chromium%20%7C%20Firefox%20%7C%20WebKit-45BA4B?logo=playwright&logoColor=white)](https://playwright.dev/)

This guide covers local setup, code generation, testing, build targets, CI/CD workflows, and engineering standards for contributing to **Spendwise V1**.

---

## Toolchain & Prerequisites

| Tool | Expected Version / Purpose |
| :--- | :--- |
| **Flutter / Dart SDK** | Flutter `3.44.0` / Dart `3.12.0` (matches `.github/workflows/deploy-web.yml` and `build-android.yml`) |
| **Build Runner / Drift** | `build_runner 2.15.0`, `drift 2.33.0`, `drift_dev 2.33.0` |
| **Node.js** | Node 20+ for cross-browser Playwright E2E suite in `e2e/` |
| **Android Build Tools** | Java `17`, Android `compileSdk 36`, `targetSdk 36`, AGP `8.5.2`, Gradle `8.7`, Kotlin `2.0.21` |
| **Companion Backend Repo** | Sibling `spendwise-backend/` repo for Supabase SQL migrations (`0001`–`0007`), `pgTAP` tests, Edge Functions, and `k6` scripts |

---

## Repository Layout

| Path | Responsibility |
| :--- | :--- |
| `budget/lib/database/` | Drift database (`tables.dart`, `schema_versions.dart`, `tables.g.dart`), `integrity/` (`DbImportGuard`, `OrphanAudit`, `PreviewDatabaseSession`), platform adapters (`native.dart`, `web.dart`, `unsupported.dart`). |
| `budget/lib/functions/` | Pure, tested financial/date/reporting/CSV helpers (`currency_math.dart`, `recurrence_math.dart`, `reporting_filters.dart`, `csv_safety.dart`). |
| `budget/lib/social/` | DI social contracts (`AuthGateway`, `SocialDataSource`), sync (`PersonalSyncEngine`, `SupabasePersonalSyncDataSource`, `DriftLocalLedgerBridge`), receipt processor, split/balance engines, and UI pages. |
| `budget/lib/struct/` | App config & version check (`app_config.dart`), FX refresh (`currencyFunctions.dart`), PII-scrubbed logging/Sentry (`logging.dart`, `telemetry.dart`), recurrence & settings. |
| `budget/lib/modified/` & `budget/packages/` | Active maintained UI components (`reorderable_list.dart`, `implicitly_animated_reorderable_list-0.4.2-modified`, `sliding_sheet-0.5.2-modified`). |
| `budget/test/` | Unit, Drift migration/cascade, widget lifecycle, sync engine, and social DI tests. |
| `budget/web/` | Web PWA entrypoint (`flutter_bootstrap.js`, `manifest.json`) and Cloudflare Pages config (`_headers`, `_redirects`). |
| `budget/android/` | Android application config (`com.spendwise.app`), R8 ProGuard keep rules (`proguard-rules.pro`), Gradle wrapper. |
| `e2e/` | Playwright multi-browser E2E config and core specs (`Chromium`, `Firefox`, `WebKit`). |
| `.github/workflows/` | Automated pipelines (`deploy-web.yml`, `build-android.yml`, `e2e-web.yml`, `security-cve-scan.yml`). |

---

## Build-Time Environment Defines (`--dart-define`)

Keys are injected at compile time and never committed to source control. Personal finance features remain fully functional offline when Supabase defines are omitted (`isSupabaseConfigured == false`).

| Variable | Purpose |
| :--- | :--- |
| `SUPABASE_URL` | Hosted or local Supabase project URL |
| `SUPABASE_ANON_KEY` | Public Supabase anonymous key (enforced server-side via RLS) |
| `APP_CONFIG_URL` | Optional `/app_config` minimum-version JSON endpoint |
| `SENTRY_DSN` | Optional Sentry error-reporting DSN (automatically scrubs PII & amounts before dispatch) |

---

## Local Development, Analysis & Test Commands

```bash
# 1. Install packages and regenerate Drift tables / schema code
cd budget
flutter pub get
dart run build_runner build --delete-conflicting-outputs

# Regenerate Drift schema snapshots when bumping schemaVersionGlobal:
# dart run drift_dev schema dump lib/database/tables.dart drift_schemas
# dart run drift_dev schema steps drift_schemas lib/database/schema_versions.dart

# 2. Strict static analysis gate (0 errors, 0 warnings)
flutter analyze --no-fatal-infos --fatal-warnings \
  lib/main.dart lib/social test lib/database/platform \
  lib/widgets/importCSV.dart lib/widgets/accountAndBackup.dart \
  lib/struct/app_config.dart lib/struct/telemetry.dart lib/struct/logging.dart \
  lib/struct/currencyFunctions.dart lib/struct/upcomingTransactionsFunctions.dart

# 3. Full test suite
flutter test

# 4. Deterministic shuffled repeat verification (20x) for new/changed suites
for i in $(seq 1 20); do
  flutter test --no-pub --test-randomize-ordering-seed random test/social/supabase_personal_sync_adapter_test.dart || break
done
```

---

## Building & End-to-End Verification

### Release Web PWA (Cloudflare Pages)

```bash
cd budget
flutter build web --release --no-tree-shake-icons \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```

Verify `budget/build/web/_redirects` and `budget/build/web/_headers` exist in build output (`25 MiB` max per-file limit on Cloudflare Pages).

### Cross-Browser Playwright E2E (`e2e/`)

```bash
cd e2e
npm ci
npx playwright install --with-deps chromium firefox webkit
npm test
```

### Signed R8 Android Release APK

Configure `budget/android/key.properties` locally (gitignored) or configure GitHub repository secrets for `.github/workflows/build-android.yml`, then run:

```bash
cd budget
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```

---

## CI/CD & Quality Pipeline

```mermaid
flowchart LR
    Push["Push / PR to main"] --> Analyze["Strict flutter analyze (--fatal-warnings) & avoid_print check"]
    Analyze --> UnitTests["flutter test (177+ Unit, Drift, Sync, Widget Tests)"]
    UnitTests --> WebBuild["flutter build web --release + Verify _headers / _redirects"]
    WebBuild --> E2E["Playwright E2E (Chromium, Firefox, WebKit via e2e-web.yml)"]
    UnitTests --> AndroidBuild["Android R8 Signed APK (build-android.yml)"]
    Push --> SecScan["gitleaks History Scan + osv-scanner + pub outdated (security-cve-scan.yml)"]
    E2E --> Deploy["Cloudflare Pages Static Deploy (deploy-web.yml)"]
```

---

## Engineering Standards

1. **No New Singletons in Sync/Social:** Inject interfaces (`AuthGateway`, `SocialDataSource`, `PersonalSyncDataSource`, `LocalLedgerBridge`, `OutboxStore`, `Clock`) so all behavior is testable in memory and against `MockClient`.
2. **Lifecycle & UI Safety:** Dispose every owned `TextEditingController`, `ScrollController`, `PageController`, `AnimationController`, `FocusNode`, `Timer`, and `StreamSubscription`; remove external scroll listeners unconditionally; check `if (!mounted) return;` after every `await`; guard submit actions with in-flight locks.
3. **Logging & Debug Safety:** `allowDebugFlags` and `allowDangerousDebugFlags` must remain gated on `kDebugMode`. Never call bare `print()` (`avoid_print: true` in `budget/analysis_options.yaml`); use PII/amount-scrubbed `logDebug` in `budget/lib/struct/logging.dart`.
4. **Pure Helper Extraction:** Keep new financial, recurrence, reporting, and CSV logic inside small tested files under `budget/lib/functions/` instead of expanding `tables.dart` or `addTransactionPage.dart`.
