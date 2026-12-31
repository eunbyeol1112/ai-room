-- 답을 자르지 않고 대화방에 모두 올리기
begin;
create or replace function public.x_ver() returns int
language sql stable set search_path = '' as $$
  select 18;
$$;

create or replace function public.w_finish(p_token text, p_step uuid, p_state text, p_output text, p_files jsonb default '[]', p_model text default '') returns text
language plpgsql security definer set search_path = '' as $$
declare d public.devices; s public.steps; j public.jobs; o text := left(coalesce(p_output, ''), 60000);
        x jsonb; it jsonb; n int := 0; mk public.steps; last_role text := ''; lv text; hi int := 0; k text; v text; tp text; pk public.picks; e text; cand text[]; rq record; tk text; te text; tn text; body text; t0 int; sy text; nj uuid; sc public.schedules;
begin
  d := public.x_device(p_token);
  select * into s from public.steps where id = p_step and workspace_id = d.workspace_id for update;
  if s.id is null or s.status <> 'running' or s.device_id is distinct from d.id then return 'ignored'; end if;
  select * into j from public.jobs where id = s.job_id for update;
  if jsonb_typeof(p_files) is distinct from 'array' then p_files := '[]'; end if;
  -- 이번 말로 시작한 단계는 t0부터다
  select seq, say into t0, sy from public.steps where job_id = j.id and say <> '' and seq <= s.seq order by seq desc limit 1;
  t0 := coalesce(t0, 0); sy := coalesce(sy, j.request);
  update public.steps set model = left(coalesce(p_model, ''), 60) where id = s.id;

  -- 회의에서는 한 명이 답을 못 해도 나머지끼리 정한다
  if s.kind = 'bid' then
    begin x := substring(o from '\{.*\}')::jsonb; exception when others then x := null; end;
    if p_state = 'ok' and coalesce(x->>'pick', '') <> '' and coalesce(x->>'score', '') ~ '^\d{1,2}(\.\d+)?$' then
      update public.steps set status = 'done', finished_at = now(), output = jsonb_build_object('pick', x->>'pick',
        'score', least(10, round((x->>'score')::numeric))::int, 'reason', left(coalesce(x->>'reason', ''), 80))::text where id = s.id;
    else
      update public.steps set status = 'skipped', finished_at = now() where id = s.id;
    end if;
    perform public.x_settle(j.id);
    return 'ok';
  end if;

  -- 기록 정리는 조금씩 나눠 읽는다
  if s.kind = 'gather' and p_state = 'more' then
    update public.steps set status = 'queued', tries = 0, device_id = null, output = left(o, 200) where id = s.id;
    return 'more';
  elsif s.kind = 'gather' and p_state = 'none' then
    update public.steps set status = 'skipped', output = '읽을 기록 없음', finished_at = now() where id = s.id;
    update public.jobs set status = 'cancelled', done_at = now() where id = j.id;
    insert into public.messages (workspace_id, job_id, kind, body) values (s.workspace_id, j.id, 'system',
      s.speaker || case when exists (select 1 from public.intakes i where i.workspace_id = s.workspace_id and i.engine = s.ran_on and trim(i.body) <> '') then '가 새로 읽을 기록 파일이 없어서 저장된 내용을 그대로 뒀어요.' else '의 기록이 아직 없어요.' end
      || ' 앱에서 내려받은 파일을 PC 작업 폴더의 [각자 기록 > ' || s.speaker || ']에 넣고 다시 눌러 주세요.');
    return 'none';
  end if;

  -- 의견을 못 낸 AI가 있으면 기다리지 않고 다음 AI에게 넘어간다
  if s.topic in ('의견','조사','토의','이어서') and s.role_key is null and (p_state = 'limit' or p_state <> 'ok' and s.tries >= 2) then
    update public.steps set status = 'skipped', finished_at = now() where id = s.id;
    insert into public.messages (workspace_id, job_id, kind, body) values (s.workspace_id, j.id, 'system',
      s.speaker || case when p_state = 'limit' then '는 사용 한도가 차서' else '는 오류가 나서' end || ' 의견을 못 들었어요.');
    perform public.x_end(j.id);
    return 'skipped';
  end if;

  -- 사용 한도: 30분 뒤 다시
  if p_state = 'limit' then
    update public.steps set status = 'queued', tries = tries - 1, not_before = now() + interval '30 minutes' where id = s.id;
    insert into public.messages (workspace_id, job_id, kind, body) values (s.workspace_id, j.id, 'system',
      public.x_ai_name(s.workspace_id, s.ran_on) || ' 사용 한도가 찼어요. 30분 뒤에 이어서 할게요.');
    return 'waiting';
  end if;

  -- 계획과 확인은 정해진 형식이어야 한다
  if p_state = 'ok' and s.kind in ('plan','review') then
    begin
      x := substring(o from '\{.*\}')::jsonb;
    exception when others then x := null; end;
    if s.kind = 'plan' and (x is null or coalesce(x->>'reply', '') = '') then p_state := 'error'; o := '팀장의 답이 정해진 형식이 아니었어요.'; end if;
    if s.kind = 'review' and coalesce(x->>'verdict', '') not in ('pass','return') then p_state := 'error'; o := '확인 결과가 정해진 형식이 아니었어요.'; end if;
  end if;
  if p_state = 'ok' and trim(o) = '' then p_state := 'error'; o := 'AI가 빈 답을 보냈어요.'; end if;

  if p_state <> 'ok' then
    if s.tries < 2 then
      update public.steps set status = 'queued', output = o, not_before = now() + interval '20 seconds' where id = s.id;
      return 'retry';
    end if;
    update public.steps set status = 'failed', output = o, finished_at = now() where id = s.id;
    perform public.x_close_job(j.id, 'failed');
    insert into public.messages (workspace_id, job_id, kind, body) values (s.workspace_id, j.id, 'system',
      s.speaker || ' 단계에서 멈췄어요: ' || left(o, 300));
    if j.pending <> '' then perform public.x_start(j.id, j.pending, true); end if;
    return 'failed';
  end if;

  -- 업무를 나누는 동안 말을 덧붙였으면 합쳐서 다시 나눈다
  if s.kind = 'plan' and j.pending <> '' and position('@' in j.pending) = 0 then
    if t0 = 0 then update public.jobs set request = request || E'\n' || pending where id = j.id;
    else update public.steps set say = left(say || E'\n' || j.pending, 6000) where job_id = j.id and seq = t0 and say <> ''; end if;
    update public.steps set status = 'queued', tries = 0, device_id = null, output = '', instruction = left(instruction || E'\n' || j.pending, 6000) where id = s.id;
    update public.jobs set pending = '' where id = j.id;
    return 'again';
  end if;

  if s.kind = 'merge' then
    update public.steps set status = 'done', output = o, finished_at = now() where id = s.id;
    update public.workspaces set guide_draft = left(o, 8000) where id = s.workspace_id;
    insert into public.messages (workspace_id, job_id, kind, speaker, engine, body) values (s.workspace_id, j.id, 'ai', s.speaker, s.ran_on,
      '모은 업무 정보를 하나로 정리했어요. [우리 팀]에서 확인하고 저장하면 모든 AI가 이 내용을 읽고 일을 시작해요.');
  elsif s.kind = 'gather' then
    update public.steps set status = 'done', output = o, finished_at = now() where id = s.id;
    insert into public.intakes (workspace_id, engine, body) values (s.workspace_id, s.engine, left(o, 40000))
      on conflict (workspace_id, engine) do update set body = excluded.body, saved_at = now();
    insert into public.messages (workspace_id, job_id, kind, speaker, engine, body) values (s.workspace_id, j.id, 'ai', s.speaker, s.ran_on,
      case when o like '%단톡방에서 한 일만으로%' and position('단톡방에서 한 일만으로' in o) < 200 then '내려받은 기록 파일이 없어서 이 단톡방에서 한 일만 정리했어요.' else '제 기록을 끝까지 읽고 해온 업무를 정리했어요.' end || ' [우리 팀]에서 확인할 수 있고, 이제 다른 AI도 찾아 읽을 수 있어요.');
  elsif s.kind = 'plan' then
    -- 이어서 한 말이 전혀 다른 일이면 새 업무로 나눈다
    if t0 > 0 and t0 = s.seq and x->>'new' = 'true' then
      insert into public.jobs (workspace_id, title, request, created_by, pending) values (s.workspace_id, left(sy, 40), sy, j.created_by, j.pending) returning id into nj;
      update public.messages q set job_id = nj where job_id = j.id and kind = 'user' and position(q.body in sy || E'\n' || j.pending) > 0
        and id > coalesce((select max(id) from public.messages where job_id = j.id and kind = 'ai'), 0);
      update public.steps set job_id = nj, say = '' where job_id = j.id and seq >= t0;
      update public.jobs set status = 'done', done_at = now(), pending = '' where id = j.id;
      select * into j from public.jobs where id = nj; t0 := 0;
    end if;
    update public.steps set status = 'done', output = x->>'reply', finished_at = now() where id = s.id;
    update public.jobs set title = left(coalesce(nullif(trim(x->>'title'), ''), title), 40) where id = j.id and t0 = 0;
    insert into public.messages (workspace_id, job_id, kind, speaker, engine, body)
      values (s.workspace_id, j.id, 'ai', s.speaker, s.ran_on, left(x->>'reply', 8000));
    if jsonb_typeof(x->'schedule') = 'object' and not j.auto then
      begin
        sc := public.x_schedule(s.workspace_id, coalesce(nullif(x->'schedule'->>'body', ''), sy), array(select value::int from jsonb_array_elements_text(case when jsonb_typeof(x->'schedule'->'days') = 'array' then x->'schedule'->'days' else '[]' end) where value ~ '^[1-7]$'),
          x->'schedule'->>'date', x->'schedule'->>'time', j.created_by);
        insert into public.messages (workspace_id, job_id, kind, body) values (s.workspace_id, j.id, 'system',
          '예약했어요: ' || public.x_when(sc.days, sc.at_time, sc.next_at, (select tz from public.workspaces where id = s.workspace_id)) || ', ' || left(sc.body, 80) || '. [업무]에서 끄거나 지울 수 있어요.');
      exception when others then
        insert into public.messages (workspace_id, job_id, kind, body) values (s.workspace_id, j.id, 'system', '예약하지 못했어요. 날짜와 시간을 정확히 적어 다시 말해 주세요.');
      end;
    elsif x->>'all' = 'true' or x->>'team' = 'true' then
      n := case when x->>'team' = 'true' or public.x_teamy(sy) then public.x_team(j.id, s.workspace_id, s.seq, sy) else 0 end;
      if n = 0 then n := public.x_all(j.id, s.workspace_id, s.seq, sy); end if;
    elsif jsonb_typeof(x->'steps') = 'array' then
      for it in select * from jsonb_array_elements(x->'steps') loop
        k := it->>'role';
        exit when n >= 5;
        lv := case when it->>'level' in ('low','mid','high') then it->>'level' when it->>'kind' = 'review' then 'low' else 'mid' end;
        if lv = 'high' then hi := hi + 1; if hi > 1 then lv := 'mid'; end if; end if;
        if k = 'auto' then
          tp := left(trim(regexp_replace(coalesce(it->>'topic', ''), '\s+', ' ', 'g')), 30);
          if tp = '' then tp := left(j.title, 30); end if;
          n := n + 1; last_role := '';
          select q.* into pk from public.picks q join public.ais a on a.workspace_id = q.workspace_id and a.key = q.engine and a.enabled
            where q.workspace_id = s.workspace_id and lower(q.topic) = lower(tp);
          cand := array(select key from public.ais where workspace_id = s.workspace_id and enabled and key = any(d.engines) order by sort);
          if pk.topic is null and cardinality(cand) = 1 then pk.topic := tp; pk.engine := cand[1]; end if;
          update public.steps set seq = seq + 1 where job_id = j.id and seq >= s.seq + n;
          insert into public.steps (job_id, workspace_id, seq, kind, topic, level, speaker, engine, instruction) values (j.id, s.workspace_id, s.seq + n, 'work', tp, lv,
            coalesce(public.x_ai_name(s.workspace_id, pk.engine), '담당 정하는 중'), coalesce(pk.engine, ''), left(coalesce(nullif(it->>'instruction', ''), sy), 6000));
          -- 회의는 업무를 시작하기 전에 모두 끝낸다
          if pk.topic is null and not exists (select 1 from public.steps where job_id = j.id and kind = 'bid' and topic = tp) then
            foreach e in array cand loop
              insert into public.steps (job_id, workspace_id, seq, kind, topic, speaker, engine, instruction)
                values (j.id, s.workspace_id, s.seq, 'bid', tp, public.x_ai_name(s.workspace_id, e), e, tp);
            end loop;
          end if;
          continue;
        end if;
        continue when k is null or k = 'leader' or not exists
          (select 1 from public.roles where workspace_id = s.workspace_id and key = k and enabled);
        v := case when it->>'kind' = 'review' and n > 0 then 'review' else 'work' end;
        continue when v = 'review' and k = last_role;
        n := n + 1;
        update public.steps set seq = seq + 1 where job_id = j.id and seq >= s.seq + n;
        perform public.x_add_step(j.id, s.workspace_id, s.seq + n, v, k, coalesce(nullif(it->>'instruction', ''), sy));
        update public.steps set level = lv where job_id = j.id and seq = s.seq + n;
        if v = 'work' then last_role := k; end if;
      end loop;
      if n > 0 then
        update public.steps set seq = seq + 1 where job_id = j.id and seq > s.seq + n;
        perform public.x_add_step(j.id, s.workspace_id, s.seq + n + 1, 'report', 'leader', '최종 보고');
      end if;
    end if;
  elsif s.kind = 'review' then
    v := x->>'verdict';
    update public.steps set status = 'done', verdict = v, output = coalesce(x->>'note', ''), finished_at = now() where id = s.id;
    if v = 'return' and j.returns < 2 and (select count(*) from public.steps where job_id = j.id and seq >= t0 and kind <> 'bid') < 12 then
      select * into mk from public.steps where job_id = j.id and kind = 'work' and seq < s.seq order by seq desc limit 1;
      update public.jobs set returns = returns + 1 where id = j.id;
      update public.steps set seq = seq + 2 where job_id = j.id and seq > s.seq;
      insert into public.steps (job_id, workspace_id, seq, kind, role_key, level, speaker, engine, instruction) values
        -- 되돌아온 일은 보통 모델로 고친다. 사람이 꼼꼼히 해 달라고 한 일만 높은 모델을 쓴다
        (j.id, s.workspace_id, s.seq + 1, 'work', mk.role_key, case when public.x_level(sy) = 'high' then 'high' else 'mid' end, mk.speaker, mk.engine, '확인에서 되돌아왔다. 고칠 점을 반영해 전체 결과물을 다시 쓴다: ' || coalesce(x->>'note', '')),
        (j.id, s.workspace_id, s.seq + 2, 'review', s.role_key, s.level, s.speaker, s.engine, s.instruction);
    end if;
  else
    if s.kind = 'work' then
      insert into public.notes (workspace_id, engine, body)
        select s.workspace_id, s.ran_on, left(trim(m[1]), 500) from regexp_matches(o, '^\s*\[공유\]\s*(\S[^\n]*)$', 'gn') m
        where not exists (select 1 from public.notes q where q.workspace_id = s.workspace_id and q.body = left(trim(m[1]), 500)) limit 3;
      o := trim(regexp_replace(o, '^\s*\[공유\][^\n]*$', '', 'gn'));
    end if;
    update public.steps set status = 'done', output = o, files = p_files, finished_at = now() where id = s.id;

    -- 부탁이 있으면 부탁받은 AI의 답을 먼저 받고, 부탁한 AI가 이어서 완성한다
    if s.kind in ('work','report') and coalesce(s.topic, '') not in ('의견','조사','토의','이어서') and j.asks < 4 and (select count(*) from public.steps where job_id = j.id and seq >= t0 and kind <> 'bid') < 16 then
      for rq in select trim(both ' @*' from m[1]) nm, left(trim(m[2]), 1000) what
          from regexp_matches(o, '^[\s>*-]*\[요청\]\**\s*([^:：\n]{1,30})[:：]\s*(\S[^\n]*)$', 'gn') m limit 2 loop
        exit when j.asks + n >= 4;
        tk := null; te := null; tn := null;
        select key, engine, name into tk, te, tn from public.roles where workspace_id = s.workspace_id and enabled and key <> 'leader' and key is distinct from s.role_key and lower(name) = lower(rq.nm);
        if te is null then select null, key, name into tk, te, tn from public.ais where workspace_id = s.workspace_id and enabled and lower(name) = lower(rq.nm); end if;
        -- 이름이 없거나 자기 자신이면 다른 AI에게 부탁한다
        if te is null or (te = s.ran_on and tk is null) then
          tk := null; te := null; tn := null;
          select key, name into te, tn from public.ais a where workspace_id = s.workspace_id and enabled and key <> s.ran_on
            order by exists (select 1 from public.devices v where v.workspace_id = a.workspace_id and a.key = any(v.engines) and v.last_seen > now() - interval '5 minutes') desc, sort limit 1;
        end if;
        continue when te is null;
        if n = 0 then update public.steps set seq = seq + 3 where job_id = j.id and seq > s.seq; end if;
        n := n + 1;
        insert into public.steps (job_id, workspace_id, seq, kind, role_key, level, speaker, engine, instruction)
          values (j.id, s.workspace_id, s.seq + n, 'ask', tk, 'mid', tn, te, rq.what || ' (부탁한 담당: ' || s.speaker || ')');
        insert into public.messages (workspace_id, job_id, kind, speaker, engine, body) values (s.workspace_id, j.id, 'ai', s.speaker, s.ran_on, '@' || tn || ' ' || rq.what);
      end loop;
      if n > 0 then
        update public.jobs set asks = asks + n where id = j.id;
        update public.steps set output = trim(regexp_replace(o, '^[\s>*-]*\[요청\][^\n]*$', '', 'gn')) where id = s.id;
        insert into public.steps (job_id, workspace_id, seq, kind, role_key, topic, level, speaker, engine, instruction)
          values (j.id, s.workspace_id, s.seq + n + 1, s.kind, s.role_key, s.topic, s.level, s.speaker, s.engine,
            left('팀에게 부탁한 답이 왔다. 앞 담당들의 결과에 있는 답을 반영해 처음 맡은 일을 끝까지 완성한다. 답에서도 구하지 못한 것만 남은 문제로 적는다. 처음 맡은 일: ' || regexp_replace(s.instruction, '^팀에게 부탁한 답이 왔다\..*처음 맡은 일: ', ''), 6000));
        return 'asked';
      end if;
    end if;
    o := trim(regexp_replace(o, '^[\s>*-]*\[요청\]', '아직 못 구한 것:', 'gn'));
    if s.kind = 'ask' then
      select speaker into tn from public.steps where job_id = j.id and kind in ('work','report') and seq < s.seq order by seq desc limit 1;
      insert into public.messages (workspace_id, job_id, kind, speaker, engine, body) values (s.workspace_id, j.id, 'ai', s.speaker, s.ran_on,
        '@' || coalesce(tn, '팀장') || ' ' || o);
      return 'ok';
    end if;
    -- 직접 멘션한 답과 최종 보고만 단톡방에 올린다. 중간 결과는 업무 카드에 있다
    if s.kind = 'report' or s.topic in ('의견','조사','토의','이어서') and s.role_key is null or not exists (select 1 from public.steps where job_id = j.id and kind = 'plan' and seq >= t0) then
      insert into public.messages (workspace_id, job_id, kind, speaker, engine, body, files)
        values (s.workspace_id, j.id, 'ai', s.speaker, s.ran_on, o, public.x_outs(j.id, case when s.kind = 'report' then t0 else s.seq end));
    end if;
  end if;

  perform public.x_end(j.id);
  return 'ok';
end $$;

-- 이미 잘려서 올라간 답도 끝까지 되돌린다
update public.messages m set body = split_part(m.body, ' ', 1) || ' ' || q.output from public.steps q
  where q.job_id = m.job_id and q.kind = 'ask' and q.speaker = m.speaker and q.status = 'done' and m.kind = 'ai'
    and m.body like '%나머지는 업무 카드에 있어요.' and char_length(q.output) > 900
    and left(q.output, 200) = left(substr(m.body, strpos(m.body, ' ') + 1), 200);

revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.my_role(uuid), public.create_workspace(text), public.my_workspaces(), public.room_state(uuid, bigint), public.room_rev(uuid), public.room_now(uuid),
  public.send_message(uuid, text, uuid, uuid[]), public.file_new(uuid, text, text, int), public.file_put(uuid, int, text), public.file_get(uuid, uuid, int),
  public.add_schedule(uuid, text, int[], text, text, text), public.set_schedule(uuid, boolean), public.remove_schedule(uuid), public.answer_ask(uuid, boolean), public.set_browser(uuid, boolean), public.set_pcfiles(uuid, boolean), public.db_update(uuid, text, text), public.wake_new(uuid), public.wake_set(uuid, text, text), public.bell_set(uuid, text, text), public.bell_ring(uuid), public.join_job(uuid, uuid), public.job_view(uuid, uuid), public.search_jobs(uuid, text, timestamptz), public.set_job(uuid, text, boolean, boolean), public.cancel_job(uuid), public.save_workspace(uuid, text, text),
  public.save_role(uuid, text, text, text, boolean), public.add_role(uuid, text, text, text),
  public.remove_role(uuid, text), public.set_pick(uuid, text, text), public.save_intake(uuid, text, text),
  public.gather_start(uuid), public.merge_intakes(uuid), public.set_note(bigint, boolean), public.set_ai(uuid, text, boolean), public.make_pair_code(uuid), public.make_visit_code(uuid, text), public.call_app(uuid, text, uuid), public.add_app_ai(uuid, text), public.pc_add_ai(uuid, text), public.remove_device(uuid) to authenticated;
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
