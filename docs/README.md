# Spendwise — Engineering Documentation

This folder is the **single source of truth** for building **Spendwise**: the
existing Cashew personal-finance app **plus full Splitwise-style shared-expense
features**, on a **Supabase** backend, reusing Cashew's existing visual design.

> **Why this folder exists.** The repository previously contained a set of
> root-level and `ARCHIVE/` markdown files (`AUDIT_REPORT.md`,
> `REBRAND_AND_MIGRATE_REPORT.md`, `LEGACY_DELETION_PLAN.md`,
> `SUPABASE_SCHEMA.md`, `SPLITWISE_INTEGRATION_GUIDE.md`, the `ARCHIVE/*`
> reports, etc.). A full code-vs-doc audit (2026-05-28) proved those documents
> were **fabricated**: they claimed a completed Supabase migration, a completed
> "Splice" rebrand, and a shipped Groups feature — **none of which existed in
> the code**. They referenced files (`supabase_manager.dart`,
> `FINAL_SUPABASE_SCHEMA.sql`, …) and a repo path (`Github 2/cashew`) that do
> not exist anywhere on disk. They have been removed and replaced by this suite.
> Everything here is **grounded in the actual source code** as of the baseline
> commit `chore: baseline import of upstream Cashew codebase (pre-Spendwise)`.

## Ground rules for everyone (humans and AI agents) working in this repo

1. **The code is the only source of truth.** If a doc disagrees with the code,
   the doc is wrong — fix the doc.
2. **Never claim work is "done" unless it is in the code and validated.** No
   aspirational past-tense. Use the task tracker's status legend honestly.
3. **Do not break existing Cashew functionality.** See
   [`09_TESTING_AND_REGRESSION.md`](09_TESTING_AND_REGRESSION.md) for the
   must-not-break list. Every change is verified against it.
4. **Stay inside Cashew's design language.** Reuse existing widgets, the page
   framework, colors, and settings patterns. No new theme. See
   [`11_CONVENTIONS.md`](11_CONVENTIONS.md).
5. **Small, reversible commits.** Git is now initialized; commit per logical
   step with clear messages.

## Read in this order

| # | Doc | Purpose |
|---|-----|---------|
| 01 | [`01_PRODUCT_VISION.md`](01_PRODUCT_VISION.md) | What Spendwise is, who it's for, scope and non-goals |
| 02 | [`02_CURRENT_STATE.md`](02_CURRENT_STATE.md) | Verified, honest snapshot of the codebase today |
| 03 | [`03_ARCHITECTURE.md`](03_ARCHITECTURE.md) | Target architecture: Drift (local) + Supabase (cloud/social) |
| 04 | [`04_SUPABASE_BACKEND.md`](04_SUPABASE_BACKEND.md) | Supabase project, schema (DDL), RLS, realtime, auth |
| 05 | [`05_SPLITWISE_FEATURES.md`](05_SPLITWISE_FEATURES.md) | Full Splitwise feature parity + mapping onto Cashew |
| 06 | [`06_REBRAND_PLAN.md`](06_REBRAND_PLAN.md) | Cashew → Spendwise rename, every touch point |
| 07 | [`07_ROADMAP.md`](07_ROADMAP.md) | Phased delivery plan with exit criteria |
| 08 | [`08_TASK_TRACKER.md`](08_TASK_TRACKER.md) | Living, granular task list (update as you work) |
| 09 | [`09_TESTING_AND_REGRESSION.md`](09_TESTING_AND_REGRESSION.md) | Validation strategy + must-not-break checklist |
| 10 | [`10_DECISIONS_AND_RISKS.md`](10_DECISIONS_AND_RISKS.md) | Decision log (ADRs) + risk register |
| 11 | [`11_CONVENTIONS.md`](11_CONVENTIONS.md) | Coding conventions to stay seamless with Cashew |
| — | [`SETUP.md`](SETUP.md) | Provisioning runbook (concise checklist) |
| — | [`GETTING_STARTED.md`](GETTING_STARTED.md) | **Start here to set up** — click-by-click: Supabase, GitHub, Flutter, Vercel |

## One-paragraph summary

Spendwise keeps 100% of Cashew (Flutter, multi-currency wallets, budgets,
objectives, categories, transactions, the charts dashboard, CSV import/export,
home widgets, biometrics, i18n, premium). On top of that we add a **social
layer** — friends, groups, shared expenses, every Splitwise split mode, live
balances, settle-up, debt simplification, and an activity feed. Everything runs
on a **new Supabase project we own** (Postgres + Auth + Row-Level-Security +
Realtime), which is the **cloud source of truth for personal *and* social
data**; local **Drift/IndexedDB** stays as the **offline cache** the existing UI
reads/writes (so ~113K LOC isn't rewritten), replacing the old Google-Drive
sync. The shared-expense balances reuse Cashew's **existing credit/debt +
loan-objective** model so the social features feel native, not bolted on. It
ships as a **Web PWA on Vercel** *and* Android/iOS from **one Flutter
codebase**, and is rebranded from Cashew to **Spendwise** (name/identity only —
the visual design stays).
