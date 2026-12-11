-- Karma security & sync tests.
-- Simulates two users (A, B) and checks Row Level Security, conflict resolution, payload
-- merging, admin role checks, suspension and account deletion. Everything runs in one
-- transaction that is always rolled back: the report is raised as an error at the end.
do $$
declare
  a uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  r text := E'\n';
  n int;
  t text;
  row_ record;
  pass int := 0;
  fail int := 0;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
  values
    (a, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'test-a@karma.test', '', now(), now(), now(), '{"provider":"email"}', '{"full_name":"Tester A"}'),
    (b, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'test-b@karma.test', '', now(), now(), now(), '{"provider":"email"}', '{"full_name":"Tester B"}');

  -- 1. Sign-up trigger created profiles with names and the default role.
  select count(*) into n from public.profiles where id in (a, b) and role = 'user' and display_name like 'Tester%';
  if n = 2 then pass := pass + 1; r := r || E'PASS 1 profiles created on sign-up\n'; else fail := fail + 1; r := r || E'FAIL 1 profiles\n'; end if;

  -- ── act as A ──
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'session_id', gen_random_uuid())::text, true);
  perform set_config('role', 'authenticated', true);

  -- 2. Push two records.
  select count(*) filter (where accepted) into n from public.push_records(
    '[{"entity":"task","id":"t1","payload":{"title":"Buy milk","notes":"2L","reminderAt":"x"},"deleted":false,"client_ts":"2026-12-11T10:00:00Z"},
      {"entity":"habit","id":"h1","payload":{"name":"Run"},"deleted":false,"client_ts":"2026-12-11T10:00:00Z"}]'::jsonb, 'devA', 'ios');
  if n = 2 then pass := pass + 1; r := r || E'PASS 2 push accepted\n'; else fail := fail + 1; r := r || format(E'FAIL 2 push accepted=%s\n', n); end if;

  -- 3. Partial payload (like the web, which has no reminder) merges instead of erasing.
  perform public.push_records('[{"entity":"task","id":"t1","payload":{"title":"Buy oat milk"},"deleted":false,"client_ts":"2026-12-11T11:00:00Z"}]'::jsonb, 'devWeb', 'web');
  select payload::text into t from public.records where entity = 'task' and id = 't1';
  if t like '%Buy oat milk%' and t like '%reminderAt%' and t like '%2L%' then pass := pass + 1; r := r || E'PASS 3 payload merge keeps unknown fields\n';
  else fail := fail + 1; r := r || format(E'FAIL 3 merge %s\n', t); end if;

  -- 4. An older edit loses and gets the server copy back.
  select * into row_ from public.push_records('[{"entity":"task","id":"t1","payload":{"title":"STALE"},"deleted":false,"client_ts":"2026-12-11T09:00:00Z"}]'::jsonb, 'devB', 'macos');
  if row_.accepted = false and row_.payload ->> 'title' = 'Buy oat milk' then pass := pass + 1; r := r || E'PASS 4 older edit rejected, server copy returned\n';
  else fail := fail + 1; r := r || format(E'FAIL 4 accepted=%s title=%s\n', row_.accepted, row_.payload ->> 'title'); end if;

  -- 5. Delete = tombstone, payload kept for other devices.
  perform public.push_records('[{"entity":"habit","id":"h1","payload":{},"deleted":true,"client_ts":"2026-12-11T12:00:00Z"}]'::jsonb, 'devA', 'ios');
  select count(*) into n from public.records where entity = 'habit' and id = 'h1' and deleted and payload ->> 'name' = 'Run';
  if n = 1 then pass := pass + 1; r := r || E'PASS 5 delete stored as tombstone\n'; else fail := fail + 1; r := r || E'FAIL 5 tombstone\n'; end if;

  -- 6. A client clock far in the future is capped (can't win every conflict forever).
  select * into row_ from public.push_records('[{"entity":"tag","id":"g1","payload":{"name":"x"},"deleted":false,"client_ts":"2099-01-01T00:00:00Z"}]'::jsonb, 'devA', 'ios');
  if row_.client_ts < now() + interval '6 minutes' then pass := pass + 1; r := r || E'PASS 6 future timestamps capped\n'; else fail := fail + 1; r := r || E'FAIL 6 future ts\n'; end if;

  -- 7. Direct writes are refused (only push_records may write).
  begin
    insert into public.records (entity, id, payload, client_ts) values ('task', 'hack', '{}', now());
    fail := fail + 1; r := r || E'FAIL 7 direct insert allowed\n';
  exception when insufficient_privilege then pass := pass + 1; r := r || E'PASS 7 direct insert refused\n';
  end;

  -- 8. Users can't promote themselves.
  begin
    update public.profiles set role = 'admin' where id = a;
    fail := fail + 1; r := r || E'FAIL 8 self-promotion allowed\n';
  exception when insufficient_privilege then pass := pass + 1; r := r || E'PASS 8 role change refused\n';
  end;

  -- 9. …but can change their display name.
  update public.profiles set display_name = 'Tester A2' where id = a;
  get diagnostics n = row_count;
  if n = 1 then pass := pass + 1; r := r || E'PASS 9 display name editable\n'; else fail := fail + 1; r := r || E'FAIL 9 name\n'; end if;

  -- 10. Non-staff can't use admin functions.
  begin
    perform public.admin_overview();
    fail := fail + 1; r := r || E'FAIL 10 admin_overview allowed for user\n';
  exception when insufficient_privilege then pass := pass + 1; r := r || E'PASS 10 admin functions refused for users\n';
  end;

  -- Device registration.
  perform public.register_device('devA', 'iPhone', 'ios', '1.0 (1)');

  -- ── act as B ──
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated', 'session_id', gen_random_uuid())::text, true);
  perform set_config('role', 'authenticated', true);

  -- 11. B sees none of A's records, devices or profile.
  select (select count(*) from public.records) + (select count(*) from public.devices) + (select count(*) from public.profiles where id = a) into n;
  if n = 0 then pass := pass + 1; r := r || E'PASS 11 RLS isolates users\n'; else fail := fail + 1; r := r || format(E'FAIL 11 B sees %s rows of A\n', n); end if;

  -- 12. B pushing a record with A's id stays B's own (user_id from the token, not the client).
  perform public.push_records('[{"entity":"task","id":"t1","payload":{"title":"B task"},"deleted":false,"client_ts":"2026-12-11T13:00:00Z"}]'::jsonb, 'devB', 'web');
  perform set_config('role', 'postgres', true);
  select count(*) into n from public.records where id = 't1' and user_id = a and payload ->> 'title' = 'Buy oat milk';
  if n = 1 then pass := pass + 1; r := r || E'PASS 12 users cannot overwrite each other\n'; else fail := fail + 1; r := r || E'FAIL 12 cross-user overwrite\n'; end if;

  -- ── make A an admin; act as A ──
  update public.profiles set role = 'admin' where id = a;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);

  -- 13. Admin reads work.
  begin
    select count(*) into n from public.admin_users('karma.test', 50, 0);
    if n = 2 and (public.admin_overview() ->> 'users_total')::int >= 2 and (public.admin_sync_health() ->> 'realtime_enabled')::boolean
    then pass := pass + 1; r := r || E'PASS 13 admin dashboard, users and health\n'; else fail := fail + 1; r := r || format(E'FAIL 13 admin_users=%s\n', n); end if;
  exception when others then fail := fail + 1; r := r || format(E'FAIL 13 %s\n', sqlerrm);
  end;

  -- 14. Admin suspends B; audit log records it.
  perform public.admin_set_suspended(b, true, 'test');
  select count(*) into n from public.admin_audit_log(10) where action = 'suspend_user';
  if n = 1 then pass := pass + 1; r := r || E'PASS 14 suspension audited\n'; else fail := fail + 1; r := r || E'FAIL 14 audit\n'; end if;

  -- 15. Admin can't suspend or demote themselves.
  begin
    perform public.admin_update_user(a, null, 'user', null);
    fail := fail + 1; r := r || E'FAIL 15 self-demotion allowed\n';
  exception when insufficient_privilege then pass := pass + 1; r := r || E'PASS 15 self-demotion refused\n';
  end;

  -- ── act as suspended B ──
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);

  -- 16. Suspended accounts can't sync.
  begin
    perform public.push_records('[{"entity":"task","id":"x","payload":{},"deleted":false,"client_ts":"2026-12-11T13:00:00Z"}]'::jsonb, 'devB', 'web');
    fail := fail + 1; r := r || E'FAIL 16 suspended push allowed\n';
  exception when insufficient_privilege then pass := pass + 1; r := r || E'PASS 16 suspended account blocked\n';
  end;

  -- 17. Account deletion removes the user and all their data.
  perform public.delete_my_account();
  perform set_config('role', 'postgres', true);
  select (select count(*) from auth.users where id = b) + (select count(*) from public.records where user_id = b) + (select count(*) from public.profiles where id = b) into n;
  if n = 0 then pass := pass + 1; r := r || E'PASS 17 account deletion cascades\n'; else fail := fail + 1; r := r || format(E'FAIL 17 %s rows left\n', n); end if;

  -- 18. Anonymous visitors can't read anything.
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  perform set_config('role', 'anon', true);
  begin
    select count(*) into n from public.records;
    if n = 0 then pass := pass + 1; r := r || E'PASS 18 anonymous sees nothing\n'; else fail := fail + 1; r := r || E'FAIL 18 anon reads\n'; end if;
  exception when insufficient_privilege then pass := pass + 1; r := r || E'PASS 18 anonymous refused\n';
  end;
  perform set_config('role', 'postgres', true);

  raise exception 'KARMA TEST REPORT (rolled back): % passed, % failed%', pass, fail, r;
end $$;
