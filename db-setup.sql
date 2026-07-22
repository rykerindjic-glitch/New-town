create table if not exists wells (
  lsd text primary key,
  grp text,
  cap numeric,
  rate numeric,
  lat numeric,
  lng numeric,
  tracked boolean default false,
  inactive boolean default false
);
create table if not exists readings (
  id text primary key,
  lsd text,
  date date,
  hauled numeric,
  remaining numeric
);
alter table wells enable row level security;
alter table readings enable row level security;
drop policy if exists "anon_all_wells" on wells;
drop policy if exists "anon_all_readings" on readings;
drop policy if exists "auth_all_wells" on wells;
drop policy if exists "auth_all_readings" on readings;
create policy "auth_all_wells" on wells for all to authenticated using (true) with check (true);
create policy "readings_sel" on readings for select to authenticated using (true);
create policy "readings_ins" on readings for insert to authenticated with check (true);
create policy "readings_upd" on readings for update to authenticated using (true) with check (true);
-- Deletes require the current app: it sends x-pl-build on every request, old builds don't.
-- The old builds silently bulk-deleted rows via sync diffs; their requests carry no header, so the
-- DB refuses them. This blocks BUILDS, not people — every dispatcher keeps full delete control,
-- including deleting entries other people logged, through the current app.
drop policy if exists "readings_del_own" on readings;
drop policy if exists "readings_del_admin" on readings;
create policy "readings_del_current_app" on readings for delete to authenticated
  using ( coalesce(current_setting('request.headers', true)::json ->> 'x-pl-build','') <> '' );

-- INCREMENTAL SYNC: devices pull only rows changed since their last sync instead of the whole table.
alter table readings add column if not exists updated_at timestamptz not null default now();
alter table readings add column if not exists deleted boolean not null default false;
alter table readings add column if not exists rtime text;
alter table wells add column if not exists inactive boolean default false;
create index if not exists readings_updated_idx on readings (updated_at);
create or replace function pl_touch_updated() returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;
drop trigger if exists readings_touch_upd on readings;
create trigger readings_touch_upd before update on readings for each row execute function pl_touch_updated();
drop trigger if exists readings_touch_ins on readings;
create trigger readings_touch_ins before insert on readings for each row execute function pl_touch_updated();

create table if not exists audit_log (
  id bigint generated always as identity primary key,
  at timestamptz default now(),
  user_email text default (auth.jwt() ->> 'email'),
  action text,
  lsd text,
  details jsonb
);
alter table audit_log enable row level security;
drop policy if exists "audit_insert" on audit_log;
drop policy if exists "audit_select" on audit_log;
create policy "audit_insert" on audit_log for insert to authenticated with check (true);
create policy "audit_select" on audit_log for select to authenticated using ((auth.jwt() ->> 'email') = 'PUT_YOUR_LOGIN_EMAIL_HERE');
