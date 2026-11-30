-- Security hardening (Nov 29, 2026). Additive and non-destructive: no rows are changed or removed.
-- Applied to the Torus project as two migrations: security_hardening_rls_grants and security_hardening_signup_gate.
-- Safe to re-run.

-- ---------------------------------------------------------------------------
-- 1. Team checks live in a schema the API does not expose.
--    Membership is tied to the signed-in user's id and a confirmed email,
--    not just the email claim in the token.
-- ---------------------------------------------------------------------------
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

create or replace function private.is_team() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
      from public.team_members tm
      join auth.users u on lower(u.email) = tm.email
     where u.id = (select auth.uid())
       and u.email_confirmed_at is not null
       and not coalesce(u.is_anonymous, false)
       and u.deleted_at is null
       and (u.banned_until is null or u.banned_until < now())
  );
$$;

create or replace function private.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
      from public.team_members tm
      join auth.users u on lower(u.email) = tm.email
     where u.id = (select auth.uid())
       and tm.role = 'admin'
       and u.email_confirmed_at is not null
       and not coalesce(u.is_anonymous, false)
       and u.deleted_at is null
       and (u.banned_until is null or u.banned_until < now())
  );
$$;

revoke all on function private.is_team() from public, anon;
revoke all on function private.is_admin() from public, anon;
grant execute on function private.is_team() to authenticated;
grant execute on function private.is_admin() to authenticated;

-- Point every policy at the private checks (ALTER POLICY keeps each policy in place).
alter policy team_all on public.partners    using ((select private.is_team())) with check ((select private.is_team()));
alter policy team_all on public.touches     using ((select private.is_team())) with check ((select private.is_team()));
alter policy team_all on public.events      using ((select private.is_team())) with check ((select private.is_team()));
alter policy team_all on public.lead_counts using ((select private.is_team())) with check ((select private.is_team()));
alter policy team_all on public.settings    using ((select private.is_team())) with check ((select private.is_team()));
alter policy team_read   on public.team_members using ((select private.is_team()));
alter policy admin_write on public.team_members using ((select private.is_admin())) with check ((select private.is_admin()));

-- The old public helpers stay (nothing calls them now) but are no longer callable through the API.
revoke execute on function public.is_team()  from public, anon, authenticated;
revoke execute on function public.is_admin() from public, anon, authenticated;

-- Import: same behaviour as before (replace the counts for each month + channel in the file), with input checks.
create or replace function public.replace_lead_counts(p_rows jsonb) returns integer
language plpgsql security invoker set search_path = public as $$
declare n integer;
begin
  if not private.is_team() then raise exception 'not on the Torus team' using errcode = '42501'; end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then raise exception 'expected a list of rows' using errcode = '22023'; end if;
  if jsonb_array_length(p_rows) > 5000 then raise exception 'too many rows in one import' using errcode = '22023'; end if;
  if exists (select 1 from jsonb_array_elements(p_rows) r
              where jsonb_typeof(r) <> 'object'
                 or coalesce(r->>'month', '') !~ '^\d{4}-\d{2}-01$'
                 or coalesce(r->>'via', '') = '' or coalesce(r->>'source', '') = '') then
    raise exception 'each row needs a month (YYYY-MM-01), channel and source' using errcode = '22023';
  end if;
  delete from public.lead_counts lc
   using (select distinct (r->>'month')::date as month, r->>'via' as via from jsonb_array_elements(p_rows) r) k
   where lc.month = k.month and lc.via = k.via;
  insert into public.lead_counts (month, via, source, credit_id, leads, consults, converted, revenue)
  select (r->>'month')::date, r->>'via', r->>'source', coalesce(r->>'credit_id', ''),
         coalesce((r->>'leads')::int, 0), coalesce((r->>'consults')::int, 0),
         coalesce((r->>'converted')::int, 0), coalesce((r->>'revenue')::numeric, 0)
    from jsonb_array_elements(p_rows) r;
  get diagnostics n = row_count;
  return n;
end; $$;
revoke all on function public.replace_lead_counts(jsonb) from public, anon;
grant execute on function public.replace_lead_counts(jsonb) to authenticated;
revoke all on function public.touch_updated_at() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Least privilege: signed-in users get read/write only, never TRUNCATE
--    (which skips row-level security), TRIGGER or REFERENCES. Anonymous visitors get nothing,
--    including on tables created later.
-- ---------------------------------------------------------------------------
revoke truncate, trigger, references on all tables in schema public from authenticated;
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on sequences from anon;
alter default privileges in schema public revoke execute on functions from anon;
alter default privileges in schema public revoke truncate, trigger, references on tables from authenticated;

-- ---------------------------------------------------------------------------
-- 3. Server-side input limits (the database rejects oversized or malformed values).
-- ---------------------------------------------------------------------------
do $$
declare c record;
begin
  for c in select * from (values
    ('partners', 'partners_id_format',       $c$check (id ~ '^P-[0-9]{3,6}$')$c$),
    ('partners', 'partners_activity_valid',  $c$check (activity in ('A1','A2','A3','A4','A5','D'))$c$),
    ('partners', 'partners_met_at_format',   $c$check (met_at is null or met_at ~ '^E-[0-9]{3,6}$')$c$),
    ('partners', 'partners_text_lengths',    $c$check (length(contact) <= 200 and length(org) <= 200 and length(type) <= 60 and length(specialty) <= 120 and length(city) <= 120 and length(phone) <= 40 and length(owner) <= 80 and length(next_step) <= 500)$c$),
    ('touches',  'touches_text_lengths',     $c$check (length(method) <= 40 and length(done_by) <= 80 and length(outcome) <= 80 and length(note) <= 2000)$c$),
    ('touches',  'touches_ranges',           $c$check (hours <= 1000 and cost <= 1000000 and date between date '2000-01-01' and date '2100-12-31')$c$),
    ('events',   'events_id_format',         $c$check (id ~ '^E-[0-9]{3,6}$')$c$),
    ('events',   'events_activity_valid',    $c$check (activity in ('A1','A2','A3','A4','A5','D'))$c$),
    ('events',   'events_text_lengths',      $c$check (length(name) <= 200 and length(type) <= 60 and length(format) <= 40 and length(details) <= 2000)$c$),
    ('events',   'events_ranges',            $c$check (attendees <= 100000 and signups <= 100000 and cost <= 10000000 and hours <= 10000 and date between date '2000-01-01' and date '2100-12-31')$c$),
    ('events',   'events_time_order',        $c$check (start_time is null or end_time is null or end_time > start_time)$c$),
    ('lead_counts', 'lead_counts_text',      $c$check (length(via) between 1 and 100 and length(source) between 1 and 100 and (credit_id = '' or credit_id ~ '^[PE]-[0-9]{3,6}$'))$c$),
    ('lead_counts', 'lead_counts_ranges',    $c$check (leads <= 100000 and consults <= 100000 and converted <= 100000 and revenue <= 100000000 and month between date '2000-01-01' and date '2100-12-01')$c$),
    ('team_members', 'team_members_email_format', $c$check (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 254 and length(name) <= 120)$c$),
    ('settings', 'settings_ranges',          $c$check (staff_cost <= 10000)$c$)
  ) v(tbl, name, def) loop
    if not exists (select 1 from pg_constraint where conname = c.name and conrelid = format('public.%I', c.tbl)::regclass) then
      execute format('alter table public.%I add constraint %I %s', c.tbl, c.name, c.def);
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 4. Tamper and lockout guards.
-- ---------------------------------------------------------------------------
-- created_at can't be rewritten after the fact.
create or replace function private.keep_created_at() returns trigger
language plpgsql set search_path = '' as $$
begin new.created_at := old.created_at; return new; end; $$;
do $$
declare t text;
begin
  foreach t in array array['partners','touches','events','team_members'] loop
    execute format('drop trigger if exists %I on public.%I', t || '_keep_created_at', t);
    execute format('create trigger %I before update on public.%I for each row execute function private.keep_created_at()', t || '_keep_created_at', t);
  end loop;
end $$;

-- lead_counts.updated_at stays honest too.
drop trigger if exists lead_counts_updated on public.lead_counts;
create trigger lead_counts_updated before update on public.lead_counts for each row execute function public.touch_updated_at();

-- Never remove or demote the last admin (prevents locking the team out of Settings).
create or replace function private.keep_one_admin() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.role = 'admin' and (tg_op = 'DELETE' or new.role <> 'admin' or new.email <> old.email)
     and not exists (select 1 from public.team_members where role = 'admin' and email <> old.email) then
    raise exception 'The team needs at least one admin. Make someone else an admin first.' using errcode = '42501';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end; $$;
drop trigger if exists team_members_keep_one_admin on public.team_members;
create trigger team_members_keep_one_admin before update or delete on public.team_members
  for each row execute function private.keep_one_admin();
revoke all on function private.keep_created_at() from public, anon, authenticated;
revoke all on function private.keep_one_admin() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 5. Closed sign-up, enforced in the database: an account can only be created
--    for an email that an admin has already put on the team list.
--    (Existing accounts are unaffected.)
-- ---------------------------------------------------------------------------
create or replace function private.only_team_signups() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.email is null or not exists (select 1 from public.team_members where email = lower(new.email)) then
    raise exception 'Sign-ups are closed. Ask a Torus admin to add this email to the team list first.' using errcode = '42501';
  end if;
  return new;
end; $$;
revoke all on function private.only_team_signups() from public, anon, authenticated;
grant usage on schema private to supabase_auth_admin;
grant execute on function private.only_team_signups() to supabase_auth_admin;
drop trigger if exists torus_only_team_signups on auth.users;
create trigger torus_only_team_signups before insert on auth.users
  for each row execute function private.only_team_signups();
