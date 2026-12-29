-- 지금 하는 일 보여 주기
begin;
-- AI가 지금 하는 일. 자주 바뀌므로 다른 표와 따로 두고, 앱이 짧게 물어본다
create table public.nows (
  step_id uuid primary key references public.steps on delete cascade,
  workspace_id uuid not null references public.workspaces on delete cascade,
  trail jsonb not null default '[]',
  at timestamptz not null default now()
);
alter table public.nows enable row level security;

create or replace function public.x_ver() returns int
language sql stable set search_path = '' as $$
  select 14;
$$;

create or replace function public.w_now(p_token text, p_step uuid, p_text text) returns void
language plpgsql security definer set search_path = '' as $$
declare d public.devices; s public.steps; t text := left(trim(regexp_replace(coalesce(p_text, ''), '\s+', ' ', 'g')), 90);
begin
  d := public.x_device(p_token);
  update public.devices set last_seen = now() where id = d.id;
  select * into s from public.steps where id = p_step and workspace_id = d.workspace_id and device_id = d.id and status = 'running';
  if s.id is null or t = '' then return; end if;
  insert into public.nows as n (step_id, workspace_id, trail, at) values (s.id, s.workspace_id, jsonb_build_array(t), now())
    on conflict (step_id) do update set at = now(), trail = case when n.at < s.started_at then jsonb_build_array(t) when n.trail->>-1 = t then n.trail
      else (select jsonb_agg(value order by ordinality) from jsonb_array_elements(n.trail || to_jsonb(t)) with ordinality where ordinality > jsonb_array_length(n.trail) - 11) end;
  delete from public.nows where workspace_id = s.workspace_id and at < now() - interval '1 day';
end $$;

create or replace function public.room_now(p_ws uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if public.my_role(p_ws) is null then raise exception 'no_permission'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('step', s.id, 'job', s.job_id, 'secs', greatest(0, floor(extract(epoch from now() - s.started_at)))::int,
      'trail', coalesce((select n.trail from public.nows n where n.step_id = s.id and n.at >= s.started_at), '[]')) order by s.started_at), '[]')
    from public.steps s where s.workspace_id = p_ws and s.status = 'running');
end $$;

revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.my_role(uuid), public.create_workspace(text), public.my_workspaces(), public.room_state(uuid, bigint), public.room_rev(uuid), public.room_now(uuid),
  public.send_message(uuid, text, uuid, uuid[]), public.file_new(uuid, text, text, int), public.file_put(uuid, int, text), public.file_get(uuid, uuid, int),
  public.add_schedule(uuid, text, int[], text, text, text), public.set_schedule(uuid, boolean), public.remove_schedule(uuid), public.answer_ask(uuid, boolean), public.set_browser(uuid, boolean), public.set_pcfiles(uuid, boolean), public.db_update(uuid, text, text), public.wake_new(uuid), public.wake_set(uuid, text, text), public.join_job(uuid, uuid), public.job_view(uuid, uuid), public.search_jobs(uuid, text, timestamptz), public.set_job(uuid, text, boolean, boolean), public.cancel_job(uuid), public.save_workspace(uuid, text, text),
  public.save_role(uuid, text, text, text, boolean), public.add_role(uuid, text, text, text),
  public.remove_role(uuid, text), public.set_pick(uuid, text, text), public.save_intake(uuid, text, text),
  public.gather_start(uuid), public.merge_intakes(uuid), public.set_note(bigint, boolean), public.set_ai(uuid, text, boolean), public.make_pair_code(uuid), public.make_visit_code(uuid, text), public.add_app_ai(uuid, text), public.pc_add_ai(uuid, text), public.remove_device(uuid) to authenticated;
grant execute on function public.w_pair(text, text), public.w_beat(text), public.w_now(text, uuid, text), public.w_todo(text), public.w_usage(text, text, jsonb), public.w_folders(text, jsonb, int), public.w_ask(text, uuid, text, text, text, uuid), public.w_answer(text, uuid, boolean), public.w_file(text, uuid, int), public.w_file_new(text, uuid, text, text, int), public.w_file_put(text, uuid, int, text), public.w_claim(text, jsonb), public.w_finish(text, uuid, text, text, jsonb, text),
  public.cloud_work(text), public.cloud_done(text, uuid, text, jsonb), public.visit_join(text), public.visit_work(text), public.visit_done(text, uuid, text), public.visit_share(text, text) to anon;

-- 1분마다 확인하는 시계. 켤 수 없는 곳이면 앱이 알려 준다
do $$ begin
  create extension if not exists pg_cron;
  perform cron.schedule('ai-room-wake', '* * * * *', 'select public.x_wake()');
exception when others then null;
end $$;


notify pgrst, 'reload schema';
commit;
