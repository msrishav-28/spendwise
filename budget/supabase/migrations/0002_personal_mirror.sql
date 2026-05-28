-- 0002_personal_mirror.sql — Spendwise
-- Cloud mirror of the local Drift personal-finance schema. Supabase is the
-- source of truth; the app's local Drift/SQLite is the offline cache. Columns
-- mirror budget/lib/database/tables.dart (schema v46) for the entities the
-- existing delta-sync engine already handles (budget/lib/struct/syncClient.dart):
--   wallets, categories, transactions, category_budget_limits, associated_titles,
--   budgets, scanner_templates, objectives, delete_logs.
--
-- Conventions:
--  * Column names are snake_case to match Drift's generated SQLite column names.
--  * PK = the Drift *_pk (client-generated uuid v4) so client upserts are idempotent.
--  * Every row scoped by user_id -> auth.users; owner-only RLS (below).
--  * Drift stores DateTime as int epoch; the Dart sync layer converts <-> timestamptz.
--  * Money stays double precision to match legacy Drift exactly (ADR-006).
--  * No inter-table FKs on purpose: sync ordering can momentarily violate them.
--
-- DRAFT (write-ahead): RLS MUST be tested with two users before production data.

-- ===========================================================================
-- Tables
-- ===========================================================================

create table if not exists public.wallets (
  wallet_pk                text primary key,
  user_id                  uuid not null references auth.users(id) on delete cascade,
  name                     text not null,
  colour                   text,
  icon_name                text,
  date_created             timestamptz,
  date_time_modified       timestamptz,
  "order"                  integer not null default 0,
  currency                 text,
  currency_format          text,
  decimals                 integer not null default 2,
  home_page_widget_display text,
  updated_at               timestamptz not null default now()
);

create table if not exists public.categories (
  category_pk        text primary key,
  user_id            uuid not null references auth.users(id) on delete cascade,
  name               text not null,
  colour             text,
  icon_name          text,
  emoji_icon_name    text,
  date_created       timestamptz,
  date_time_modified timestamptz,
  "order"            integer not null default 0,
  income             boolean not null default false,
  method_added       integer,
  main_category_pk   text,
  updated_at         timestamptz not null default now()
);

create table if not exists public.transactions (
  transaction_pk                  text primary key,
  user_id                         uuid not null references auth.users(id) on delete cascade,
  paired_transaction_fk           text,
  name                            text not null,
  amount                          double precision not null,
  note                            text not null default '',
  category_fk                     text not null,
  sub_category_fk                 text,
  wallet_fk                       text not null default '0',
  date_created                    timestamptz,
  date_time_modified              timestamptz,
  original_date_due               timestamptz,
  income                          boolean not null default false,
  period_length                   integer,
  reoccurrence                    integer,
  end_date                        timestamptz,
  upcoming_transaction_notification boolean,
  type                            integer,
  paid                            boolean not null default false,
  created_another_future_transaction boolean,
  skip_paid                       boolean not null default false,
  method_added                    integer,
  transaction_owner_email         text,
  transaction_original_owner_email text,
  shared_key                      text,
  shared_old_key                  text,
  shared_status                   integer,
  shared_date_updated             timestamptz,
  shared_reference_budget_pk      text,
  objective_fk                    text,
  objective_loan_fk               text,
  budget_fks_exclude              text,
  -- Spendwise bridge: links a personal tx to a Supabase shared_expense (Phase 5).
  shared_expense_id               uuid,
  updated_at                      timestamptz not null default now()
);

create table if not exists public.category_budget_limits (
  category_limit_pk  text primary key,
  user_id            uuid not null references auth.users(id) on delete cascade,
  category_fk        text not null,
  budget_fk          text not null,
  amount             double precision not null,
  date_time_modified timestamptz,
  wallet_fk          text not null default '0',
  updated_at         timestamptz not null default now()
);

create table if not exists public.associated_titles (
  associated_title_pk text primary key,
  user_id             uuid not null references auth.users(id) on delete cascade,
  category_fk         text not null,
  title               text not null,
  date_created        timestamptz,
  date_time_modified  timestamptz,
  "order"             integer not null default 0,
  is_exact_match      boolean not null default false,
  updated_at          timestamptz not null default now()
);

create table if not exists public.budgets (
  budget_pk                  text primary key,
  user_id                    uuid not null references auth.users(id) on delete cascade,
  name                       text not null,
  amount                     double precision not null,
  colour                     text,
  start_date                 timestamptz not null,
  end_date                   timestamptz not null,
  wallet_fks                 text,
  category_fks               text,
  category_fks_exclude       text,
  income                     boolean not null default false,
  archived                   boolean not null default false,
  added_transactions_only    boolean not null default false,
  period_length              integer not null default 0,
  reoccurrence               integer,
  date_created               timestamptz,
  date_time_modified         timestamptz,
  pinned                     boolean not null default false,
  "order"                    integer not null default 0,
  wallet_fk                  text not null default '0',
  budget_transaction_filters text,
  member_transaction_filters text,
  shared_key                 text,
  shared_owner_member        integer,
  shared_date_updated        timestamptz,
  shared_members             text,
  shared_all_members_ever    text,
  is_absolute_spending_limit boolean not null default false,
  updated_at                 timestamptz not null default now()
);

create table if not exists public.scanner_templates (
  scanner_template_pk      text primary key,
  user_id                  uuid not null references auth.users(id) on delete cascade,
  date_created             timestamptz,
  date_time_modified       timestamptz,
  template_name            text not null,
  contains                 text not null,
  title_transaction_before text not null,
  title_transaction_after  text not null,
  amount_transaction_before text not null,
  amount_transaction_after text not null,
  default_category_fk      text not null,
  wallet_fk                text not null default '0',
  ignore                   boolean not null default false,
  updated_at               timestamptz not null default now()
);

create table if not exists public.objectives (
  objective_pk       text primary key,
  user_id            uuid not null references auth.users(id) on delete cascade,
  type               integer not null default 0,
  name               text not null,
  amount             double precision not null,
  "order"            integer not null default 0,
  colour             text,
  date_created       timestamptz,
  end_date           timestamptz,
  date_time_modified timestamptz,
  icon_name          text,
  emoji_icon_name    text,
  income             boolean not null default false,
  pinned             boolean not null default true,
  archived           boolean not null default false,
  wallet_fk          text not null default '0',
  updated_at         timestamptz not null default now()
);

-- Tombstones, mirroring the local DeleteLogs table (soft-delete propagation).
create table if not exists public.delete_logs (
  delete_log_pk      text primary key,
  user_id            uuid not null references auth.users(id) on delete cascade,
  entry_pk           text not null,
  type               integer not null,
  date_time_modified timestamptz,
  updated_at         timestamptz not null default now()
);

-- ===========================================================================
-- Owner-only RLS + sync index + touch trigger for every personal table
-- ===========================================================================
do $$
declare t text;
begin
  foreach t in array array[
    'wallets','categories','transactions','category_budget_limits',
    'associated_titles','budgets','scanner_templates','objectives','delete_logs'
  ] loop
    execute format('alter table public.%I enable row level security', t);

    execute format('drop policy if exists %I on public.%I', t||'_owner_select', t);
    execute format('create policy %I on public.%I for select using (user_id = auth.uid())', t||'_owner_select', t);

    execute format('drop policy if exists %I on public.%I', t||'_owner_insert', t);
    execute format('create policy %I on public.%I for insert with check (user_id = auth.uid())', t||'_owner_insert', t);

    execute format('drop policy if exists %I on public.%I', t||'_owner_update', t);
    execute format('create policy %I on public.%I for update using (user_id = auth.uid()) with check (user_id = auth.uid())', t||'_owner_update', t);

    execute format('drop policy if exists %I on public.%I', t||'_owner_delete', t);
    execute format('create policy %I on public.%I for delete using (user_id = auth.uid())', t||'_owner_delete', t);

    -- delta-pull index: "my rows changed since lastSynced"
    execute format('create index if not exists %I on public.%I (user_id, updated_at)', 'idx_'||t||'_user_updated', t);

    execute format('drop trigger if exists %I on public.%I', t||'_touch', t);
    execute format('create trigger %I before update on public.%I for each row execute function public.touch_updated_at()', t||'_touch', t);
  end loop;
end $$;
