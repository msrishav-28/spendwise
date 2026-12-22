# Spendwise (V1)

[![Flutter](https://img.shields.io/badge/Flutter-3.44.0-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
[![Dart](https://img.shields.io/badge/Dart-3.12.0-0175C2?logo=dart&logoColor=white)](https://dart.dev/)
[![Drift](https://img.shields.io/badge/Drift-2.33.0-2E7D32)](https://drift.simonbinder.eu/)
[![Supabase](https://img.shields.io/badge/Supabase-Postgres%2017-3ECF8E?logo=supabase&logoColor=white)](https://supabase.com/)
[![Cloudflare Pages](https://img.shields.io/badge/Cloudflare-Pages-F38020?logo=cloudflarepages&logoColor=white)](https://pages.cloudflare.com/)
[![Android](https://img.shields.io/badge/Android-Target%20SDK%2036%20%7C%20R8-3DDC84?logo=android&logoColor=white)](https://developer.android.com/)
[![Playwright](https://img.shields.io/badge/E2E-Playwright-45BA4B?logo=playwright&logoColor=white)](https://playwright.dev/)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)

Spendwise V1 is an offline-first personal finance and shared-expense application targeting **Web (Chromium, Firefox, Safari/WebKit)** and **Android APK**. It builds on the open-source [Cashew](https://github.com/jameskokoska/Cashew) budgeting ledger and adds Splitwise-style 1:1 and group expense sharing, per-currency server balances, private receipt attachments, and incremental row-level cloud sync powered by the companion `spendwise-backend` repository.

---

## Documentation

| Guide | Audience | Contents |
| :--- | :--- | :--- |
| [User Guide](docs/USER_GUIDE.md) | End Users | Offline budgeting, cloud account & sync behavior, friends, groups, bill splitting, receipts, CSV/SQLite backups, and Web storage tips. |
| [Developers Guide](docs/DEVELOPERS.md) | Contributors | Prerequisites, Drift codegen, environment defines, testing & Playwright E2E, Android R8 builds, CI/CD, and coding standards. |
| [Architecture Reference](docs/ARCHITECTURE.md) | Architects & Reviewers | Client/backend boundaries, Drift `v48` integrity guards, incremental sync sequence diagram, `SECURITY DEFINER` RPCs, and minor-unit currency rules. |

---

## System Overview

```mermaid
flowchart LR
    User["User (Web Browser or Android APK)"] --> App["Spendwise Flutter Client (budget/)"]
    App --> LocalDB["Local Drift DB (Schema v48, FK + Indexes)"]
    App --> Sync["Incremental Sync Engine (server_seq + version locks)"]
    App --> Social["Social Repositories & DI UI"]
    Sync --> Backend["spendwise-backend (Supabase Postgres 17 + RLS + RPCs + Storage)"]
    Social --> Backend
    CF["Cloudflare Pages (_headers + _redirects)"] --> App
```

---

## Quick Start (Local Development)

Prerequisites: Flutter **3.44.0** (Dart **3.12.0**).

```bash
cd budget
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter test
flutter run
```

See the [Developers Guide](docs/DEVELOPERS.md) for `--dart-define` Supabase builds, release Web/Android commands, and Playwright E2E setup.

---

## License and Attribution (GPL-3.0)

Spendwise V1 (`budget/`) is built on the open-source **Cashew** codebase created by **James Kokoska** ([jameskokoska/Cashew](https://github.com/jameskokoska/Cashew)), licensed under the **GNU General Public License v3.0** — see [LICENSE](LICENSE). All upstream copyright notices and Cashew attributions remain preserved in source and on the in-app **About** screen.
