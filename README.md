# Spendwise

A personal-finance **and** shared-expense app: everything the
[Cashew](https://github.com/jameskokoska/Cashew) budgeting app does, **plus full
Splitwise-style group expense sharing**, on a backend we own (Supabase), in
Cashew's existing visual design.

The Flutter app lives in [`budget/`](budget/). It is built on the open-source
Cashew codebase (see [`LICENSE`](LICENSE)).

## Status

Early build. The app currently runs as the upstream Cashew baseline; the
Spendwise work (own backend, rebrand, social/Splitwise features) is planned and
tracked in [`docs/`](docs/). Nothing is marked "done" until it's in the code and
validated.

## Documentation

**Start here:** [`docs/README.md`](docs/README.md) — the single source of truth
for the product vision, architecture, backend design, feature plan, rebrand, the
phased roadmap, and the live task tracker.

> Note: a previous set of root/`ARCHIVE` markdown files claimed a finished
> Supabase migration / "Splice" rebrand / Groups feature. A code audit
> (2026-05-28) found those claims to be fabricated and unsupported by any code;
> the files were removed (recoverable in git history) and replaced by the
> grounded `docs/` suite.

## Build (Flutter)

```bash
cd budget
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run
```

See [`docs/09_TESTING_AND_REGRESSION.md`](docs/09_TESTING_AND_REGRESSION.md) for
the full toolchain, validation, and regression checklist.
