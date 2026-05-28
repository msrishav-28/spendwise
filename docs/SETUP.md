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

## 1. Flutter toolchain (needed before any build; NOT needed for backend SQL)

You said Flutter is installed somewhere but not working. To get a green baseline:
- Install/repair Flutter (stable channel) and add it to PATH.
- Verify: `flutter --version` and `flutter doctor` (resolve the red items for the
  targets you care about — web is enough to start: `flutter config --enable-web`).
- Sanity: from `budget/` → `flutter pub get`.

**→ give me:** confirmation `flutter doctor` is green for **web** (and Android if
you want APKs), and the Flutter/Dart versions. (You can defer Android/iOS.)

> Why it can wait a little: Steps 2–4 (Supabase project + schema, Vercel, Google
> OAuth) don't need Flutter. I can author the Supabase migrations and deploy config
> in parallel. Flutter is required the moment we compile/run/deploy the app.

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

## 4. Google OAuth client (for Supabase Google sign-in)

- In **your own** Google Cloud project (not the upstream Cashew one): APIs &
  Services → Credentials → create an **OAuth client**.
  - Web client → add the Supabase auth callback URL
    (`https://<project-ref>.supabase.co/auth/v1/callback`) and your web origins.
  - Android client → package `com.spendwise.app` + your **signing-cert SHA-1**
    (debug SHA-1 to start; release SHA-1 before store launch). This is the piece
    that was broken in the fork (OAuth was bound to upstream's cert).
- Paste the Web client ID/secret into Supabase → Auth → Providers → Google.

**→ give me:** confirmation Google provider is enabled in Supabase, and the
Android SHA-1(s) you registered.

---

## What I do once you've provisioned

| You provide | I do |
|---|---|
| (nothing — can start now) | Author `budget/supabase/migrations/*.sql` (profiles, social schema + RLS + trigger, personal mirror), `vercel.json`, GitHub deploy workflow |
| Supabase URL + anon key | Wire `supabase_flutter` + `lib/social/supabaseConfig.dart`; apply migrations; build auth |
| Flutter green | Run `pub get` / `build_runner` / `analyze` / `build web` / `build apk` → green baseline; capture regression checklist |
| Vercel project + secrets | Finish CI; first baseline deploy to a Vercel preview |
| Google OAuth + SHA-1 | Enable Google sign-in end-to-end on web + Android |

Then we execute the phases in [`07_ROADMAP.md`](07_ROADMAP.md), ticking
[`08_TASK_TRACKER.md`](08_TASK_TRACKER.md) as we go.
