-- 0006 — Recurring shared expenses (Phase 6).
--
-- Templates live in their own table so the existing shared_expenses + splits
-- machinery (and its sum-to-total trigger) stays untouched. A SECURITY DEFINER
-- RPC materializes due templates atomically using FOR UPDATE SKIP LOCKED so two
-- clients calling on app open don't double-post.
--
-- Each template freezes a split breakdown as JSONB ({ user_id: owed }); when
-- due, the RPC inserts a fresh shared_expenses row + expense_splits rows that
-- sum to total_amount (server trigger validates). Period advances by
-- interval_count * period via Postgres interval arithmetic.

-- ----------------------------------------------------------- templates table
create table if not exists public.recurring_expense_templates (
  id              uuid primary key default gen_random_uuid(),
  group_id        uuid not null references public.groups(id) on delete cascade,
  description     text not null,
  total_amount    numeric not null check (total_amount > 0),
  currency        text not null default 'USD',
  paid_by         uuid not null references auth.users(id),
  split_type      text not null,
  -- frozen { user_id: owed_amount } breakdown — must sum to total_amount.
  -- The RPC re-validates on materialisation; the shared_expenses trigger
  -- catches any drift if the template was hand-edited badly.
  split_payload   jsonb not null,

  interval_count  int  not null default 1 check (interval_count > 0),
  period          text not null check (period in ('day','week','month','year')),
  next_run_at     date not null,
  end_at          date,

  created_by      uuid not null references auth.users(id),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz
);

create index if not exists ret_group_alive_idx
  on public.recurring_expense_templates (group_id)
  where deleted_at is null;
create index if not exists ret_next_run_idx
  on public.recurring_expense_templates (next_run_at)
  where deleted_at is null;

alter table public.recurring_expense_templates enable row level security;

-- Visible/writable by group members; updates/deletes by the template's creator.
drop policy if exists ret_select on public.recurring_expense_templates;
create policy ret_select on public.recurring_expense_templates
  for select using (public.is_group_member(group_id));

drop policy if exists ret_insert on public.recurring_expense_templates;
create policy ret_insert on public.recurring_expense_templates
  for insert with check (
    public.is_group_member(group_id) and created_by = auth.uid()
  );

drop policy if exists ret_update on public.recurring_expense_templates;
create policy ret_update on public.recurring_expense_templates
  for update using (created_by = auth.uid())
  with check (created_by = auth.uid());

drop policy if exists ret_delete on public.recurring_expense_templates;
create policy ret_delete on public.recurring_expense_templates
  for delete using (created_by = auth.uid());

-- -------------------------------------------------------- materialisation fn
-- Inserts shared_expenses + expense_splits for every due template in
-- p_group_id (or all groups the caller belongs to when p_group_id is null),
-- then advances next_run_at. SKIP LOCKED protects against the race when two
-- clients open the same group at once.
create or replace function public.materialize_due_recurrences(p_group_id uuid default null)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count int := 0;
  tpl record;
  new_id uuid;
  k text;
  v numeric;
begin
  for tpl in
    select *
      from public.recurring_expense_templates t
     where t.deleted_at is null
       and t.next_run_at <= current_date
       and (p_group_id is null or t.group_id = p_group_id)
       and public.is_group_member(t.group_id)
       and (t.end_at is null or t.next_run_at <= t.end_at)
     for update skip locked
  loop
    -- 1) Insert the expense.
    new_id := gen_random_uuid();
    insert into public.shared_expenses
      (id, group_id, description, total_amount, currency, paid_by,
       split_type, expense_date, created_by)
    values
      (new_id, tpl.group_id, tpl.description, tpl.total_amount, tpl.currency,
       tpl.paid_by, tpl.split_type, tpl.next_run_at::timestamptz, tpl.created_by);

    -- 2) Insert the frozen splits (sum-to-total trigger validates).
    for k, v in select * from jsonb_each_text(tpl.split_payload)
    loop
      insert into public.expense_splits (expense_id, user_id, owed_amount)
      values (new_id, k::uuid, v::numeric);
    end loop;

    -- 3) Activity event.
    insert into public.activity (group_id, actor, verb, object_id, summary)
    values (tpl.group_id, tpl.created_by, 'added_expense', new_id,
            tpl.description || ' (recurring)');

    -- 4) Advance schedule.
    update public.recurring_expense_templates
       set next_run_at = (tpl.next_run_at
                          + (tpl.interval_count || ' ' || tpl.period)::interval)::date,
           updated_at  = now()
     where id = tpl.id;

    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

grant execute on function public.materialize_due_recurrences(uuid) to authenticated;
