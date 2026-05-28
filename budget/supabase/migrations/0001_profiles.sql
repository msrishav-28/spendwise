-- 0001_profiles.sql — Spendwise
-- User profiles (1:1 with auth.users) + signup trigger + friend-lookup RPC.
-- Apply first. RLS enabled.
--
-- DRAFT (write-ahead): authored before a live Supabase project exists. Every
-- policy here MUST be verified with two real users before any production data —
-- see docs/09_TESTING_AND_REGRESSION.md. Do not treat as validated.

create extension if not exists "pgcrypto"; -- gen_random_uuid()

-- ---------------------------------------------------------------------------
-- profiles
-- ---------------------------------------------------------------------------
create table if not exists public.profiles (
  id               uuid primary key references auth.users(id) on delete cascade,
  handle           text unique not null,
  display_name     text not null,
  avatar_url       text,
  default_currency text not null default 'USD',
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

alter table public.profiles enable row level security;

-- Self can always read own profile. (Broadened to friends / co-group-members in
-- 0003_social.sql, after those tables exist, to avoid policy recursion.)
drop policy if exists profiles_select_self on public.profiles;
create policy profiles_select_self on public.profiles
  for select using (id = auth.uid());

drop policy if exists profiles_insert_self on public.profiles;
create policy profiles_insert_self on public.profiles
  for insert with check (id = auth.uid());

drop policy if exists profiles_update_self on public.profiles;
create policy profiles_update_self on public.profiles
  for update using (id = auth.uid()) with check (id = auth.uid());

-- ---------------------------------------------------------------------------
-- shared helper: keep updated_at fresh on UPDATE (reused by later migrations)
-- ---------------------------------------------------------------------------
create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists profiles_touch on public.profiles;
create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();

-- ---------------------------------------------------------------------------
-- auto-create a profile row when a new auth user is created
-- ---------------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, handle, display_name)
  values (
    new.id,
    lower(coalesce(split_part(new.email, '@', 1), 'user_' || left(new.id::text, 8))),
    coalesce(new.raw_user_meta_data->>'full_name',
             split_part(new.email, '@', 1),
             'New User')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- friend lookup without exposing the whole table (used by the Add Friend flow)
-- ---------------------------------------------------------------------------
create or replace function public.find_profile_by_handle(p_handle text)
returns table (id uuid, handle text, display_name text, avatar_url text)
language sql security definer set search_path = public stable as $$
  select p.id, p.handle, p.display_name, p.avatar_url
  from public.profiles p
  where p.handle = lower(p_handle)
  limit 1;
$$;
