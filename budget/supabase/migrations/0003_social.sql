-- 0003_social.sql — Spendwise
-- Splitwise-style social layer: friends, groups, shared expenses, splits,
-- settlements, comments, activity. Authoritative in Supabase (Drift mirror is a
-- local cache). Money: numeric(14,2) + per-row currency; balances are DERIVED
-- (views/RPC), never stored as an editable second copy (ADR-005).
--
-- DRAFT (write-ahead): RLS here is security-critical and UNTESTED. It MUST pass
-- two-user leakage tests before any production data (docs/09). Treat as a draft.

-- Allow the SQL helper functions below to reference tables created later in
-- this same script (their bodies are validated at runtime; they're SECURITY
-- DEFINER so they remain RLS-safe). Without this, `language sql` bodies are
-- checked at creation time and fail because e.g. group_members doesn't exist yet.
set check_function_bodies = off;

-- ===========================================================================
-- SECURITY DEFINER helpers (bypass RLS to avoid policy recursion)
-- ===========================================================================
create or replace function public.is_group_member(p_group uuid)
returns boolean language sql security definer set search_path = public stable as $$
  select exists (
    select 1 from public.group_members gm
    where gm.group_id = p_group and gm.user_id = auth.uid() and gm.removed_at is null
  );
$$;

create or replace function public.is_group_owner(p_group uuid)
returns boolean language sql security definer set search_path = public stable as $$
  select exists (
    select 1 from public.group_members gm
    where gm.group_id = p_group and gm.user_id = auth.uid()
      and gm.role = 'owner' and gm.removed_at is null
  );
$$;

create or replace function public.shares_context_with(p_other uuid)
returns boolean language sql security definer set search_path = public stable as $$
  select p_other = auth.uid()
    or exists (
      select 1 from public.group_members a
      join public.group_members b on a.group_id = b.group_id
      where a.user_id = auth.uid() and b.user_id = p_other
        and a.removed_at is null and b.removed_at is null)
    or exists (
      select 1 from public.friendships f
      where f.status = 'accepted'
        and ((f.user_a = auth.uid() and f.user_b = p_other)
          or (f.user_b = auth.uid() and f.user_a = p_other)));
$$;

-- ===========================================================================
-- friendships (symmetric, stored once with canonical ordering user_a < user_b)
-- ===========================================================================
create table if not exists public.friendships (
  id           uuid primary key default gen_random_uuid(),
  user_a       uuid not null references public.profiles(id) on delete cascade,
  user_b       uuid not null references public.profiles(id) on delete cascade,
  status       text not null check (status in ('pending','accepted','blocked')),
  requested_by uuid not null references public.profiles(id),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  check (user_a < user_b),
  unique (user_a, user_b)
);
alter table public.friendships enable row level security;

drop policy if exists friendships_select on public.friendships;
create policy friendships_select on public.friendships
  for select using (auth.uid() in (user_a, user_b));

drop policy if exists friendships_insert on public.friendships;
create policy friendships_insert on public.friendships
  for insert with check (requested_by = auth.uid() and auth.uid() in (user_a, user_b));

drop policy if exists friendships_update on public.friendships;
create policy friendships_update on public.friendships
  for update using (auth.uid() in (user_a, user_b)) with check (auth.uid() in (user_a, user_b));

drop policy if exists friendships_delete on public.friendships;
create policy friendships_delete on public.friendships
  for delete using (auth.uid() in (user_a, user_b));

-- ===========================================================================
-- groups + members
-- ===========================================================================
create table if not exists public.groups (
  id               uuid primary key default gen_random_uuid(),
  name             text not null,
  group_type       text not null default 'other' check (group_type in ('trip','home','couple','other')),
  emoji_icon       text,
  default_currency text not null default 'USD',
  created_by       uuid not null references public.profiles(id),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  deleted_at       timestamptz
);
alter table public.groups enable row level security;

create table if not exists public.group_members (
  group_id   uuid not null references public.groups(id) on delete cascade,
  user_id    uuid not null references public.profiles(id) on delete cascade,
  role       text not null default 'member' check (role in ('owner','member')),
  joined_at  timestamptz not null default now(),
  removed_at timestamptz,
  primary key (group_id, user_id)
);
alter table public.group_members enable row level security;

drop policy if exists groups_select on public.groups;
create policy groups_select on public.groups
  for select using (created_by = auth.uid() or public.is_group_member(id));

drop policy if exists groups_insert on public.groups;
create policy groups_insert on public.groups
  for insert with check (created_by = auth.uid());

drop policy if exists groups_update on public.groups;
create policy groups_update on public.groups
  for update using (public.is_group_owner(id) or created_by = auth.uid())
  with check (public.is_group_owner(id) or created_by = auth.uid());

drop policy if exists group_members_select on public.group_members;
create policy group_members_select on public.group_members
  for select using (public.is_group_member(group_id) or user_id = auth.uid());

-- Self-join (accepting an invite) or an owner adding members.
drop policy if exists group_members_insert on public.group_members;
create policy group_members_insert on public.group_members
  for insert with check (user_id = auth.uid() or public.is_group_owner(group_id));

drop policy if exists group_members_update on public.group_members;
create policy group_members_update on public.group_members
  for update using (user_id = auth.uid() or public.is_group_owner(group_id))
  with check (user_id = auth.uid() or public.is_group_owner(group_id));

-- ===========================================================================
-- shared expenses + payers + splits
-- ===========================================================================
create table if not exists public.shared_expenses (
  id             uuid primary key default gen_random_uuid(),
  group_id       uuid references public.groups(id) on delete cascade,  -- null = 1:1 (non-group) expense
  description    text not null,
  category_emoji text,
  total_amount   numeric(14,2) not null check (total_amount > 0),
  currency       text not null,
  paid_by        uuid not null references public.profiles(id),
  split_type     text not null check (split_type in ('equal','exact','percent','shares','adjustment','itemized')),
  expense_date   timestamptz not null default now(),
  receipt_url    text,
  created_by     uuid not null references public.profiles(id),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  deleted_at     timestamptz
);
alter table public.shared_expenses enable row level security;

create table if not exists public.expense_payers (
  expense_id uuid not null references public.shared_expenses(id) on delete cascade,
  user_id    uuid not null references public.profiles(id),
  amount     numeric(14,2) not null check (amount >= 0),
  primary key (expense_id, user_id)
);
alter table public.expense_payers enable row level security;

create table if not exists public.expense_splits (
  expense_id   uuid not null references public.shared_expenses(id) on delete cascade,
  user_id      uuid not null references public.profiles(id),
  owed_amount  numeric(14,2) not null check (owed_amount >= 0),
  share_units  numeric,
  percent      numeric,
  exact_amount numeric(14,2),
  adjustment   numeric(14,2),
  primary key (expense_id, user_id)
);
alter table public.expense_splits enable row level security;

-- Visibility helper for an expense (group member, or participant of a 1:1 expense).
create or replace function public.can_see_expense(p_expense uuid)
returns boolean language sql security definer set search_path = public stable as $$
  select exists (
    select 1 from public.shared_expenses e
    where e.id = p_expense
      and (
        (e.group_id is not null and public.is_group_member(e.group_id))
        or e.paid_by = auth.uid()
        or e.created_by = auth.uid()
        or exists (select 1 from public.expense_splits s
                   where s.expense_id = e.id and s.user_id = auth.uid())
        or exists (select 1 from public.expense_payers p
                   where p.expense_id = e.id and p.user_id = auth.uid())
      )
  );
$$;

drop policy if exists shared_expenses_select on public.shared_expenses;
create policy shared_expenses_select on public.shared_expenses
  for select using (public.can_see_expense(id));

drop policy if exists shared_expenses_insert on public.shared_expenses;
create policy shared_expenses_insert on public.shared_expenses
  for insert with check (
    created_by = auth.uid()
    and (group_id is null or public.is_group_member(group_id))
  );

drop policy if exists shared_expenses_update on public.shared_expenses;
create policy shared_expenses_update on public.shared_expenses
  for update using (created_by = auth.uid() or (group_id is not null and public.is_group_owner(group_id)))
  with check (created_by = auth.uid() or (group_id is not null and public.is_group_owner(group_id)));

-- payers / splits inherit visibility from the parent expense
do $$
declare t text;
begin
  foreach t in array array['expense_payers','expense_splits'] loop
    execute format('drop policy if exists %I on public.%I', t||'_select', t);
    execute format('create policy %I on public.%I for select using (public.can_see_expense(expense_id))', t||'_select', t);
    execute format('drop policy if exists %I on public.%I', t||'_write', t);
    execute format('create policy %I on public.%I for all using (public.can_see_expense(expense_id)) with check (public.can_see_expense(expense_id))', t||'_write', t);
  end loop;
end $$;

-- Invariant: splits must sum to the expense total (1-cent tolerance for rounding).
create or replace function public.check_splits_sum()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_expense uuid := coalesce(new.expense_id, old.expense_id);
  v_total numeric(14,2);
  v_sum   numeric(14,2);
begin
  select total_amount into v_total from public.shared_expenses where id = v_expense;
  if v_total is null then return null; end if; -- expense deleted
  select coalesce(sum(owed_amount), 0) into v_sum from public.expense_splits where expense_id = v_expense;
  if abs(v_sum - v_total) > 0.01 then
    raise exception 'expense % splits (%) do not sum to total (%)', v_expense, v_sum, v_total;
  end if;
  return null;
end;
$$;

drop trigger if exists expense_splits_sum_check on public.expense_splits;
create constraint trigger expense_splits_sum_check
  after insert or update or delete on public.expense_splits
  deferrable initially deferred
  for each row execute function public.check_splits_sum();

-- ===========================================================================
-- settlements / comments / activity
-- ===========================================================================
create table if not exists public.settlements (
  id         uuid primary key default gen_random_uuid(),
  group_id   uuid references public.groups(id) on delete cascade,
  from_user  uuid not null references public.profiles(id),
  to_user    uuid not null references public.profiles(id),
  amount     numeric(14,2) not null check (amount > 0),
  currency   text not null,
  note       text,
  settled_at timestamptz not null default now(),
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  deleted_at timestamptz,
  check (from_user <> to_user)
);
alter table public.settlements enable row level security;

drop policy if exists settlements_select on public.settlements;
create policy settlements_select on public.settlements
  for select using (
    auth.uid() in (from_user, to_user)
    or (group_id is not null and public.is_group_member(group_id))
  );

drop policy if exists settlements_insert on public.settlements;
create policy settlements_insert on public.settlements
  for insert with check (
    created_by = auth.uid()
    and (auth.uid() in (from_user, to_user)
         or (group_id is not null and public.is_group_member(group_id)))
  );

drop policy if exists settlements_update on public.settlements;
create policy settlements_update on public.settlements
  for update using (created_by = auth.uid()) with check (created_by = auth.uid());

create table if not exists public.expense_comments (
  id         uuid primary key default gen_random_uuid(),
  expense_id uuid not null references public.shared_expenses(id) on delete cascade,
  author     uuid not null references public.profiles(id),
  body       text not null,
  created_at timestamptz not null default now()
);
alter table public.expense_comments enable row level security;

drop policy if exists expense_comments_select on public.expense_comments;
create policy expense_comments_select on public.expense_comments
  for select using (public.can_see_expense(expense_id));

drop policy if exists expense_comments_insert on public.expense_comments;
create policy expense_comments_insert on public.expense_comments
  for insert with check (author = auth.uid() and public.can_see_expense(expense_id));

create table if not exists public.activity (
  id         uuid primary key default gen_random_uuid(),
  group_id   uuid references public.groups(id) on delete cascade,
  actor      uuid not null references public.profiles(id),
  verb       text not null,
  object_id  uuid,
  summary    text not null,
  created_at timestamptz not null default now()
);
alter table public.activity enable row level security;

drop policy if exists activity_select on public.activity;
create policy activity_select on public.activity
  for select using (
    actor = auth.uid()
    or (group_id is not null and public.is_group_member(group_id))
  );

drop policy if exists activity_insert on public.activity;
create policy activity_insert on public.activity
  for insert with check (actor = auth.uid());

-- ===========================================================================
-- touch triggers + helpful indexes
-- ===========================================================================
do $$
declare t text;
begin
  foreach t in array array['friendships','groups','shared_expenses'] loop
    execute format('drop trigger if exists %I on public.%I', t||'_touch', t);
    execute format('create trigger %I before update on public.%I for each row execute function public.touch_updated_at()', t||'_touch', t);
  end loop;
end $$;

create index if not exists idx_group_members_user on public.group_members (user_id) where removed_at is null;
create index if not exists idx_shared_expenses_group on public.shared_expenses (group_id);
create index if not exists idx_expense_splits_user on public.expense_splits (user_id);
create index if not exists idx_settlements_group on public.settlements (group_id);
create index if not exists idx_activity_group on public.activity (group_id, created_at desc);

-- ===========================================================================
-- Broaden profile visibility now that groups/friendships exist
-- ===========================================================================
drop policy if exists profiles_select_self on public.profiles;
drop policy if exists profiles_select_visible on public.profiles;
create policy profiles_select_visible on public.profiles
  for select using (public.shares_context_with(id));
