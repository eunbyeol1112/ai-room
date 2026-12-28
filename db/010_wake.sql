-- PC가 꺼져 있을 때 클로드 예약 작업이 대신 일한다
begin;
-- PC가 꺼져 있을 때 클로드 예약 작업을 깨우는 주소. 화면과 앱에서는 읽을 수 없다
create table public.wakes (
  workspace_id uuid primary key references public.workspaces on delete cascade,
  device_id uuid not null references public.devices on delete cascade,
  url text not null default '', key text not null default '',
  fired_at timestamptz, idle_at timestamptz, seen_at timestamptz, tries int not null default 0, err text not null default ''
);
alter table public.wakes enable row level security;
revoke all on public.wakes from anon, authenticated;

create or replace function public.x_ver() returns int
language sql stable set search_path = '' as $$
  select 10;
$$;

create or replace function public.room_state(p_ws uuid, p_after bigint default 0) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if public.my_role(p_ws) is null then raise exception 'no_permission'; end if;
  return jsonb_build_object(
    'workspace', (select jsonb_build_object('id', id, 'name', name, 'guide', guide, 'draft', guide_draft) from public.workspaces where id = p_ws),
    'me', public.my_role(p_ws), 'v', public.x_ver(),
    'wake', (select jsonb_build_object('set', url <> '', 'seen', seen_at, 'fired', fired_at, 'err', err, 'timer', exists (select 1 from pg_catalog.pg_extension where extname = 'pg_cron')) from public.wakes where workspace_id = p_ws),
    'recent', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'title', title, 'status', status, 'at', at, 'pinned', pinned) order by pinned desc, at desc), '[]') from (
        select * from public.jobs k where workspace_id = p_ws and not hidden and not exists (select 1 from public.steps g where g.job_id = k.id and g.kind in ('gather','merge')) order by pinned desc, at desc limit 60) q),
    'browser', (select browser from public.workspaces where id = p_ws), 'pcfiles', (select pcfiles from public.workspaces where id = p_ws),
    'asks', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'job', a.job_id, 'kind', a.kind, 'site', a.site, 'body', a.body, 'file', a.file, 'speaker', s.speaker, 'engine', s.ran_on, 'at', a.created_at) order by a.created_at), '[]')
        from public.asks a join public.steps s on s.id = a.step_id where a.workspace_id = p_ws and a.status = 'wait' and s.status = 'running' and a.created_at > now() - interval '15 minutes'),
    'schedules', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'body', body, 'days', days, 'time', to_char(at_time, 'HH24:MI'), 'next', next_at, 'enabled', enabled) order by enabled desc, next_at), '[]') from public.schedules where workspace_id = p_ws),
    'ais', (select jsonb_agg(jsonb_build_object('key', key, 'name', name, 'enabled', enabled, 'usage', usage, 'usage_at', usage_at) order by sort) from public.ais where workspace_id = p_ws),
    'intakes', case when public.my_role(p_ws) = 'admin' then (select coalesce(jsonb_object_agg(engine, body), '{}') from public.intakes where workspace_id = p_ws) else '{}'::jsonb end,
    'notes', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'engine', engine, 'body', body, 'ok', ok) order by ok, id desc), '[]') from (select * from public.notes where workspace_id = p_ws order by ok, id desc limit 200) q),
    'picks', (select coalesce(jsonb_agg(to_jsonb(k) - 'workspace_id' order by topic), '[]') from public.picks k where workspace_id = p_ws),
    'roles', (select jsonb_agg(to_jsonb(r) - 'workspace_id' order by sort) from public.roles r where workspace_id = p_ws),
    'devices', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'engines', engines, 'folders', folders, 'ver', ver, 'cloud', cloud,
        'visit', visit, 'wake', exists (select 1 from public.wakes k where k.device_id = d.id), 'online', exists (select 1 from public.wakes k where k.device_id = d.id and k.url <> '' and k.err = '' and k.seen_at is not null) or last_seen > now() - make_interval(mins => case when visit > 0 then visit * 2 + 5 else 3 end) or exists (select 1 from public.steps q where q.device_id = d.id
            and q.status = 'running' and q.started_at > now() - interval '65 minutes'), 'last_seen', last_seen) order by last_seen desc), '[]')
        from public.devices d where workspace_id = p_ws),
    'messages', (select coalesce(jsonb_agg(to_jsonb(q) - 'workspace_id' order by q.id), '[]') from
        (select * from public.messages where workspace_id = p_ws and id > p_after order by id desc limit 100) q),
    'jobs', (select coalesce(jsonb_agg(public.x_job_json(j) order by j.at desc), '[]')
        from (select * from public.jobs where workspace_id = p_ws order by at desc limit 30) j));
end $$;

create or replace function public.wake_new(p_ws uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare t text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''); i uuid;
begin
  perform public.x_need(p_ws, true);
  delete from public.devices where id = (select device_id from public.wakes where workspace_id = p_ws);
  insert into public.devices (workspace_id, name, token_hash, engines, cloud, last_seen)
    values (p_ws, '클로드 (PC 없이)', sha256(convert_to(t, 'UTF8')), '{claude}', true, now() - interval '1 day') returning id into i;
  insert into public.wakes (workspace_id, device_id) values (p_ws, i);
  return t;
end $$;

create or replace function public.x_fire(p_ws uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare k public.wakes; st int; body text;
begin
  select * into k from public.wakes where workspace_id = p_ws;
  begin
    begin perform extensions.http_set_curlopt('CURLOPT_TIMEOUT_MS', '20000'); exception when others then null; end;
    select status, content into st, body from extensions.http(row('POST', k.url,
      array[extensions.http_header('Authorization', 'Bearer ' || k.key), extensions.http_header('anthropic-version', '2023-06-01'), extensions.http_header('anthropic-beta', 'experimental-cc-routine-2026-04-01')],
      'application/json', '{"text":"단톡방에 새 일이 있다. 저장된 지시문대로 확인한다."}')::extensions.http_request);
  exception when others then st := 0; end;
  update public.wakes set fired_at = now(), tries = tries + 1, err = case when st = 200 then '' when st in (400, 401, 403, 404) then 'setup' when st = 429 then 'limit' else 'net' end where workspace_id = p_ws;
  return st;
end $$;

create or replace function public.wake_set(p_ws uuid, p_url text, p_key text) returns int
language plpgsql security definer set search_path = '' as $$
declare st int;
begin
  perform public.x_need(p_ws, true);
  p_url := trim(p_url); p_key := trim(p_key);
  -- 정해진 주소로만 보낸다
  if coalesce(p_url, '') !~ '^https://api\.anthropic\.com/v1/claude_code/routines/trig_[A-Za-z0-9_-]{5,80}/fire$' or coalesce(p_key, '') !~ '^sk-ant-oat[A-Za-z0-9_-]{10,250}$' then raise exception 'bad_wake'; end if;
  if (select fired_at from public.wakes where workspace_id = p_ws) > now() - interval '10 seconds' then raise exception 'wake_wait'; end if;
  update public.wakes set url = p_url, key = p_key, err = '', tries = 0, seen_at = null, idle_at = null where workspace_id = p_ws;
  if not found then raise exception 'bad_wake'; end if;
  st := public.x_fire(p_ws);
  return st;
end $$;

create or replace function public.x_wake() returns void
language plpgsql security definer set search_path = '' as $$
declare k public.wakes;
begin
  for k in select * from public.wakes where url <> '' for update skip locked loop
    begin
      -- 켜져 있는 PC나 서버가 있으면 거기서 한다
      continue when exists (select 1 from public.devices v where v.workspace_id = k.workspace_id and v.visit = 0 and v.id <> k.device_id and cardinality(v.engines) > 0
        and (v.last_seen > now() - interval '90 seconds' or v.ver < 9 and exists (select 1 from public.steps q where q.device_id = v.id and q.status = 'running' and q.started_at > now() - interval '65 minutes')));
      perform public.x_due(k.workspace_id);
      -- 중간에 끊긴 일은 다시 시킨다
      update public.steps set status = 'queued', device_id = null where workspace_id = k.workspace_id and status = 'running' and device_id = k.device_id and started_at < now() - interval '40 minutes';
      continue when exists (select 1 from public.steps where workspace_id = k.workspace_id and status = 'running' and device_id = k.device_id);
      -- 답이 없으면 점점 드물게 깨운다
      continue when k.fired_at > now() - make_interval(mins => case when k.err in ('setup','limit') then 30 else least(60, 3 * power(2, greatest(0, k.tries - 1))::int) end);
      continue when not exists (select 1 from public.ais where workspace_id = k.workspace_id and key = 'claude' and enabled);
      -- 확인했는데 할 일이 없었으면, 새 말이 있거나 15분이 지난 뒤에 다시 본다
      continue when k.idle_at > now() - interval '15 minutes' and not exists (select 1 from public.messages where workspace_id = k.workspace_id and kind = 'user' and created_at > k.idle_at);
      continue when not exists (select 1 from public.steps st join public.jobs j on j.id = st.job_id where st.workspace_id = k.workspace_id and j.status = 'open' and st.kind <> 'gather'
        and (st.status = 'queued' and st.not_before <= now()
            and not exists (select 1 from public.steps e where e.job_id = st.job_id and e.seq < st.seq and e.status in ('queued','running'))
            and not exists (select 1 from public.devices v where v.workspace_id = st.workspace_id and v.visit > 0 and st.engine = any(v.engines) and v.last_seen > now() - make_interval(mins => v.visit * 2 + 5)
              and greatest(j.at, st.not_before, (select max(e.finished_at) from public.steps e where e.job_id = st.job_id and e.seq < st.seq)) > now() - make_interval(mins => v.visit * 2 + 5))
          or st.status = 'running' and exists (select 1 from public.devices v where v.id = st.device_id and v.visit = 0 and v.ver >= 9 and v.last_seen < now() - interval '5 minutes')));
      perform public.x_fire(k.workspace_id);
    exception when others then null; end;
  end loop;
end $$;

create or replace function public.cloud_work(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare d public.devices; w jsonb; f jsonb;
begin
  d := public.x_device(p_token);
  update public.wakes set seen_at = now(), tries = 0, err = '' where device_id = d.id;
  if not found then raise exception 'bad_token'; end if;
  -- 먼저 깨어난 쪽이 일하는 중이면 겹쳐서 하지 않는다
  if exists (select 1 from public.steps where device_id = d.id and status = 'running' and started_at > now() - interval '40 minutes') then return jsonb_build_object('todo', false, 'busy', true); end if;
  for n in 1..3 loop
    w := public.w_claim(p_token, '[{"key":"claude","cloud":true}]');
    exit when w is null or not exists (select 1 from public.steps where id = (w->>'step')::uuid and kind = 'gather');
    -- 지난 기록 정리는 기록 파일이 있는 PC에서만 한다
    perform public.w_finish(p_token, (w->>'step')::uuid, 'none', '');
    w := null;
  end loop;
  if w is null then update public.wakes set idle_at = now() where device_id = d.id; return jsonb_build_object('todo', false); end if;
  f := coalesce(case when jsonb_typeof(w->'files') = 'array' then w->'files' end, '[]') || coalesce(case when jsonb_typeof(w->'outs') = 'array' then w->'outs' end, '[]');
  return jsonb_build_object('todo', true, 'step', w->>'step', 'title', w->>'title', 'files', f, 'request',
    replace(replace(w->>'prompt', '작업 폴더의 "공유자료" 폴더에', '맨 아래 "공유자료"에'), '늘 켜진 서버에서 일한다', '클라우드에서 일한다')
    || coalesce((select E'\n\n## 공유자료\n' || string_agg('### ' || key || E'가 아는 업무\n' || value, E'\n\n') from jsonb_each_text(w->'share')), ''));
end $$;

create or replace function public.cloud_done(p_token text, p_step uuid, p_answer text, p_names jsonb default '[]') returns text
language plpgsql security definer set search_path = '' as $$
declare d public.devices;
begin
  d := public.x_device(p_token);
  if not exists (select 1 from public.wakes where device_id = d.id) then raise exception 'bad_token'; end if;
  return public.w_finish(p_token, p_step, 'ok', p_answer, p_names, '클라우드');
end $$;

revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.my_role(uuid), public.create_workspace(text), public.my_workspaces(), public.room_state(uuid, bigint), public.room_rev(uuid),
  public.send_message(uuid, text, uuid, uuid[]), public.file_new(uuid, text, text, int), public.file_put(uuid, int, text), public.file_get(uuid, uuid, int),
  public.add_schedule(uuid, text, int[], text, text, text), public.set_schedule(uuid, boolean), public.remove_schedule(uuid), public.answer_ask(uuid, boolean), public.set_browser(uuid, boolean), public.set_pcfiles(uuid, boolean), public.db_update(uuid, text, text), public.wake_new(uuid), public.wake_set(uuid, text, text), public.join_job(uuid, uuid), public.job_view(uuid, uuid), public.search_jobs(uuid, text, timestamptz), public.set_job(uuid, text, boolean, boolean), public.cancel_job(uuid), public.save_workspace(uuid, text, text),
  public.save_role(uuid, text, text, text, boolean), public.add_role(uuid, text, text, text),
  public.remove_role(uuid, text), public.set_pick(uuid, text, text), public.save_intake(uuid, text, text),
  public.gather_start(uuid), public.merge_intakes(uuid), public.set_note(bigint, boolean), public.set_ai(uuid, text, boolean), public.make_pair_code(uuid), public.make_visit_code(uuid, text), public.add_app_ai(uuid, text), public.pc_add_ai(uuid, text), public.remove_device(uuid) to authenticated;
grant execute on function public.w_pair(text, text), public.w_beat(text), public.w_todo(text), public.w_usage(text, text, jsonb), public.w_folders(text, jsonb, int), public.w_ask(text, uuid, text, text, text, uuid), public.w_answer(text, uuid, boolean), public.w_file(text, uuid, int), public.w_file_new(text, uuid, text, text, int), public.w_file_put(text, uuid, int, text), public.w_claim(text, jsonb), public.w_finish(text, uuid, text, text, jsonb, text),
  public.cloud_work(text), public.cloud_done(text, uuid, text, jsonb), public.visit_join(text), public.visit_work(text), public.visit_done(text, uuid, text), public.visit_share(text, text) to anon;


-- 1분마다 확인하는 시계. 켤 수 없는 곳이면 앱이 알려 준다
do $$ begin
  create extension if not exists pg_cron;
  perform cron.schedule('ai-room-wake', '* * * * *', 'select public.x_wake()');
exception when others then null;
end $$;

notify pgrst, 'reload schema';
commit;
