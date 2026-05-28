# 10 — Decisions (ADRs) & Risk Register

## Decision log

Lightweight ADRs. Add a new entry whenever a non-obvious choice is made; never
silently reverse one — supersede it with a new entry.

### ADR-001 — Build on the real Cashew codebase, not a rewrite
**Status:** accepted. Cashew is mature, polished, and feature-complete for
personal finance. We extend it rather than rebuild. Risk: large/god-files; we
mitigate by adding features in a separate `lib/social/` subtree.

### ADR-002 — Supabase for the social layer; Drift stays for personal
**Status:** accepted (user directive: "Supabase, greenfield"). Personal finance
remains local-first in Drift (offline-first, zero-regression). Supabase
(Postgres + Auth + RLS + Realtime) is the authoritative store for friends,
groups, shared expenses, settlements. Rationale: SQL-native social/relational
data, real multi-user RLS, owned infra. Consequence: two stores; we define a
strict bridge (ADR-005) to avoid double-bookkeeping.

### ADR-003 — Keep Google-Drive personal sync initially; don't delete Firebase yet
**Status:** accepted. The fabricated `LEGACY_DELETION_PLAN.md` told us to delete
`shareBudget.dart`, `firebaseAuthGlobal.dart`, `getDriveFiles`, `chooseBackup` as
"dead". They are **live** and power working backup/sync. We retain them until a
later phase optionally migrates personal sync to Supabase. **Do not delete.**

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
Phase 6 whether to validate receipts server-side (Supabase Edge fn) or accept the
low-stakes status quo. Logged so it isn't forgotten.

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
