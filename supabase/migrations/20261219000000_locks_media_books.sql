-- Karma: locked lists & tasks, vision board images, books.
--
-- 1. New synced entities: 'book' and 'manifest_image'.
-- 2. push_records:
--    • A payload carrying "_replace": true replaces the stored payload instead of merging
--      into it. Locking a task uses this, so no plain-text field (from any platform)
--      survives next to the encrypted copy.
--    • Tombstones keep only the fields that link a child to its parent, so deleted
--      content (and content removed when a task is locked) isn't kept on the server.
-- 3. A private Storage bucket "media" for vision-board pictures and book covers. Each user
--    can only read and write files under a folder named after their user id.

-- ───────────────────────── 1. Entities ─────────────────────────

alter table public.records drop constraint if exists records_entity_check;
alter table public.records add constraint records_entity_check check (entity in (
  'list', 'section', 'tag', 'task', 'checklist_item',
  'habit', 'habit_log', 'focus_session', 'countdown',
  'manifestation', 'manifest_milestone', 'manifest_entry', 'manifest_note', 'manifest_image',
  'book', 'settings'));

-- ───────────────────────── 2. push_records ─────────────────────────

create or replace function public.tombstone_payload(p jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select coalesce(jsonb_object_agg(key, value), '{}'::jsonb)
  from jsonb_each(coalesce(p, '{}'::jsonb))
  where key in ('taskId', 'habitId', 'manifestationId', 'day')
$$;
revoke all on function public.tombstone_payload(jsonb) from public, anon;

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
  v_deleted   boolean;
  v_payload   jsonb;
  v_replace   boolean;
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
    v_entity  := v_change ->> 'entity';
    v_id      := v_change ->> 'id';
    -- A device clock far in the future must not win every conflict forever.
    v_ts      := least(coalesce((v_change ->> 'client_ts')::timestamptz, now()), now() + interval '5 minutes');
    v_deleted := coalesce((v_change ->> 'deleted')::boolean, false);
    v_payload := case when jsonb_typeof(v_change -> 'payload') = 'object' then v_change -> 'payload' else '{}'::jsonb end;
    v_replace := coalesce((v_payload ->> '_replace')::boolean, false);
    v_payload := v_payload - '_replace';
    if v_deleted then v_payload := public.tombstone_payload(v_payload); end if;
    v_total   := v_total + 1;

    insert into public.records as t (user_id, entity, id, payload, deleted, client_ts, device_id)
    values (v_uid, v_entity, v_id, v_payload, v_deleted, v_ts, left(p_device, 80))
    on conflict on constraint records_pkey do update
      set payload    = case
                         when excluded.deleted then public.tombstone_payload(t.payload)
                         when v_replace then excluded.payload
                         else t.payload || excluded.payload
                       end,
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

-- Existing tombstones: drop the content they still carried.
update public.records set payload = public.tombstone_payload(payload)
where deleted and payload <> public.tombstone_payload(payload);

-- ───────────────────────── 3. Media storage ─────────────────────────

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('media', 'media', false, 6291456, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Karma media: read own" on storage.objects;
drop policy if exists "Karma media: add own" on storage.objects;
drop policy if exists "Karma media: change own" on storage.objects;
drop policy if exists "Karma media: delete own" on storage.objects;

create policy "Karma media: read own" on storage.objects for select to authenticated
  using (bucket_id = 'media' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "Karma media: add own" on storage.objects for insert to authenticated
  with check (bucket_id = 'media' and (storage.foldername(name))[1] = (select auth.uid())::text
              and not public.is_suspended());

create policy "Karma media: change own" on storage.objects for update to authenticated
  using (bucket_id = 'media' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'media' and (storage.foldername(name))[1] = (select auth.uid())::text
              and not public.is_suspended());

create policy "Karma media: delete own" on storage.objects for delete to authenticated
  using (bucket_id = 'media' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- Storage use per user, for the admin portal.
create or replace function public.admin_media_usage(p_user uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_staff();
  return (select jsonb_build_object('files', count(*), 'bytes', coalesce(sum((metadata ->> 'size')::bigint), 0))
          from storage.objects where bucket_id = 'media' and (storage.foldername(name))[1] = p_user::text);
end $$;
revoke all on function public.admin_media_usage(uuid) from public, anon;
grant execute on function public.admin_media_usage(uuid) to authenticated;
