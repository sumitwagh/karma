-- Karma cloud backend: accounts, offline-first sync, devices, activity, errors, admin.
--
-- Design
-- * Every synced object (task, habit, check-in, list, …) is one row in public.records,
--   keyed by (user_id, entity, id). The payload is JSON in a shared format that the iPhone,
--   Mac and web apps all read and write (see docs/SYNC.md).
-- * Clients never write records directly. They call push_records(), which applies
--   last-writer-wins per record using the time the edit was made on the device (client_ts),
--   merges payload keys (so a client that doesn't know a field never erases it), and
--   returns the server's copy for any change that lost, so every device converges.
-- * Deletes are tombstones (deleted = true) so offline devices learn about them; tombstones
--   older than 90 days are purged nightly.
-- * Row Level Security: a user can only ever read their own rows. Admin data is reachable
--   only through SECURITY DEFINER functions that check the caller's role first.

-- ───────────────────────── Profiles & roles ─────────────────────────

create table public.profiles (
  id               uuid primary key references auth.users (id) on delete cascade,
  display_name     text not null default '' check (char_length(display_name) <= 80),
  role             text not null default 'user' check (role in ('user', 'support', 'admin')),
  plan             text not null default 'free' check (plan in ('free', 'pro')),
  suspended        boolean not null default false,
  suspended_reason text check (char_length(suspended_reason) <= 500),
  created_at       timestamptz not null default now(),
  last_seen_at     timestamptz
);
comment on table public.profiles is 'One row per account. role/plan/suspended are only changed by admins.';

alter table public.profiles enable row level security;

create policy "Users read their own profile" on public.profiles
  for select to authenticated using (id = (select auth.uid()));
create policy "Users update their own profile" on public.profiles
  for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- Users may change their display name only, never role, plan or suspension.
revoke insert, update, delete on public.profiles from anon, authenticated;
grant select on public.profiles to authenticated;
grant update (display_name) on public.profiles to authenticated;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    left(coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name', ''), 80)
  )
  on conflict (id) do nothing;
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Role helpers (used by RLS and admin functions).
create or replace function public.is_staff()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and role in ('support', 'admin') and not suspended
  )
$$;

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and role = 'admin' and not suspended
  )
$$;

create or replace function public.is_suspended()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select suspended from public.profiles where id = (select auth.uid())), false)
$$;

-- ───────────────────────── Synced records ─────────────────────────

create table public.records (
  user_id    uuid not null default auth.uid() references auth.users (id) on delete cascade,
  entity     text not null check (entity in (
               'list', 'section', 'tag', 'task', 'checklist_item',
               'habit', 'habit_log', 'focus_session', 'countdown',
               'manifestation', 'manifest_milestone', 'manifest_entry', 'manifest_note',
               'settings')),
  id         text not null check (char_length(id) between 1 and 80),
  payload    jsonb not null default '{}'::jsonb check (pg_column_size(payload) <= 65536),
  deleted    boolean not null default false,
  client_ts  timestamptz not null,
  device_id  text check (char_length(device_id) <= 80),
  updated_at timestamptz not null default now(),
  primary key (user_id, entity, id)
);
comment on table public.records is 'Every synced object, one row each. Written only through push_records().';

create index records_user_updated_idx on public.records (user_id, updated_at);
create index records_tombstones_idx on public.records (updated_at) where deleted;

alter table public.records enable row level security;
alter table public.records replica identity full;

create policy "Users read their own records" on public.records
  for select to authenticated using (user_id = (select auth.uid()));

revoke insert, update, delete on public.records from anon, authenticated;
grant select on public.records to authenticated;

-- Realtime: devices subscribe to their own rows (RLS applies to the stream).
alter publication supabase_realtime add table public.records;

-- ───────────────────────── Activity (for analytics) ─────────────────────────

create table public.activity_daily (
  user_id   uuid not null references auth.users (id) on delete cascade,
  day       date not null,
  platform  text not null check (platform in ('ios', 'macos', 'web')),
  pushes    integer not null default 0,
  changes   integer not null default 0,
  conflicts integer not null default 0,
  opens     integer not null default 0,
  primary key (user_id, day, platform)
);
alter table public.activity_daily enable row level security;
revoke all on public.activity_daily from anon, authenticated;
create index activity_daily_day_idx on public.activity_daily (day);

create or replace function public.bump_activity(p_platform text, p_pushes int, p_changes int, p_conflicts int, p_opens int)
returns void language sql security definer set search_path = '' as $$
  insert into public.activity_daily as a (user_id, day, platform, pushes, changes, conflicts, opens)
  values ((select auth.uid()), (now() at time zone 'utc')::date, p_platform, p_pushes, p_changes, p_conflicts, p_opens)
  on conflict (user_id, day, platform) do update
    set pushes = a.pushes + excluded.pushes,
        changes = a.changes + excluded.changes,
        conflicts = a.conflicts + excluded.conflicts,
        opens = a.opens + excluded.opens
$$;
revoke all on function public.bump_activity(text, int, int, int, int) from public, anon, authenticated;

-- ───────────────────────── push_records: the only write path ─────────────────────────

create or replace function public.push_records(p_changes jsonb, p_device text default null, p_platform text default 'web')
returns table (entity text, id text, payload jsonb, deleted boolean, client_ts timestamptz, updated_at timestamptz, accepted boolean)
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_uid       uuid := (select auth.uid());
  v_change    jsonb;
  v_entity    text;
  v_id        text;
  v_ts        timestamptz;
  v_row       public.records%rowtype;
  v_total     int := 0;
  v_conflicts int := 0;
begin
  if v_uid is null then
    raise exception 'Not signed in' using errcode = '28000';
  end if;
  if public.is_suspended() then
    raise exception 'This account is suspended' using errcode = '42501';
  end if;
  if jsonb_typeof(p_changes) <> 'array' or jsonb_array_length(p_changes) > 500 then
    raise exception 'Send between 1 and 500 changes at a time' using errcode = '22023';
  end if;
  if p_platform not in ('ios', 'macos', 'web') then
    p_platform := 'web';
  end if;

  for v_change in select value from jsonb_array_elements(p_changes) loop
    v_entity := v_change ->> 'entity';
    v_id     := v_change ->> 'id';
    -- A device clock far in the future must not win every conflict forever.
    v_ts     := least(coalesce((v_change ->> 'client_ts')::timestamptz, now()), now() + interval '5 minutes');
    v_total  := v_total + 1;

    insert into public.records as t (user_id, entity, id, payload, deleted, client_ts, device_id)
    values (
      v_uid, v_entity, v_id,
      case when jsonb_typeof(v_change -> 'payload') = 'object' then v_change -> 'payload' else '{}'::jsonb end,
      coalesce((v_change ->> 'deleted')::boolean, false),
      v_ts, left(p_device, 80)
    )
    on conflict on constraint records_pkey do update
      set payload    = case when excluded.deleted then t.payload else t.payload || excluded.payload end,
          deleted    = excluded.deleted,
          client_ts  = excluded.client_ts,
          device_id  = excluded.device_id,
          updated_at = now()
      where t.client_ts <= excluded.client_ts
    returning * into v_row;

    if found then
      entity := v_row.entity; id := v_row.id; payload := v_row.payload; deleted := v_row.deleted;
      client_ts := v_row.client_ts; updated_at := v_row.updated_at; accepted := true;
    else
      -- The server already holds a newer edit: send it back so the device adopts it.
      select r.* into v_row from public.records r
        where r.user_id = v_uid and r.entity = v_entity and r.id = v_id;
      entity := v_row.entity; id := v_row.id; payload := v_row.payload; deleted := v_row.deleted;
      client_ts := v_row.client_ts; updated_at := v_row.updated_at; accepted := false;
      v_conflicts := v_conflicts + 1;
    end if;
    return next;
  end loop;

  perform public.bump_activity(p_platform, 1, v_total, v_conflicts, 0);
end $$;

revoke all on function public.push_records(jsonb, text, text) from public, anon;
grant execute on function public.push_records(jsonb, text, text) to authenticated;

-- ───────────────────────── Devices & sessions ─────────────────────────

create table public.devices (
  user_id      uuid not null default auth.uid() references auth.users (id) on delete cascade,
  device_id    text not null check (char_length(device_id) between 1 and 80),
  name         text not null default '' check (char_length(name) <= 80),
  platform     text not null check (platform in ('ios', 'macos', 'web')),
  app_version  text not null default '' check (char_length(app_version) <= 40),
  session_id   uuid,
  created_at   timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  primary key (user_id, device_id)
);
alter table public.devices enable row level security;
create policy "Users read their own devices" on public.devices
  for select to authenticated using (user_id = (select auth.uid()));
revoke insert, update, delete on public.devices from anon, authenticated;
grant select on public.devices to authenticated;

-- Called when an app opens or signs in. Records the device, its login session and activity.
create or replace function public.register_device(p_device text, p_name text, p_platform text, p_version text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid     uuid := (select auth.uid());
  v_session uuid := nullif((select auth.jwt()) ->> 'session_id', '')::uuid;
begin
  if v_uid is null then raise exception 'Not signed in' using errcode = '28000'; end if;
  if p_platform not in ('ios', 'macos', 'web') then raise exception 'Unknown platform' using errcode = '22023'; end if;

  insert into public.devices as d (user_id, device_id, name, platform, app_version, session_id, last_seen_at)
  values (v_uid, left(p_device, 80), left(coalesce(p_name, ''), 80), p_platform, left(coalesce(p_version, ''), 40), v_session, now())
  on conflict (user_id, device_id) do update
    set name = excluded.name, platform = excluded.platform, app_version = excluded.app_version,
        session_id = coalesce(excluded.session_id, d.session_id), last_seen_at = now();

  update public.profiles set last_seen_at = now() where id = v_uid;
  perform public.bump_activity(p_platform, 0, 0, 0, 1);
end $$;
revoke all on function public.register_device(text, text, text, text) from public, anon;
grant execute on function public.register_device(text, text, text, text) to authenticated;

-- Sign one of your other devices out: ends its login session so it can't refresh its token.
create or replace function public.sign_out_device(p_device text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid     uuid := (select auth.uid());
  v_session uuid;
begin
  if v_uid is null then raise exception 'Not signed in' using errcode = '28000'; end if;
  select session_id into v_session from public.devices where user_id = v_uid and device_id = p_device;
  if v_session is not null then
    delete from auth.sessions where id = v_session and user_id = v_uid;
  end if;
  delete from public.devices where user_id = v_uid and device_id = p_device;
end $$;
revoke all on function public.sign_out_device(text) from public, anon;
grant execute on function public.sign_out_device(text) to authenticated;

-- ───────────────────────── Client error reports ─────────────────────────

create table public.client_errors (
  id          bigint generated always as identity primary key,
  user_id     uuid default auth.uid() references auth.users (id) on delete set null,
  platform    text not null check (platform in ('ios', 'macos', 'web')),
  app_version text not null default '' check (char_length(app_version) <= 40),
  kind        text not null default 'error' check (kind in ('error', 'sync', 'auth', 'crash')),
  message     text not null check (char_length(message) <= 2000),
  context     jsonb not null default '{}'::jsonb check (pg_column_size(context) <= 8192),
  created_at  timestamptz not null default now()
);
create index client_errors_created_idx on public.client_errors (created_at desc);
alter table public.client_errors enable row level security;
create policy "Signed-in users can report errors" on public.client_errors
  for insert to authenticated with check (user_id = (select auth.uid()));
revoke all on public.client_errors from anon;
grant insert (platform, app_version, kind, message, context) on public.client_errors to authenticated;

-- ───────────────────────── Account deletion ─────────────────────────

-- Deletes the caller's account. Records, devices, activity and the profile go with it
-- (on delete cascade). The delete-account Edge Function also revokes Sign in with Apple.
create or replace function public.delete_my_account()
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null then raise exception 'Not signed in' using errcode = '28000'; end if;
  delete from auth.users where id = v_uid;
end $$;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

-- ───────────────────────── Admin: audit log ─────────────────────────

create table public.admin_audit (
  id         bigint generated always as identity primary key,
  admin_id   uuid references auth.users (id) on delete set null,
  action     text not null,
  target_id  uuid,
  details    jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
alter table public.admin_audit enable row level security;
revoke all on public.admin_audit from anon, authenticated;

create or replace function public.require_staff()
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_staff() then raise exception 'Not authorised' using errcode = '42501'; end if;
end $$;

create or replace function public.require_admin()
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'Not authorised' using errcode = '42501'; end if;
end $$;

-- ───────────────────────── Admin: read functions (support + admin) ─────────────────────────

create or replace function public.admin_overview()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v jsonb;
begin
  perform public.require_staff();
  select jsonb_build_object(
    'users_total',      (select count(*) from auth.users),
    'users_new_7d',     (select count(*) from auth.users where created_at > now() - interval '7 days'),
    'users_new_30d',    (select count(*) from auth.users where created_at > now() - interval '30 days'),
    'users_suspended',  (select count(*) from public.profiles where suspended),
    'active_1d',        (select count(distinct user_id) from public.activity_daily where day >= current_date),
    'active_7d',        (select count(distinct user_id) from public.activity_daily where day > current_date - 7),
    'active_30d',       (select count(distinct user_id) from public.activity_daily where day > current_date - 30),
    'plans',            (select coalesce(jsonb_object_agg(plan, n), '{}'::jsonb) from (select plan, count(*) n from public.profiles group by plan) p),
    'roles',            (select coalesce(jsonb_object_agg(role, n), '{}'::jsonb) from (select role, count(*) n from public.profiles group by role) r),
    'providers',        (select coalesce(jsonb_object_agg(provider, n), '{}'::jsonb) from (
                           select coalesce(raw_app_meta_data ->> 'provider', 'email') provider, count(*) n from auth.users group by 1) x),
    'devices',          (select coalesce(jsonb_object_agg(platform, n), '{}'::jsonb) from (
                           select platform, count(*) n from public.devices where last_seen_at > now() - interval '30 days' group by platform) d),
    'records_total',    (select count(*) from public.records where not deleted),
    'records_by_entity',(select coalesce(jsonb_object_agg(entity, n), '{}'::jsonb) from (
                           select entity, count(*) n from public.records where not deleted group by entity) e),
    'changes_24h',      (select count(*) from public.records where updated_at > now() - interval '24 hours'),
    'errors_24h',       (select count(*) from public.client_errors where created_at > now() - interval '24 hours'),
    'signups_30d',      (select coalesce(jsonb_agg(jsonb_build_object('day', d, 'n', n) order by d), '[]'::jsonb) from (
                           select g::date d, (select count(*) from auth.users u where u.created_at::date = g::date) n
                           from generate_series(current_date - 29, current_date, interval '1 day') g) s),
    'active_series_30d',(select coalesce(jsonb_agg(jsonb_build_object('day', d, 'n', n) order by d), '[]'::jsonb) from (
                           select g::date d, (select count(distinct a.user_id) from public.activity_daily a where a.day = g::date) n
                           from generate_series(current_date - 29, current_date, interval '1 day') g) s)
  ) into v;
  return v;
end $$;

create or replace function public.admin_users(p_search text default '', p_limit int default 50, p_offset int default 0)
returns table (
  id uuid, email text, display_name text, role text, plan text, suspended boolean,
  provider text, created_at timestamptz, last_sign_in_at timestamptz, last_seen_at timestamptz,
  records bigint, devices bigint, total bigint
)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  perform public.require_staff();
  return query
    with filtered as (
      select u.id, u.email::text, p.display_name, p.role, p.plan, p.suspended,
             coalesce(u.raw_app_meta_data ->> 'provider', 'email') provider,
             u.created_at, u.last_sign_in_at, p.last_seen_at
      from auth.users u join public.profiles p on p.id = u.id
      where coalesce(p_search, '') = ''
         or u.email ilike '%' || p_search || '%'
         or p.display_name ilike '%' || p_search || '%'
         or u.id::text = p_search
    )
    select f.*,
           (select count(*) from public.records r where r.user_id = f.id and not r.deleted),
           (select count(*) from public.devices d where d.user_id = f.id),
           count(*) over ()
    from filtered f
    order by f.created_at desc
    limit least(greatest(p_limit, 1), 200) offset greatest(p_offset, 0);
end $$;

create or replace function public.admin_user_detail(p_user uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v jsonb;
begin
  perform public.require_staff();
  select jsonb_build_object(
    'user', (select jsonb_build_object(
               'id', u.id, 'email', u.email, 'created_at', u.created_at, 'last_sign_in_at', u.last_sign_in_at,
               'email_confirmed_at', u.email_confirmed_at, 'provider', coalesce(u.raw_app_meta_data ->> 'provider', 'email'),
               'display_name', p.display_name, 'role', p.role, 'plan', p.plan, 'suspended', p.suspended,
               'suspended_reason', p.suspended_reason, 'last_seen_at', p.last_seen_at)
             from auth.users u join public.profiles p on p.id = u.id where u.id = p_user),
    'devices', (select coalesce(jsonb_agg(jsonb_build_object('device_id', device_id, 'name', name, 'platform', platform,
               'app_version', app_version, 'last_seen_at', last_seen_at, 'created_at', created_at) order by last_seen_at desc), '[]'::jsonb)
               from public.devices where user_id = p_user),
    'records', (select coalesce(jsonb_object_agg(entity, n), '{}'::jsonb) from (
               select entity, count(*) n from public.records where user_id = p_user and not deleted group by entity) e),
    'activity', (select coalesce(jsonb_agg(jsonb_build_object('day', day, 'platform', platform, 'pushes', pushes,
               'changes', changes, 'conflicts', conflicts, 'opens', opens) order by day desc), '[]'::jsonb)
               from public.activity_daily where user_id = p_user and day > current_date - 30),
    'errors', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'platform', platform, 'kind', kind, 'message', message,
               'created_at', created_at) order by created_at desc), '[]'::jsonb)
               from (select * from public.client_errors where user_id = p_user order by created_at desc limit 20) e)
  ) into v;
  return v;
end $$;

create or replace function public.admin_errors(p_platform text default null, p_kind text default null, p_limit int default 100, p_offset int default 0)
returns table (id bigint, user_id uuid, email text, platform text, app_version text, kind text, message text, context jsonb, created_at timestamptz, total bigint)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  perform public.require_staff();
  return query
    select e.id, e.user_id, u.email::text, e.platform, e.app_version, e.kind, e.message, e.context, e.created_at, count(*) over ()
    from public.client_errors e left join auth.users u on u.id = e.user_id
    where (p_platform is null or e.platform = p_platform) and (p_kind is null or e.kind = p_kind)
    order by e.created_at desc
    limit least(greatest(p_limit, 1), 500) offset greatest(p_offset, 0);
end $$;

create or replace function public.admin_sync_health()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v jsonb;
begin
  perform public.require_staff();
  select jsonb_build_object(
    'database_bytes',   pg_database_size(current_database()),
    'records_bytes',    pg_total_relation_size('public.records'),
    'records_rows',     (select count(*) from public.records),
    'tombstones',       (select count(*) from public.records where deleted),
    'realtime_enabled', exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'records'),
    'changes_by_hour',  (select coalesce(jsonb_agg(jsonb_build_object('hour', h, 'n', n) order by h), '[]'::jsonb) from (
                          select date_trunc('hour', g) h,
                                 (select count(*) from public.records r where r.updated_at >= g and r.updated_at < g + interval '1 hour') n
                          from generate_series(date_trunc('hour', now()) - interval '23 hours', date_trunc('hour', now()), interval '1 hour') g) s),
    'pushes_14d',       (select coalesce(jsonb_agg(jsonb_build_object('day', day, 'pushes', p, 'changes', c, 'conflicts', k) order by day), '[]'::jsonb) from (
                          select day, sum(pushes) p, sum(changes) c, sum(conflicts) k from public.activity_daily
                          where day > current_date - 14 group by day) s),
    'stale_devices',    (select count(*) from public.devices where last_seen_at < now() - interval '30 days'),
    'errors_by_kind_7d',(select coalesce(jsonb_object_agg(kind, n), '{}'::jsonb) from (
                          select kind, count(*) n from public.client_errors where created_at > now() - interval '7 days' group by kind) k)
  ) into v;
  return v;
end $$;

create or replace function public.admin_audit_log(p_limit int default 100)
returns table (id bigint, admin_email text, action text, target_id uuid, target_email text, details jsonb, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  perform public.require_staff();
  return query
    select a.id, au.email::text, a.action, a.target_id, tu.email::text, a.details, a.created_at
    from public.admin_audit a
    left join auth.users au on au.id = a.admin_id
    left join auth.users tu on tu.id = a.target_id
    order by a.created_at desc limit least(greatest(p_limit, 1), 500);
end $$;

-- ───────────────────────── Admin: write functions (admin only) ─────────────────────────

create or replace function public.admin_update_user(p_user uuid, p_display_name text default null, p_role text default null, p_plan text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_admin();
  if p_role is not null and p_role not in ('user', 'support', 'admin') then raise exception 'Unknown role' using errcode = '22023'; end if;
  if p_plan is not null and p_plan not in ('free', 'pro') then raise exception 'Unknown plan' using errcode = '22023'; end if;
  if p_user = (select auth.uid()) and p_role is not null and p_role <> 'admin' then
    raise exception 'You cannot remove your own admin role' using errcode = '42501';
  end if;
  update public.profiles
    set display_name = coalesce(left(p_display_name, 80), display_name),
        role = coalesce(p_role, role),
        plan = coalesce(p_plan, plan)
    where id = p_user;
  insert into public.admin_audit (admin_id, action, target_id, details)
  values ((select auth.uid()), 'update_user', p_user,
          jsonb_strip_nulls(jsonb_build_object('display_name', p_display_name, 'role', p_role, 'plan', p_plan)));
end $$;

create or replace function public.admin_set_suspended(p_user uuid, p_suspended boolean, p_reason text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_admin();
  if p_user = (select auth.uid()) then raise exception 'You cannot suspend yourself' using errcode = '42501'; end if;
  update public.profiles
    set suspended = p_suspended, suspended_reason = case when p_suspended then left(p_reason, 500) end
    where id = p_user;
  -- Block sign-in and end every session so the suspension takes effect everywhere.
  update auth.users set banned_until = case when p_suspended then 'infinity'::timestamptz end where id = p_user;
  if p_suspended then
    delete from auth.sessions where user_id = p_user;
  end if;
  insert into public.admin_audit (admin_id, action, target_id, details)
  values ((select auth.uid()), case when p_suspended then 'suspend_user' else 'unsuspend_user' end, p_user,
          jsonb_strip_nulls(jsonb_build_object('reason', p_reason)));
end $$;

create or replace function public.admin_sign_out_user(p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_admin();
  delete from auth.sessions where user_id = p_user;
  insert into public.admin_audit (admin_id, action, target_id) values ((select auth.uid()), 'sign_out_user', p_user);
end $$;

create or replace function public.admin_delete_user(p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_admin();
  if p_user = (select auth.uid()) then raise exception 'Delete your own account from the app instead' using errcode = '42501'; end if;
  insert into public.admin_audit (admin_id, action, target_id, details)
  values ((select auth.uid()), 'delete_user', p_user,
          jsonb_build_object('email', (select email from auth.users where id = p_user)));
  delete from auth.users where id = p_user;
end $$;

-- Only signed-in users may call admin functions; each one checks the role itself.
do $$
declare f text;
begin
  foreach f in array array[
    'admin_overview()', 'admin_users(text, int, int)', 'admin_user_detail(uuid)',
    'admin_errors(text, text, int, int)', 'admin_sync_health()', 'admin_audit_log(int)',
    'admin_update_user(uuid, text, text, text)', 'admin_set_suspended(uuid, boolean, text)',
    'admin_sign_out_user(uuid)', 'admin_delete_user(uuid)',
    'is_staff()', 'is_admin()', 'is_suspended()', 'require_staff()', 'require_admin()'
  ] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- ───────────────────────── Retention ─────────────────────────

create extension if not exists pg_cron;

-- Nightly: purge tombstones after 90 days, error reports after 90 days, activity after 400 days.
select cron.schedule('karma-retention', '17 3 * * *', $$
  delete from public.records where deleted and updated_at < now() - interval '90 days';
  delete from public.client_errors where created_at < now() - interval '90 days';
  delete from public.activity_daily where day < current_date - 400;
  delete from public.devices where last_seen_at < now() - interval '180 days';
$$);

-- ───────────────────────── Sign in with Apple tokens ─────────────────────────

-- Apple's refresh token for accounts that use Sign in with Apple, kept so that deleting the
-- account can revoke Karma's access (App Store Review Guideline 5.1.1(v)). Only the Edge
-- Functions (service role) can read or write this table.
create table public.apple_tokens (
  user_id       uuid primary key references auth.users (id) on delete cascade,
  refresh_token text not null,
  client_id     text not null,
  updated_at    timestamptz not null default now()
);
alter table public.apple_tokens enable row level security;
revoke all on public.apple_tokens from anon, authenticated;

-- Sign out every other device: ends all of the caller's sessions except the current one.
create or replace function public.sign_out_other_devices(p_device text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid     uuid := (select auth.uid());
  v_session uuid := nullif((select auth.jwt()) ->> 'session_id', '')::uuid;
begin
  if v_uid is null then raise exception 'Not signed in' using errcode = '28000'; end if;
  delete from auth.sessions where user_id = v_uid and (v_session is null or id <> v_session);
  delete from public.devices where user_id = v_uid and device_id <> p_device;
end $$;
revoke all on function public.sign_out_other_devices(text) from public, anon;
grant execute on function public.sign_out_other_devices(text) to authenticated;
