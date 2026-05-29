# SETUP — Provisioning Runbook

The design/planning and backend SQL can be authored without these, but **building,
deploying, and validating** the app requires the four things below. This is your
critical-path checklist. Hand the **bold "→ give me"** values back and I can wire
them up.

> Secrets discipline: the **anon key** is safe in the client (RLS protects data).
> The **service-role key** is server-only — never paste it into app code or commit
> it. Real config goes through `--dart-define` / CI secrets, not into git
> (`.gitignore` already blocks `supabase_config.dart`, `.env`, keystores).

---

## 1. Flutter toolchain — ALREADY INSTALLED, just not on PATH

Detected on your machine: **Flutter 3.38.9 stable, Dart 3.10.8** at
`C:\Users\user\develop\flutter_windows_3.38.9-stable\flutter\bin`. The SDK is
healthy and the Dart version satisfies the project. The only fix is to put it on
PATH. See the click-by-click steps in
[`GETTING_STARTED.md`](GETTING_STARTED.md#part-c).

**→ give me:** nothing required — I can drive Flutter via its full path. (Adding
it to PATH just makes your own terminal usage easier.)

## 2. Supabase project (the new backend)

- Create a project at supabase.com (pick a region near your users).
- Project Settings → API: copy the **Project URL**, **anon public key**, and
  **service-role key** (keep the last one private).
- Install the Supabase CLI locally (so schema lives as versioned migrations in
  `budget/supabase/migrations/`, applied with `supabase db push` — not hand-edited
  in the dashboard).
- Auth → Providers: enable **Email** and **Google** (Google needs step 4).

**→ give me:** `SUPABASE_URL` + `SUPABASE_ANON_KEY` (anon is fine to share).
Keep the service-role key yourself; store it as a CI/Edge secret only.

## 3. Vercel project (web PWA host)

- Create a Vercel account/team and a new Project linked to this git repo.
- We deploy the **prebuilt** Flutter web output (`budget/build/web`) via a GitHub
  Action (Vercel's build image has no Flutter), so set the Vercel project to
  "no framework / output only" and let CI push the build.
- In Vercel Project Settings → add a **Deploy token** and the project/org IDs as
  GitHub Action secrets (`VERCEL_TOKEN`, `VERCEL_ORG_ID`, `VERCEL_PROJECT_ID`).
- (Optional, for launch) add your custom domain (e.g. `spendwise.app`) — also used
  for deep-link verification files later.

**→ give me:** confirmation the Vercel project exists + the three GitHub secrets
are set (you set the secret values in GitHub; I don't need to see them). Domain if
you have one.

## 4. Google OAuth — DEFERRED (not needed now)

We launch with **Supabase email/password** auth, which needs no external setup
(ADR-012). Google sign-in is a later, optional enhancement — when we add it, it
will need a Google Cloud OAuth client (web + Android SHA-1) wired into Supabase →
Auth → Providers → Google. **Skip this for now.**

---

## What I do once you've provisioned

| You provide | I do |
|---|---|
| (done) | Authored `budget/supabase/migrations/*.sql` (profiles, personal mirror, social schema + RLS + trigger), `vercel.json`, GitHub deploy workflow |
| (done) | Confirmed Flutter 3.38.9 works; `flutter pub get` resolves; `flutter analyze` → 0 errors |
| Supabase URL + anon key | Wire `supabase_flutter` + `lib/social/supabaseConfig.dart`; apply migrations; build email/password auth |
| GitHub repo + Vercel project + secrets | Finish CI; first baseline web PWA deploy to Vercel |
| (later) Google OAuth | Add Google sign-in as an enhancement |

Then we execute the phases in [`07_ROADMAP.md`](07_ROADMAP.md), ticking
[`08_TASK_TRACKER.md`](08_TASK_TRACKER.md) as we go.
