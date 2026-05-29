# 10 — Decisions (ADRs) & Risk Register

## Decision log

Lightweight ADRs. Add a new entry whenever a non-obvious choice is made; never
silently reverse one — supersede it with a new entry.

### ADR-001 — Build on the real Cashew codebase, not a rewrite
**Status:** accepted. Cashew is mature, polished, and feature-complete for
personal finance. We extend it rather than rebuild. Risk: large/god-files; we
mitigate by adding features in a separate `lib/social/` subtree.

### ADR-002 — Supabase is the cloud source of truth for personal AND social data; Drift is the local cache
**Status:** accepted (user directive). *Supersedes the earlier "Drift stays for
personal, Supabase social-only" stance.* Supabase Postgres (Auth + RLS + Realtime)
is the authoritative multi-device store for **both** personal finance and social
data. Local Drift/IndexedDB is an **offline cache** the UI reads/writes unchanged
(no rewrite of ~113K LOC). Rationale: web is per-browser IndexedDB → multi-device
needs a cloud store; SQL-native; owned infra; one model for personal + social.
Consequence: a sync layer (ADR-009) + a strict source-of-truth bridge (ADR-005).

### ADR-003 — Replace Google-Drive sync with Supabase; remove Firebase entirely
**Status:** accepted (user directive). *Supersedes the earlier "keep Drive sync,
don't delete Firebase yet."* Personal sync moves to Supabase (ADR-009); Google-
Drive **auto-sync** is retired after parity (manual export/import kept). The
Firestore "shared budgets" feature is superseded by the new social layer; its code
paths are routed to the new system, then `firebase_core/auth/firestore` +
`recaptcha_enterprise_flutter` are deleted once unused. Note: `shareBudget.dart` /
`firebaseAuthGlobal.dart` are still **live today** — remove them only *after* their
replacements work, never preemptively (the fabricated deletion plan was wrong to
call them dead).

### ADR-004 — Rebrand to "Spendwise"; visual design unchanged
**Status:** accepted (user directive). Name/identity only. Internal Dart package
stays `budget` (renaming touches every import for no user benefit) — revisit only
if a concrete need arises.

### ADR-005 — Supabase is truth for "who owes whom"; Drift is truth for "what left my wallet"
**Status:** accepted. A shared expense never stores the same editable money fact
in both systems. The payer gets one local personal transaction (real outflow)
linked by `sharedExpenseId`; net balances are **derived**, surfaced via Cashew's
existing credit/debt model. Prevents the two stores drifting apart.

### ADR-006 — Money as integer minor units in logic; `numeric(14,2)` at rest
**Status:** accepted. No floating-point money math. Split engine works in cents;
DB columns are `numeric(14,2)`; conversions only at boundaries. (Note: legacy
Cashew stores amounts as `double` in Drift — we keep its existing behavior for
existing tables to avoid a risky migration, but **new** split math is integer.)

### ADR-007 — Secrets via `--dart-define`, RLS as the real boundary
**Status:** accepted. Supabase anon key is public-by-design (safe only because
RLS protects rows). Service-role key is server-only. No secrets in git.

### ADR-008 — (Open) Premium entitlement validation
**Status:** open. Today premium is a client-side pref (bypassable). Decide in
Phase 7 whether to validate receipts server-side (Supabase Edge fn) or accept the
low-stakes status quo. Logged so it isn't forgotten.

### ADR-009 — Reuse the existing delta-sync engine for Supabase sync
**Status:** accepted. The Google-Drive sync already does delta sync via
`dateTimeModified` columns + a `DeleteLog` table + `getAllNewX(lastSynced)` +
`processSyncLogs()` (`lib/struct/syncClient.dart`). We keep that logic and swap
only the **transport** (Drive files → Supabase upsert/select). Far smaller and
lower-risk than writing sync from scratch; the apply path is already battle-tested.

### ADR-010 — Single Flutter codebase; Web PWA on Vercel + mobile (no rewrite)
**Status:** accepted (user directive). Cashew already ships a Flutter Web PWA
target (`budget/web/`). We host the static `flutter build web` output on Vercel
(`vercel.json` SPA rewrite; GitHub Action builds, since Vercel's image lacks
Flutter) and keep building Android/iOS from the same code. Rejected: a Next.js/
React rewrite — it discards ~113K LOC and a working PWA for no offsetting benefit
(this is an authed app; SEO is irrelevant).

### ADR-011 — Web feature parity is a subset; gate with `kIsWeb`
**Status:** accepted. Mobile-only capabilities (notification-listener auto-import,
home widgets, native biometrics, native IAP, push) are unavailable on web and stay
`kIsWeb`-gated (already the case). Web monetization/push, if needed, use web-native
alternatives (Stripe / web push) — backlog, not first release.

### ADR-012 — Email/password auth first; Google sign-in deferred (optional)
**Status:** accepted (user directive). Supabase **email/password** (optionally
magic-link/OTP) needs **zero external setup**, so it's the launch auth method.
Google sign-in is deferred because even Supabase's Google provider still requires a
GCP project, an OAuth consent screen, client id/secret, and Android SHA-1
registration — friction we don't want on the critical path. Google can be added
later as a pure enhancement. Removes the GCP/OAuth/SHA-1 dependency from Phase 1.

### ADR-013 — Migrate up to the installed Flutter 3.38.9 (not pin an older SDK)
**Status:** accepted (user directive). Rather than pin Flutter to Cashew's
original ~3.19 SDK, we target the installed latest (3.38.9). The web build broke
only on stale **packages** (not app code); fixed by upgrading carousel_slider,
flutter_sticky_header, value_layout_builder, home_widget, and **removing
device_preview** (debug-only, hardwired off, no compatible release). Keeps us on a
modern, future-proof SDK. Consequence: `intl` had to move to ^0.20.2 (ADR earlier);
`drift_dev`/`build_runner` still need upgrading before Drift codegen (R15).

### ADR-014 — Personal sync = SQLite-snapshot file-sync over Supabase Storage (not typed row mirror)
**Status:** accepted. Drift's `toJson()` uses camelCase keys, int-millis dates, and
**converter columns** (`List<…>` for budget/wallet/member fields) that aren't cleanly
wire-serializable — so field-level mapping into the typed mirror (0002) is fragile
and a data-corruption risk. Instead, each device uploads its whole SQLite snapshot to
a private per-user Supabase Storage folder; peers download and merge via the app's
**existing** `getAllNewX` + `processSyncLogs` engine (the exact path the old Google-
Drive sync used). No mapping, lossless, reuses proven code. Supersedes typed-mirror-
for-personal (0002 tables remain, unused/reserved). Follows ADR-009 even more closely.

---

## Risk register

| ID | Risk | Likelihood | Impact | Mitigation |
|----|------|:--:|:--:|------------|
| R1 | Won't build in our env (toolchain/version drift; git-sourced & path deps) | Med | High | Phase 0 green-baseline gate before any change; pin Flutter version |
| R2 | Google Sign-In/Drive sync break under our keystore (SHA-1 mismatch) | High | High | Phase 1 registers our SHA-1 in our GCP project before rebrand |
| R3 | **RLS gap leaks users' financial data** | Med | Critical | RLS written + tested with every table; two-user leakage tests; release-blocking |
| R4 | Rebrand renames a stored key/backup prefix → existing users lose data | Med | High | Classify each brand string; shim/keep stored keys; migration test |
| R5 | Destructive Drift migration corrupts existing DBs | Low | Critical | Additive-only migrations; upgrade test on populated DB |
| R6 | Two-store divergence (Supabase vs Drift balances) | Med | High | ADR-005 single-source-of-truth; derived balances; reconcile by `sharedExpenseId` |
| R7 | Offline writes lost or duplicated | Med | Med | Outbox with client UUIDs + idempotent upsert; last-write-wins on `updated_at` |
| R8 | Money rounding errors in splits | Med | Med | Integer minor units + deterministic remainder + property tests + server trigger |
| R9 | Boot crash from backend misconfig (hard `await` in `main`) | Med | High | Guard `Firebase.initializeApp`/Supabase init; don't block first frame on network |
| R10 | Transparent release `ErrorWidget` hides crashes | High | Med | Replace with a visible, logged error UI in Phase 6 |
| R11 | Play Store rejection (notification-listener, legacy storage perms) | Med | High | Justify/limit perms; scoped storage; review before submission |
| R12 | God-files cause merge pain / regressions | Med | Med | New code in `lib/social/`; additive-only edits to existing files |
| R13 | Scope creep ("super app" balloons) | High | Med | Parity matrix + roadmap are the contract; backlog extras explicitly |
| R14 | No real users to test multi-user flows | Med | Med | Use two devices/emulators + seeded test accounts in CI |
| R15 | Build-tooling version skew (Flutter 3.38.9 vs pinned drift_dev/build_runner ^2.x): `build_runner` can't precompile (expects removed `frontend_server.dart.snapshot`); `--web-renderer` flag removed | High | Med | Web build works w/ committed `*.g.dart`; deploy workflow flag fixed. **Before regenerating Drift code (Phase 5)**, upgrade `drift`/`drift_dev`/`build_runner` to versions compatible with the SDK and re-verify codegen |
