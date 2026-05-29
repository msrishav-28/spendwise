# GETTING STARTED — Step-by-Step Setup (hand-holding edition)

This is the click-by-click guide to provision Spendwise. Do the parts in any
order; **Part A (Supabase)** unblocks the most. When you finish, paste the
**"➡️ SEND ME"** values back and I take over the wiring.

> Auth decision: we use **Supabase email/password** (zero external setup). Google
> sign-in is **deferred** — it would need a Google Cloud project + OAuth consent
> screen + Android SHA-1, which isn't worth the friction right now (ADR-012).

---

## Part A — Supabase (the backend)  ~15 min

### A1. Create the project
1. Go to **https://supabase.com** → **Start your project** → sign in (GitHub or email).
2. **New project**:
   - **Name:** `spendwise`
   - **Database password:** click *Generate*, then **save it somewhere safe** (a
     password manager). You won't see it again; you'd need it for direct DB access.
   - **Region:** pick the one closest to your users (e.g. **Mumbai (ap-south-1)**
     or **Singapore** for India).
   - **Plan:** Free is fine to start.
3. Click **Create new project** and wait ~2 minutes while it provisions.

### A2. Copy the API keys
1. Left sidebar → **Project Settings** (gear icon) → **API**.
2. Copy these three:
   - **Project URL** → this is `SUPABASE_URL`
   - **`anon` `public` key** → this is `SUPABASE_ANON_KEY` *(safe to share — Row-Level
     Security protects the data; it's meant to ship in the app)*
   - **`service_role` `secret` key** → **KEEP THIS PRIVATE.** Never paste it to me,
     never put it in the app or git. (We only use it server-side later.)

### A3. Apply our database schema (easiest: SQL Editor, copy-paste)
We've already written the schema as three SQL files in
`budget/supabase/migrations/`. Apply them **in order**:
1. Sidebar → **SQL Editor** → **+ New query**.
2. Open `budget/supabase/migrations/0001_profiles.sql` in your editor, copy **all**
   of it, paste into the SQL Editor, click **Run** (bottom right). Expect
   *"Success. No rows returned."*
3. Repeat for `0002_personal_mirror.sql`, then `0003_social.sql` — **in that order**
   (each depends on the previous).
4. Verify: sidebar → **Table Editor** — you should now see `profiles`, `wallets`,
   `transactions`, `groups`, `shared_expenses`, etc.

> If any statement errors, **stop and send me the exact error** — these migrations
> are write-ahead drafts and this is exactly when we catch issues. Don't "fix" SQL
> by hand; tell me and I'll correct the migration file.

### A4. Configure auth (email/password)
1. Sidebar → **Authentication** → **Providers** → **Email**: make sure it's
   **enabled**.
2. For easy testing now: **Authentication → Providers → Email → "Confirm email"**
   → you may **turn OFF** email confirmation during development (turn it back ON
   before real launch). This lets us sign up test users instantly.
3. **Authentication → URL Configuration → Site URL:** set to
   `http://localhost` for now; we'll change it to the Vercel URL later.

### ➡️ SEND ME from Part A
- `SUPABASE_URL`
- `SUPABASE_ANON_KEY`
- Confirmation that all 3 migrations ran without errors (or the error text).
- *(Keep the service_role key and DB password to yourself.)*

---

## Part B — GitHub (so CI can build & deploy)  ~10 min

Your code is already a local git repo with commits; it just needs a home on GitHub
so the deploy workflow can run.

### Easiest path — GitHub CLI
1. Install: open **PowerShell** and run `winget install GitHub.cli` (or download
   from https://cli.github.com). Close & reopen PowerShell.
2. `gh auth login` → choose **GitHub.com → HTTPS → login with a web browser**,
   follow the prompts.
3. From the project root
   (`C:\Users\user\Documents\New project\Cashew-main`):
   ```powershell
   gh repo create spendwise --private --source . --remote origin --push
   ```
   That creates the repo and pushes your `main` branch in one step.

### Manual path (if you prefer the website)
1. On https://github.com → **New repository** → name `spendwise`, **Private**, and
   **do NOT** add a README/.gitignore/license (we already have commits).
2. Back in PowerShell at the project root:
   ```powershell
   git remote add origin https://github.com/<your-username>/spendwise.git
   git branch -M main
   git push -u origin main
   ```
   When prompted for a password, use a **Personal Access Token** (not your GitHub
   password): GitHub → **Settings → Developer settings → Personal access tokens →
   Tokens (classic)** → Generate, scope **repo**, copy it, paste as the password.

> Optional: set your own commit identity for future commits (existing commits used
> a placeholder author, which is harmless):
> `git config user.name "Your Name"; git config user.email "you@example.com"`

### B1. Add GitHub Actions secrets
Repo → **Settings → Secrets and variables → Actions → New repository secret**. Add:
- `SUPABASE_URL` and `SUPABASE_ANON_KEY` (from Part A) — needed now.
- `VERCEL_TOKEN`, `VERCEL_ORG_ID`, `VERCEL_PROJECT_ID` — add when you do Part D.

> Heads-up: our deploy workflow (`.github/workflows/deploy-web.yml`) runs on every
> push. Until the Vercel secrets exist, the **final deploy step will fail** — that's
> expected and harmless (the build/analyze steps still run). It goes green once
> Part D is done.

### ➡️ SEND ME from Part B
- The repo URL (e.g. `https://github.com/<you>/spendwise`).

---

<a id="part-c"></a>
## Part C — Fix Flutter (add to PATH)  ~2 min

Good news: **Flutter is already installed and healthy** on your machine
(`Flutter 3.38.9`, `Dart 3.10.8`). It's just not on your PATH. I can run it via its
full path, so this is **optional** — but it makes your own terminal usage normal.

**The SDK lives at:**
`C:\Users\user\develop\flutter_windows_3.38.9-stable\flutter\bin`

### Add it to PATH (GUI)
1. Press **Win**, type *"environment variables"* → **Edit the system environment
   variables** → **Environment Variables…**
2. Under **User variables** select **Path** → **Edit** → **New** → paste:
   `C:\Users\user\develop\flutter_windows_3.38.9-stable\flutter\bin`
3. **OK** out of all dialogs. **Close and reopen** any terminal.
4. Verify: `flutter --version` should print `Flutter 3.38.9`.

### Or, one line in PowerShell (then restart terminal)
```powershell
setx PATH "$env:PATH;C:\Users\user\develop\flutter_windows_3.38.9-stable\flutter\bin"
```

> No need to send me anything — I've already confirmed it works and run
> `flutter pub get` successfully.

---

## Part D — Vercel (web hosting)  ~10 min — do this last

1. Go to **https://vercel.com** → sign up (use **Continue with GitHub**).
2. **Add New… → Project → Import** your `spendwise` GitHub repo.
3. **Framework Preset:** choose **Other** (we deploy a prebuilt Flutter web bundle
   via GitHub Actions, so Vercel itself doesn't build). Leave build settings empty;
   click **Deploy** (the first deploy may be blank — that's fine).
4. Get the IDs/token for CI:
   - **Account Settings → Tokens → Create** → copy → this is `VERCEL_TOKEN`.
   - In the project: **Settings → General** shows the **Project ID**
     (`VERCEL_PROJECT_ID`); your **Team/Account Settings → General** shows the
     **Team ID** (`VERCEL_ORG_ID`). *(Or run `npx vercel link` in the repo and read
     `.vercel/project.json`.)*
5. Add `VERCEL_TOKEN`, `VERCEL_ORG_ID`, `VERCEL_PROJECT_ID` as **GitHub Actions
   secrets** (Part B1).
6. *(Optional, for launch)* add a custom domain (e.g. `spendwise.app`) in the Vercel
   project — also used later for deep-link verification.

### ➡️ SEND ME from Part D
- Confirmation the three Vercel secrets are set in GitHub (you set the values; I
  don't need to see them).

---

## What happens after you send the values

1. You send `SUPABASE_URL` + `SUPABASE_ANON_KEY` → I add `supabase_flutter`, create
   `lib/social/supabaseConfig.dart`, and wire **email/password auth** behind a
   feature flag (personal features still work logged-out).
2. I establish the **green baseline build** (`flutter analyze` / `build web`) and
   we verify the existing app still works (regression checklist, `docs/09`).
3. With GitHub + Vercel connected → first **live Spendwise web PWA** deploy.
4. Then we build personal-data sync and the Splitwise social layer
   (`docs/07_ROADMAP.md`), testing RLS for real against your Supabase project.

Track everything in [`08_TASK_TRACKER.md`](08_TASK_TRACKER.md).
