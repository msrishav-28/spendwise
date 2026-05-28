# 11 — Conventions (stay seamless with Cashew)

The new features must be **indistinguishable** from native Cashew. Follow these.

## Design language — reuse, don't reinvent
- **No new theme tokens, colors, fonts, or spacing scales.** Use the existing
  `lib/colors.dart` (`getColor`, theme getters) and the established text/spacing.
- **Pages** use `lib/widgets/framework/pageFramework.dart`; **popups/bottom
  sheets** use `popupFramework.dart` / `openBottomSheet.dart` / `openPopup.dart`.
- **Amount entry** uses `selectAmount.dart`; **inline editable rows** use
  `tappableTextEntry.dart`; **settings rows** use `settingsContainers.dart`;
  **buttons** use `button.dart` / `fab.dart`; **lists** follow existing
  transaction/list styling.
- **Icons:** `material_symbols_icons` + `iconObjects.dart`; respect the
  `appStateSettings["outlinedIcons"]` toggle like the rest of the app.
- Every new screen implements **loading, empty, and error** states (existing
  apps' `noResults.dart` etc.) — no happy-path-only pages.

## File & code organization
- New social code lives under `budget/lib/social/` (see
  [`03_ARCHITECTURE.md`](03_ARCHITECTURE.md) layout). **Do not** grow
  `tables.dart`, `addTransactionPage.dart`, or other god-files; edits to existing
  files must be **additive and minimal** (a nav entry, a nullable column, a
  settings flag).
- Match the existing naming style (lowerCamelCase file names like the rest of the
  repo, e.g. `groupDetailsPage.dart`).
- Keep business logic out of widgets: split math in `splitEngine.dart`, balances
  in `balanceCalculator.dart`, IO in `socialRepository.dart`. Widgets render.

## Data & money
- **No floating-point money math.** Integer minor units in logic; `numeric(14,2)`
  in Postgres. (Existing Drift `double` columns are left as-is — don't migrate them.)
- Always carry a **currency** with an amount; never sum across currencies silently.
- Use **client-generated UUIDs** for social rows so offline writes are
  idempotent.

## State management
- Follow the app's existing patterns (`provider`, `appStateSettings`, global
  singletons, `GlobalKey`s). Don't introduce a new state-management library.
- New cross-cutting state goes through the same settings/provider mechanisms the
  app already uses; gate social features behind a feature flag in settings.

## Database / migrations
- Drift: bump `schemaVersionGlobal` and add a new `from→to` step in
  `schema_versions.dart` — **additive only**, never edit prior steps. Regenerate
  with `build_runner`.
- Supabase: every change is a forward-only SQL file in `supabase/migrations/`,
  paired with its RLS policy and a test. No dashboard-only edits.

## Security
- No secrets in source. Supabase anon key/URL via `--dart-define`
  (`supabaseConfig.dart`); service-role key server-only. `.gitignore` already
  blocks `supabase_config.dart`, `.env`, keystores.
- RLS is mandatory and tested for every social table before any data is written.

## Logging
- Don't add new bare `print()`s (the repo already has ~396). Use the existing
  `lib/struct/logging.dart` (`captureLogs`) path; never log PII/financial data.

## Git & process
- Small, logical commits with clear messages; tick the matching
  [`08_TASK_TRACKER.md`](08_TASK_TRACKER.md) box in the same commit.
- Don't mark anything "done" until it's coded **and** validated per
  [`09_TESTING_AND_REGRESSION.md`](09_TESTING_AND_REGRESSION.md).
- If you discover the plan is wrong, **update the docs in the same change** — the
  docs must never lie again.

## Accessibility & responsiveness
- Reuse existing responsive scaffolding (the app supports phone/tablet/desktop
  layouts and `device_preview`). New pages must work in the navigation sidebar
  (large screens) and bottom nav (phones) like existing pages.
