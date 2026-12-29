-- 지시문에 열쇠를 적지 않고, 깨울 때마다 새 열쇠를 보낸다
begin;
create or replace function public.x_ver() returns int
language sql stable set search_path = '' as $$
  select 11;
$$;

create or replace function public.x_fire(p_ws uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare k public.wakes; st int; body text; t text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  select * into k from public.wakes where workspace_id = p_ws;
  -- 깨울 때마다 새 열쇠를 만들어 함께 보낸다. 지시문에는 열쇠를 적지 않고, 저장소에는 확인용 값만 남긴다
  update public.devices set token_hash = sha256(convert_to(t, 'UTF8')) where id = k.device_id;
  begin
    begin perform extensions.http_set_curlopt('CURLOPT_TIMEOUT_MS', '20000'); exception when others then null; end;
    select status, content into st, body from extensions.http(row('POST', k.url,
      array[extensions.http_header('Authorization', 'Bearer ' || k.key), extensions.http_header('anthropic-version', '2023-06-01'), extensions.http_header('anthropic-beta', 'experimental-cc-routine-2026-04-01')],
      'application/json', jsonb_build_object('text', '단톡방에 새 일이 있다. 저장된 지시문대로 확인한다. 열쇠: ' || t)::text)::extensions.http_request);
  exception when others then st := 0; end;
  update public.wakes set fired_at = now(), tries = tries + 1, err = case when st = 200 then '' when st in (400, 401, 403, 404) then 'setup' when st = 429 then 'limit' else 'net' end where workspace_id = p_ws;
  return st;
end $$;


notify pgrst, 'reload schema';
commit;
