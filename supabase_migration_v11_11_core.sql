-- 우리사이 v11.11 (owner orders): 09:00 미션 예약 배달 + 실시간 온도 + 영역 점수 비율 + 속마음 리포트(Plus) RPC.
-- NOT applied to prod. Apply only after Security PASS + owner 배포해. Down: supabase_migration_v11_11_core_down.sql.
-- Tests: scripts/run_local_sql_tests_v11_11.sh (local Postgres only). Safe to run more than once.
-- * 「이걸로 보내기」 (send_secret_mission) now only RESERVES (private.mission_reservations). Nothing reaches the partner until
--   their 09:00 KST slot. Every connected member gets exactly one mission per KST day (private.daily_slots): the oldest
--   reservation made before that 09:00 (FIFO), else the next of the owner's 20 basic missions (no repeat until all 20 used).
--   Delivered rows look identical: badge '온도 미션', id 'm-YYYYMMDD######', created_at = 09:00 KST, sender_id NULL.
--   The secret sender is kept only in private.mission_sources (heart notice to the sender still works).
--   Delivery: public.deliver_today() on app open (idempotent, no-op before 09:00). private.deliver_all_today() is
--   ready for a scheduler but NOT scheduled here (no pg_cron in this release).
-- * my_temp(): last.live = last measured total + bonus since that measurement (private.temp_bonus, the SAME helper
--   submit_temp now uses: no double counting), areas[].live, areas[].ratio (answer score / max, no bonus).
-- * Security: daily_missions is SELECT-only for clients (no INSERT/UPDATE/DELETE); accept_mission checks auth.uid() = target.
--   my_report no longer reads 비밀방 topics or post counts. Reserved message clamped to 300 chars (= basic missions).
-- * my_insight(): Plus-only analysis, entitlement checked on the server; free callers get only the openly shown 'top'.
set client_encoding = 'UTF8';
begin;
-- ---------- tables (private: no grants, RLS on, no policies) ----------
create table if not exists private.basic_missions (
  idx integer primary key check (idx between 1 and 100),
  title text not null check (char_length(title) between 1 and 15),
  message text not null check (char_length(message) between 1 and 300)
);
alter table private.basic_missions enable row level security;
insert into private.basic_missions(idx, title, message) values
  (1, '오늘의 장점 하나 보내기', '오늘 문득 떠오른 연인의 예쁜 점이나 장점 한 가지를 톡으로 보내 보세요.'),
  (2, '하늘이나 풍경 공유하기', '오늘 길을 걷다 마주친 예쁜 하늘이나 풍경 사진 한 장을 찍어 "네 생각나서 보냈어"라고 전해 보세요.'),
  (3, '고마웠던 일 하나 말하기', '최근 연인이 해 준 사소한 배려 중 아직 고맙다고 못 한 일 하나를 콕 집어 말해 보세요.'),
  (4, '오늘 하루 응원 톡 보내기', '바쁜 일과 중 "오늘도 고생 많았어, 늘 응원해"라고 짧은 응원 메시지를 남겨 보세요.'),
  (5, '함께 찍은 사진 꺼내보기', '사진첩에서 둘이 가장 행복해 보이는 사진 한 장을 골라 연인에게 보내며 그때의 기분을 말해 보세요.'),
  (6, '5초 동안 꽉 안아주기', '오늘 연인을 만나면 아무 말 없이 5초 동안 따뜻하게 안아 주세요.'),
  (7, '좋아하는 간식 챙겨주기', '편의점이나 카페에 들를 때 연인이 평소 좋아하는 음료나 간식 하나를 슬쩍 건네 보세요.'),
  (8, '눈 맞추고 예쁘다고 말하기', '오늘 연인과 눈이 마주쳤을 때 "오늘따라 더 멋지네(예쁘네)"라고 가볍게 칭찬해 주세요.'),
  (9, '연인 말 끝까지 경청하기', '오늘 연인이 하루 일과를 이야기할 때 휴대폰을 내려놓고 눈을 맞추며 끝까지 들어주세요.'),
  (10, '함께 가고 싶은 곳 공유하기', 'SNS나 지도에서 나중에 연인과 꼭 함께 가고 싶은 맛집이나 여행지 링크 하나를 보내 보세요.'),
  (11, '먼저 사랑한다고 표현하기', '특별한 이유가 없어도 오늘 먼저 "오늘도 많이 좋아해"라고 다정하게 마음을 전해 보세요.'),
  (12, '어깨나 손 주물러 주기', '오늘 만났을 때 "요즘 피곤하지?"라며 연인의 손이나 어깨를 1분만 가볍게 주물러 주세요.'),
  (13, '둘만의 추억 질문하기', '"우리가 처음 만났을 때 기억나?"처럼 둘만의 기분 좋은 추억 하나를 주제로 대화를 시작해 보세요.'),
  (14, '작은 부탁 들어주기', '오늘 연인이 무언가를 찾거나 필요로 할 때 1초 만에 먼저 움직여서 도와주세요.'),
  (15, '식사 메뉴 양보하기', '오늘 무엇을 먹을지 고민될 때 "나는 네가 먹고 싶은 거 다 좋아!"라며 연인의 취향에 맞춰 주세요.'),
  (16, '자기 전 다정한 굿나잇 인사', '잠들기 전 "오늘 너 덕분에 행복했어, 잘 자"라고 따뜻한 마지막 인사를 건네 보세요.'),
  (17, '연인의 패션 칭찬하기', '오늘 연인이 입은 옷이나 스타일, 향기 중 잘 어울리는 포인트 하나를 콕 집어 칭찬해 주세요.'),
  (18, '웃긴 짤이나 영상 보내기', '연인을 피식 웃게 만들 만한 귀여운 동물 영상이나 재미있는 짤 하나를 톡으로 보내 보세요.'),
  (19, '고생한 하루 토닥여 주기', '오늘 연인이 힘든 일을 털어놓으면 해결책 대신 "진짜 고생 많았다, 네 편이야"라고 말해 주세요.'),
  (20, '다음 데이트 약속 잡기', '이번 주말이나 다음 만날 날에 둘이 함께 할 소소한 데이트 계획 하나를 먼저 제안해 보세요.')
on conflict (idx) do update set title = excluded.title, message = excluded.message;

-- 비밀방 「이걸로 보내기」: a reservation. Only its sender ever reads it (my_reservations); never shown to the target.
create table if not exists private.mission_reservations (
  id uuid primary key default gen_random_uuid(),
  couple_code text not null references public.couples(code) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  target_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null,
  title text not null check (char_length(title) between 1 and 15),
  message text not null check (char_length(message) between 1 and 600),
  created_at timestamptz not null default now(),
  delivered_on date,
  mission_id text
);
create index if not exists mission_reservations_queue on private.mission_reservations(target_id, created_at) where delivered_on is null;
create unique index if not exists mission_reservations_client on private.mission_reservations(sender_id, client_id);
alter table private.mission_reservations enable row level security;

-- one 09:00 slot per recipient per KST day. kind / basic_idx stay here (never returned to anyone).
create table if not exists private.daily_slots (
  target_id uuid not null references auth.users(id) on delete cascade,
  day date not null,
  couple_code text not null references public.couples(code) on delete cascade,
  mission_id text not null,
  kind text not null check (kind in ('basic', 'secret')),
  basic_idx integer,
  created_at timestamptz not null default now(),
  primary key (target_id, day)
);
alter table private.daily_slots enable row level security;
revoke all on private.basic_missions, private.mission_reservations, private.daily_slots from public, anon, authenticated;

-- ---------- sender anonymity: server-delivered rows carry no sender_id ----------
create or replace function private.stamp_mission_ids()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $fn$
begin
  if tg_op = 'INSERT' then
    -- v11.11: 09:00 delivery (private.deliver_slot) sets this transaction-local flag; clients cannot set it through the API
    new.sender_id := case when coalesce(current_setting('urisai.system_delivery', true), '') = '1' then null else auth.uid() end;
    new.target_id := (select case new.target_role when 'A' then c.user_a when 'B' then c.user_b end
                        from public.couples c where c.code = new.couple_code);
  else
    new.sender_id := old.sender_id;
    new.target_id := old.target_id;
  end if;
  return new;
end
$fn$;

-- ---------- gratitude / mission bonus (shared by my_temp live and submit_temp) ----------
-- returns {gratitude bonus, mission bonus, miss penalty}; window = since p_last_at (null: first window like v11.3)
create or replace function private.temp_bonus(p_code text, p_a uuid, p_b uuid, p_last_at timestamptz, p_created timestamptz)
returns numeric[]
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $fn$
declare
  cfg private.temp_config;
  v_start timestamptz;
  v_start_day date;
  v_grat integer; v_done integer; v_miss integer;
begin
  select * into cfg from private.temp_config where id = 1;
  if p_last_at is not null then
    v_start := p_last_at;
    v_start_day := (v_start at time zone 'Asia/Seoul')::date;
    select count(*) into v_grat from (
      select g.user_id, g.sent_on from private.gratitude_senders g
       where g.couple_code = p_code and g.user_id in (p_a, p_b) and g.sent_on > v_start_day
      union
      select h.sender_id, h.sent_on from private.mission_hearts h
       where h.couple_code = p_code and h.sender_id in (p_a, p_b) and h.doer_id in (p_a, p_b) and h.sent_on > v_start_day) gd;
  else
    v_start := greatest(p_created, now() - make_interval(days => cfg.first_window_days));
    v_start_day := (v_start at time zone 'Asia/Seoul')::date;
    select count(*) into v_grat from (
      select g.user_id, g.sent_on from private.gratitude_senders g
       where g.couple_code = p_code and g.user_id in (p_a, p_b) and g.sent_on >= v_start_day
      union
      select h.sender_id, h.sent_on from private.mission_hearts h
       where h.couple_code = p_code and h.sender_id in (p_a, p_b) and h.doer_id in (p_a, p_b) and h.sent_on >= v_start_day) gd;
  end if;
  -- couple missions (partner-sent before v11.11, or delivered at 09:00 with no sender) + both members' self missions
  select count(*) filter (where done), count(*) filter (where missed) into v_done, v_miss from (
    select d.accepted and d.accepted_at > v_start and d.accepted_at <= now() as done,
           not d.accepted and d.created_at > v_start and d.created_at <= now() - make_interval(days => cfg.grace_days) as missed
      from public.daily_missions d where d.couple_code = p_code and d.target_id in (p_a, p_b)
       and (d.sender_id is null or (d.sender_id in (p_a, p_b) and d.sender_id <> d.target_id))
    union all
    select s.accepted and s.accepted_at > v_start and s.accepted_at <= now(),
           not s.accepted and s.created_at > v_start and s.created_at <= now() - make_interval(days => cfg.grace_days)
      from private.self_missions s where s.couple_code = p_code and s.user_id in (p_a, p_b)) x;
  return array[least(cfg.grat_cap, cfg.grat_step * v_grat), least(cfg.mission_cap, cfg.mission_step * v_done),
               least(cfg.miss_cap, cfg.miss_step * v_miss)];
end
$fn$;

CREATE OR REPLACE FUNCTION public.my_temp()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  c public.couples;
  v_partner uuid;
  cfg private.temp_config;
  last private.temp_measurements;
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  v_next date;
  v_round integer;
  v_status text;
  v_map constant integer[] := array[1, 1, 2, 2, 2, 3, 3, 3, 4, 4];
  v_pts integer[] := array[0, 0, 0, 0];
  v_max integer[] := array[0, 0, 0, 0];
  v_n integer := 0;
  v_ans smallint[];
  v_areas jsonb;
  v_b numeric[];
  v_live numeric[];
  v_lt numeric;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into c from public.couples where user_a = v_uid or user_b = v_uid order by created_at limit 1;
  if not found then raise exception 'couple_not_found' using errcode = 'P0002'; end if;
  v_partner := case when c.user_a = v_uid then c.user_b else c.user_a end;
  if v_partner is null then raise exception 'partner_not_joined' using errcode = 'P0001'; end if;
  select * into cfg from private.temp_config where id = 1;
  select * into last from private.temp_measurements m
   where m.couple_code = c.code and m.member_1 = least(v_uid, v_partner) and m.member_2 = greatest(v_uid, v_partner)
   order by m.round desc limit 1;
  if last.round is not null then
    -- v11.11: answer-score ratio per area (the two members' answers of that round only; no bonus)
    for v_ans in select a.answers from private.temp_answers a
        where a.couple_code = c.code and a.round = last.round and a.user_id in (last.member_1, last.member_2) loop
      v_n := v_n + 1;
      for i in 1..10 loop
        v_pts[v_map[i]] := v_pts[v_map[i]] + (2 - v_ans[i]);
        v_max[v_map[i]] := v_max[v_map[i]] + 2;
      end loop;
    end loop;
    -- v11.11: live = last measurement + activity since it (same helper / caps / miss rule as the next submit_temp)
    v_b := private.temp_bonus(c.code, v_uid, v_partner, last.measured_at, c.created_at);
    v_live := last.areas::numeric[];
    v_live[1] := round(least(cfg.max_temp, greatest(cfg.min_temp, v_live[1] + v_b[1])), 1);
    v_live[4] := round(least(cfg.max_temp, greatest(cfg.min_temp, v_live[4] + v_b[2] - v_b[3])), 1);
    v_lt := round(least(cfg.max_temp, greatest(cfg.min_temp, last.total + v_b[1] + v_b[2] - v_b[3])), 1);
    select jsonb_agg(e || jsonb_build_object('live', v_live[o])
                       || case when v_n = 2 then jsonb_build_object('ratio', round(v_pts[o]::numeric / v_max[o], 3)) else '{}'::jsonb end
                     order by o)
      into v_areas
      from jsonb_array_elements(private.temp_areas_json(last.areas::numeric[])) with ordinality as t(e, o);
    v_next := (last.measured_at at time zone 'Asia/Seoul')::date + cfg.interval_days;
  end if;
  if v_next is not null and v_today < v_next then
    v_status := 'done';
  else
    select coalesce(max(round), 0) + 1 into v_round from private.temp_measurements where couple_code = c.code;
    v_status := case when exists (select 1 from private.temp_answers a where a.couple_code = c.code and a.user_id = v_uid
                                     and a.partner_id = v_partner and a.round = v_round)
                     then 'waiting' else 'not_started' end;
  end if;
  return jsonb_build_object(
    'status', v_status,
    'days_left', case when v_next is null then 0 else greatest(0, v_next - v_today) end,
    'next_on', case when v_next is null then null else to_char(v_next, 'YYYY-MM-DD') end,
    'last', case when last.round is null then null else jsonb_build_object(
       'total', last.total,
       'measured_on', to_char((last.measured_at at time zone 'Asia/Seoul')::date, 'YYYY-MM-DD'),
       'areas', v_areas,
       'live', v_lt,
       'bonus', round(v_b[1] + v_b[2] - v_b[3], 1),
       'capped', v_b[2] >= cfg.mission_cap) end);
end
$function$;
revoke all on function public.my_temp() from public, anon, authenticated;
grant execute on function public.my_temp() to authenticated;

CREATE OR REPLACE FUNCTION public.submit_temp(p_answers smallint[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  c public.couples;
  v_partner uuid;
  cfg private.temp_config;
  last private.temp_measurements;
  theirs private.temp_answers;
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  v_round integer;
  v_start timestamptz;
  v_start_day date;
  v_grat integer;
  v_done integer;
  v_miss integer;
  v_g numeric; v_m numeric; v_pen numeric;
  v_map constant integer[] := array[1, 1, 2, 2, 2, 3, 3, 3, 4, 4];
  v_pts integer[] := array[0, 0, 0, 0];
  v_max integer[] := array[0, 0, 0, 0];
  v_all integer := 0;
  v_p integer;
  v_areas numeric[] := array[0, 0, 0, 0];
  v_total numeric;
  v_b numeric[];
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into c from public.couples where user_a = v_uid or user_b = v_uid order by created_at limit 1;
  if not found then raise exception 'couple_not_found' using errcode = 'P0002'; end if;
  if p_answers is null or array_ndims(p_answers) is distinct from 1 or cardinality(p_answers) <> 10
     or array_position(p_answers, null) is not null or not (p_answers <@ array[0, 1, 2]::smallint[]) then
    raise exception 'bad_answers' using errcode = '22023';
  end if;
  perform 1 from public.couples where code = c.code for update;
  v_partner := case when c.user_a = v_uid then c.user_b else c.user_a end;
  if v_partner is null then raise exception 'partner_not_joined' using errcode = 'P0001'; end if;
  select * into cfg from private.temp_config where id = 1;
  select * into last from private.temp_measurements m
   where m.couple_code = c.code and m.member_1 = least(v_uid, v_partner) and m.member_2 = greatest(v_uid, v_partner)
   order by m.round desc limit 1;
  if last.round is not null and v_today < (last.measured_at at time zone 'Asia/Seoul')::date + cfg.interval_days then
    raise exception 'too_soon' using errcode = 'P0001';
  end if;
  select coalesce(max(round), 0) + 1 into v_round from private.temp_measurements where couple_code = c.code;
  -- an unfinished answer given with a former partner is replaced; an answer with the current partner is kept as is
  delete from private.temp_answers
   where couple_code = c.code and user_id = v_uid and round = v_round and partner_id <> v_partner;
  insert into private.temp_answers(couple_code, user_id, partner_id, round, answers)
  values (c.code, v_uid, v_partner, v_round, p_answers)
  on conflict do nothing;

  select * into theirs from private.temp_answers a
   where a.couple_code = c.code and a.user_id = v_partner and a.partner_id = v_uid and a.round = v_round;
  if theirs.user_id is not null then
    p_answers := (select a.answers from private.temp_answers a where a.couple_code = c.code and a.user_id = v_uid and a.round = v_round);
    -- v11.11: same helper as my_temp's live bonus (no double counting: window = since the previous measurement)
    v_b := private.temp_bonus(c.code, v_uid, v_partner, last.measured_at, c.created_at);
    v_g := v_b[1]; v_m := v_b[2]; v_pen := v_b[3];
    for i in 1..10 loop
      v_p := (2 - p_answers[i]) + (2 - theirs.answers[i]);
      v_all := v_all + v_p;
      v_pts[v_map[i]] := v_pts[v_map[i]] + v_p;
      v_max[v_map[i]] := v_max[v_map[i]] + 4;
    end loop;
    for k in 1..4 loop v_areas[k] := cfg.base + cfg.span * v_pts[k] / v_max[k]; end loop;
    v_areas[1] := v_areas[1] + v_g;
    v_areas[4] := v_areas[4] + v_m - v_pen;
    for k in 1..4 loop v_areas[k] := round(least(cfg.max_temp, greatest(cfg.min_temp, v_areas[k])), 1); end loop;
    v_total := round(least(cfg.max_temp, greatest(cfg.min_temp, cfg.base + cfg.span * v_all / 40.0 + v_g + v_m - v_pen)), 1);
    -- first measurement of this pair: never below what home showed at migration time (snapshot, same two members only)
    if last.round is null then
      v_total := greatest(v_total, coalesce((select f.floor from private.temp_floor_snapshot f
        where f.couple_code = c.code and f.member_1 = least(v_uid, v_partner) and f.member_2 = greatest(v_uid, v_partner)), 0));
    end if;
    insert into private.temp_measurements(couple_code, round, member_1, member_2, total, areas)
    values (c.code, v_round, least(v_uid, v_partner), greatest(v_uid, v_partner), v_total, v_areas)
    on conflict do nothing;
  end if;
  return public.my_temp();
end
$function$;
revoke all on function public.submit_temp(smallint[]) from public, anon, authenticated;
grant execute on function public.submit_temp(smallint[]) to authenticated;

-- ---------- 09:00 KST delivery ----------
-- Delivers p_target's mission for KST day p_day once (idempotent: slot primary key + couple row lock).
-- Oldest reservation from the current partner made before that day's 09:00 goes first (FIFO); else the next owner
-- basic mission for this recipient (all 20 once before any repeats). Both kinds: same badge, id format, created_at 09:00, no sender_id.
create or replace function private.deliver_slot(p_target uuid, p_day date)
returns text
language plpgsql
volatile
security definer
set search_path = public, pg_temp
as $fn$
declare
  c public.couples;
  v_partner uuid;
  v_role text;
  v_slot timestamptz := (p_day + time '09:00') at time zone 'Asia/Seoul';
  r private.mission_reservations;
  v_idx integer;
  v_n integer;
  v_cycle integer;
  v_title text; v_msg text;
  v_id text;
begin
  if p_target is null or p_day is null or now() < v_slot then return null; end if;
  select * into c from public.couples where user_a = p_target or user_b = p_target order by created_at limit 1;
  if not found or c.user_a is null or c.user_b is null then return null; end if;
  perform 1 from public.couples where code = c.code for update;
  if exists (select 1 from private.daily_slots s where s.target_id = p_target and s.day = p_day) then
    return (select s.mission_id from private.daily_slots s where s.target_id = p_target and s.day = p_day);
  end if;
  v_role := case when c.user_a = p_target then 'A' else 'B' end;
  v_partner := case when v_role = 'A' then c.user_b else c.user_a end;
  select * into r from private.mission_reservations m
   where m.couple_code = c.code and m.target_id = p_target and m.sender_id = v_partner
     and m.delivered_on is null and m.created_at < v_slot
   order by m.created_at, m.id limit 1 for update;
  if r.id is not null then
    v_title := r.title; v_msg := r.message;
  else
    select count(*) into v_n from private.daily_slots s where s.target_id = p_target and s.kind = 'basic';
    v_cycle := v_n / 20;
    select b.idx into v_idx from private.basic_missions b
     where b.idx not in (select s.basic_idx from (select s2.basic_idx from private.daily_slots s2
                          where s2.target_id = p_target and s2.kind = 'basic' order by s2.day desc limit (v_n % 20)) s)
     order by md5(p_target::text || ':' || v_cycle || ':' || b.idx), b.idx limit 1;
    select b.title, b.message into v_title, v_msg from private.basic_missions b where b.idx = v_idx;
    if v_title is null then return null; end if;
  end if;
  v_id := 'm-' || to_char(p_day, 'YYYYMMDD') || lpad(floor(random() * 1000000)::int::text, 6, '0');
  perform set_config('urisai.system_delivery', '1', true);
  insert into public.daily_missions(id, couple_code, target_role, title, message, badge, accepted, created_at)
  values (v_id, c.code, v_role, v_title, v_msg, '온도 미션', false, v_slot);
  perform set_config('urisai.system_delivery', '', true);
  insert into private.daily_slots(target_id, day, couple_code, mission_id, kind, basic_idx)
  values (p_target, p_day, c.code, v_id, case when r.id is null then 'basic' else 'secret' end, case when r.id is null then v_idx end);
  if r.id is not null then
    update private.mission_reservations set delivered_on = p_day, mission_id = v_id where id = r.id;
    -- the sender keeps the 「○님이 오늘 온도 미션을 했어요」 heart notice (private, sender only)
    insert into private.mission_sources(mission_id, couple_code, sender_id, source) values (v_id, c.code, r.sender_id, 'secret');
  end if;
  return v_id;
end
$fn$;

-- app open: deliver MY slot for today if 09:00 KST has passed (no-op otherwise / when already delivered)
create or replace function public.deliver_today()
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, pg_temp
as $fn$
declare v_uid uuid := auth.uid(); v_id text;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  v_id := private.deliver_slot(v_uid, (now() at time zone 'Asia/Seoul')::date);
  return jsonb_build_object('ok', v_id is not null);
end
$fn$;

-- cron-safe batch: every connected member's slot today (for a scheduler later; not scheduled by this file)
create or replace function private.deliver_all_today()
returns integer
language plpgsql
volatile
security definer
set search_path = public, pg_temp
as $fn$
declare u uuid; n integer := 0;
begin
  for u in select x from public.couples c, lateral (values (c.user_a), (c.user_b)) v(x)
            where c.user_a is not null and c.user_b is not null loop
    continue when exists (select 1 from private.daily_slots s where s.target_id = u and s.day = (now() at time zone 'Asia/Seoul')::date);
    if private.deliver_slot(u, (now() at time zone 'Asia/Seoul')::date) is not null then n := n + 1; end if;
  end loop;
  return n;
end
$fn$;

-- 「이걸로 보내기」 = reserve (same signature as before so old clients keep working; nothing reaches the partner now)
create or replace function public.send_secret_mission(p_id text, p_title text, p_badge text, p_message text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $fn$
declare
  v_uid uuid := auth.uid();
  c public.couples;
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  v_target uuid;
  r private.mission_reservations;
  v_title text;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into c from public.couples where user_a = v_uid or user_b = v_uid order by created_at limit 1;
  if not found then raise exception 'couple_not_found' using errcode = 'P0002'; end if;
  if c.user_a is null or c.user_b is null then raise exception 'partner_not_joined' using errcode = 'P0001'; end if;
  if p_id is null or p_id !~ '^m-[0-9]{10,16}$'
     or coalesce(length(btrim(p_title)), 0) not between 1 and 80
     or coalesce(length(btrim(p_message)), 0) not between 1 and 600
     or coalesce(length(p_badge), 0) > 40 then
    raise exception 'bad_mission' using errcode = '22023';
  end if;
  if not exists (select 1 from public.sai_chat_usage u where u.couple_code = c.code and u.day >= v_today - 1 and u.call_count > 0)
     and not exists (select 1 from public.mission_gen_usage u where u.couple_code = c.code and u.day >= v_today - 1 and u.call_count > 0) then
    raise exception 'no_saibot_use' using errcode = 'P0001';
  end if;
  v_target := case when c.user_a = v_uid then c.user_b else c.user_a end;
  -- same shape as the basic missions: title at most 15 chars
  v_title := btrim(p_title);
  if char_length(v_title) > 15 then v_title := btrim(left(v_title, 15)); end if;
  insert into private.mission_reservations(couple_code, sender_id, target_id, client_id, title, message)
  values (c.code, v_uid, v_target, p_id, v_title, left(btrim(p_message), 300))
  on conflict (sender_id, client_id) do nothing
  returning * into r;
  if r.id is null then select * into r from private.mission_reservations where sender_id = v_uid and client_id = p_id; end if;
  return jsonb_build_object('id', r.client_id, 'reserved', true, 'created_at', r.created_at);
end
$fn$;

-- sender only: my reservations to the current partner (status reserved / delivered). Never readable by the target.
create or replace function public.my_reservations()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $fn$
declare v_uid uuid := auth.uid(); c public.couples;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into c from public.couples where user_a = v_uid or user_b = v_uid order by created_at limit 1;
  if not found then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.client_id, 'title', r.title, 'status',
            case when r.delivered_on is null then 'reserved' else 'delivered' end, 'created_at', r.created_at) order by r.created_at desc)
    from (select * from private.mission_reservations m where m.couple_code = c.code and m.sender_id = v_uid
           order by m.created_at desc limit 30) r), '[]'::jsonb);
end
$fn$;

CREATE OR REPLACE FUNCTION public.create_self_mission()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  c public.couples;
  v_role text;
  v_n integer;
  v_k integer;
  s private.self_missions;
  v_title constant text[] := array[
    '오늘 "그럴 수 있지" 한 번 말해 보기',
    '고마운 일 하나 말로 전하기',
    '"당연히" 대신 "그럴 수도 있지"',
    '바라는 것 하나 내가 먼저 하기'];
  v_msg constant text[] := array[
    '서운한 마음이 떠오르면 붙잡기 전에 "그럴 수 있지"를 한 번 소리 내어 말해 보세요.',
    '감사하다고 말해야 감사한 것이 돼요. 오늘 연인에게 고마운 일 하나를 말로 전해 보세요.',
    '"당연히 ~해야지"가 떠오르면 "그럴 수도 있지"로 바꿔 말해 보세요.',
    '마음은 행동으로 증명돼요. 연인에게 바라는 것 하나를 오늘 내가 먼저 해 보세요.'];
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into c from public.couples where user_a = v_uid or user_b = v_uid order by created_at limit 1;
  if not found then raise exception 'couple_not_found' using errcode = 'P0002'; end if;
  if c.user_a is null or c.user_b is null then raise exception 'partner_not_joined' using errcode = 'P0001'; end if;
  v_role := case when c.user_a = v_uid then 'A' else 'B' end;
  -- the caller must have just sent a 비밀방 mission to the current partner (server-recorded source, not any mission)
  if not exists (select 1 from private.mission_reservations r
                  where r.couple_code = c.code and r.sender_id = v_uid
                    and r.target_id = case when v_role = 'A' then c.user_b else c.user_a end
                    and r.created_at > now() - interval '10 minutes') then
    raise exception 'no_recent_mission' using errcode = 'P0001';
  end if;
  select * into s from private.self_missions where couple_code = c.code and user_id = v_uid
     and created_on = (now() at time zone 'Asia/Seoul')::date;
  if s.id is null then
    select count(*) into v_n from private.self_missions where couple_code = c.code and user_id = v_uid;
    v_k := (v_n % 4) + 1;
    insert into private.self_missions(id, couple_code, user_id, title, message)
    values (gen_random_uuid()::text, c.code, v_uid, v_title[v_k], v_msg[v_k])
    on conflict do nothing
    returning * into s;
    if s.id is null then
      select * into s from private.self_missions where couple_code = c.code and user_id = v_uid
         and created_on = (now() at time zone 'Asia/Seoul')::date;
    end if;
  end if;
  return private.self_mission_json(s, v_role);
end
$function$;

-- heart notices: the secret sender is read from private.mission_sources (daily_missions.sender_id is null for 09:00 rows)
create or replace function private.heart_candidates(p_code text, p_doer uuid, p_caller uuid)
returns table(mission_key text, done_on date)
language sql
stable
security definer
set search_path = public, pg_temp
as $fn$
  select 'd:' || m.id, (m.accepted_at at time zone 'Asia/Seoul')::date
    from public.daily_missions m
    left join private.mission_sources ms on ms.mission_id = m.id
   where m.couple_code = p_code and m.accepted and m.accepted_at is not null
     and m.target_id = p_doer and coalesce(m.sender_id, ms.sender_id) = p_caller
     and (m.accepted_at at time zone 'Asia/Seoul')::date >= (now() at time zone 'Asia/Seoul')::date - 1
$fn$;

-- ---------- 속마음 리포트 (Plus) ----------
-- Inputs: shared data only — the couple's measurements (area temps / answer ratios are NOT read here), missions done,
-- gratitude days. Never 비밀방 text/topics/consents, never anyone's per-question answers.
-- Free: {enabled, paid:false, top} (top = most-raised area, shown openly). Plus: + keywords, caution, mission.
create or replace function public.my_insight()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $fn$
declare
  v_uid uuid := auth.uid();
  c public.couples;
  v_partner uuid;
  v_paid boolean;
  m1 private.temp_measurements; m0 private.temp_measurements;
  v_top jsonb; v_caution jsonb; v_kw jsonb; v_mission jsonb;
  v_keys constant text[] := array['gratitude', 'okay', 'open', 'resp'];
  v_k integer; v_best numeric; v_d numeric;
  v_map constant integer[] := array[1, 1, 2, 2, 2, 3, 3, 3, 4, 4];
  v_pts integer[] := array[0, 0, 0, 0]; v_max integer[] := array[0, 0, 0, 0]; v_n integer := 0; v_ans smallint[];
  v_today date := (now() at time zone 'Asia/Seoul')::date;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if (private.paywall_on()).id is null then return jsonb_build_object('enabled', false); end if;
  select * into c from public.couples where user_a = v_uid or user_b = v_uid order by created_at limit 1;
  if not found then return null; end if;
  v_partner := case when c.user_a = v_uid then c.user_b else c.user_a end;
  if v_partner is null then return jsonb_build_object('enabled', true, 'partner_joined', false); end if;
  select * into m1 from private.temp_measurements m where m.couple_code = c.code
     and m.member_1 = least(v_uid, v_partner) and m.member_2 = greatest(v_uid, v_partner) order by m.round desc limit 1;
  if m1.round is null then return jsonb_build_object('enabled', true, 'partner_joined', true, 'measured', false); end if;
  select * into m0 from private.temp_measurements m where m.couple_code = c.code
     and m.member_1 = m1.member_1 and m.member_2 = m1.member_2 and m.round < m1.round order by m.round desc limit 1;
  -- free part: most-raised area vs previous measurement (first time: highest area)
  v_best := null;
  for i in 1..4 loop
    v_d := case when m0.round is null then m1.areas[i] else m1.areas[i] - m0.areas[i] end;
    if v_best is null or v_d > v_best then v_best := v_d; v_k := i; end if;
  end loop;
  v_top := jsonb_build_object('key', v_keys[v_k], 'temp', m1.areas[v_k],
             'delta', case when m0.round is null then null else m1.areas[v_k] - m0.areas[v_k] end);
  select coalesce(e.paid_until > now(), false) into v_paid from private.couple_entitlements e where e.couple_code = c.code;
  v_paid := coalesce(v_paid, false);
  if not v_paid then
    return jsonb_build_object('enabled', true, 'partner_joined', true, 'measured', true, 'paid', false, 'top', v_top);
  end if;
  -- caution: area that dropped most vs previous measurement; none dropped / first time: lowest area
  v_best := null;
  for i in 1..4 loop
    v_d := case when m0.round is null then -m1.areas[i] else m1.areas[i] - m0.areas[i] end;
    if v_best is null or v_d < v_best then v_best := v_d; v_k := i; end if;
  end loop;
  if m0.round is not null and v_best >= 0 then
    v_best := null;
    for i in 1..4 loop if v_best is null or m1.areas[i] < v_best then v_best := m1.areas[i]; v_k := i; end if; end loop;
  end if;
  for v_ans in select a.answers from private.temp_answers a
      where a.couple_code = c.code and a.round = m1.round and a.user_id in (m1.member_1, m1.member_2) loop
    v_n := v_n + 1;
    for i in 1..10 loop v_pts[v_map[i]] := v_pts[v_map[i]] + (2 - v_ans[i]); v_max[v_map[i]] := v_max[v_map[i]] + 2; end loop;
  end loop;
  v_caution := jsonb_build_object('key', v_keys[v_k], 'temp', m1.areas[v_k],
     'change', case when m0.round is null then null else m1.areas[v_k] - m0.areas[v_k] end,
     'ratio', case when v_n = 2 then round(v_pts[v_k]::numeric / v_max[v_k], 3) end);
  -- one owner basic mission that fits the area (표현 3 / 여유 19 / 대화 9 / 행동 14)
  select jsonb_build_object('title', b.title, 'message', b.message) into v_mission
    from private.basic_missions b where b.idx = (array[3, 19, 9, 14])[v_k];
  -- keywords: missions done by either member + gratitude days, last 14 days vs the 7 days before the last 7
  select coalesce(jsonb_agg(jsonb_build_object('key', k, 'n', n, 'delta', d) order by n desc, ord), '[]'::jsonb) into v_kw from (
    select k, ord, count(*) n,
           count(*) filter (where day > v_today - 7) - count(*) filter (where day <= v_today - 7) d
      from (
        select w.k, w.ord, (d.accepted_at at time zone 'Asia/Seoul')::date as day
          from public.daily_missions d
          join (values ('talk', 1, '말|톡|목소리|인사|한마디|문장|칭찬|안부|통화|메시지'),
                       ('touch', 2, '안아|안기|손|어깨|주물|스킨십|토닥|포옹'),
                       ('time', 3, '같이|함께|산책|걷|집에서|노래|영상|사진|추억'),
                       ('plan', 4, '약속|기념일|계획|코스|주말|데이트'),
                       ('surprise', 5, '선물|깜짝|간식|음료|스티커|편지|이벤트|짤')) as w(k, ord, re)
            on (d.title || ' ' || d.message) ~ w.re
         where d.couple_code = c.code and d.accepted and d.target_id in (v_uid, v_partner)
           and d.accepted_at > now() - interval '14 days'
        union all
        select 'thanks', 0, g.sent_on from private.gratitude_senders g
         where g.couple_code = c.code and g.user_id in (v_uid, v_partner) and g.sent_on > v_today - 14
      ) x group by k, ord order by count(*) desc, ord limit 3) t;
  return jsonb_build_object('enabled', true, 'partner_joined', true, 'measured', true, 'paid', true, 'top', v_top,
    'keywords', v_kw, 'caution', v_caution, 'mission', v_mission);
end
$fn$;

revoke all on function private.temp_bonus(text, uuid, uuid, timestamptz, timestamptz) from public, anon, authenticated;
revoke all on function private.deliver_slot(uuid, date) from public, anon, authenticated;
revoke all on function private.deliver_all_today() from public, anon, authenticated;
revoke all on function private.heart_candidates(text, uuid, uuid) from public, anon, authenticated;
revoke all on function private.stamp_mission_ids() from public, anon, authenticated;
revoke all on function public.deliver_today() from public, anon, authenticated;
grant execute on function public.deliver_today() to authenticated;
revoke all on function public.send_secret_mission(text, text, text, text) from public, anon, authenticated;
grant execute on function public.send_secret_mission(text, text, text, text) to authenticated;
revoke all on function public.my_reservations() from public, anon, authenticated;
grant execute on function public.my_reservations() to authenticated;
revoke all on function public.create_self_mission() from public, anon, authenticated;
grant execute on function public.create_self_mission() to authenticated;
revoke all on function public.my_insight() from public, anon, authenticated;
grant execute on function public.my_insight() to authenticated;

-- ---------- security (v11.11 review): missions are written by the server only ----------
-- Clients keep SELECT on their couple's missions. INSERT / UPDATE / DELETE are gone: missions come from deliver_slot,
-- acceptance goes through accept_mission (auth.uid() must be the mission's target). Nobody can mint a done mission,
-- delete a missed one or move created_at to dodge the miss rule.
drop policy if exists "missions_member_all" on public.daily_missions;
drop policy if exists "missions_member_select" on public.daily_missions;
create policy "missions_member_select" on public.daily_missions for select to authenticated
  using (public.is_couple_member(couple_code));
revoke insert, update, delete on public.daily_missions from anon, authenticated;

create or replace function public.accept_mission(p_id text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $fn$
declare
  v_uid uuid := auth.uid();
  m public.daily_missions;
  c public.couples;
  v_role text;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if p_id is null or length(p_id) > 64 then raise exception 'mission_not_found' using errcode = 'P0002'; end if;
  select * into m from public.daily_missions where id = p_id for update;
  if not found then raise exception 'mission_not_found' using errcode = 'P0002'; end if;
  select * into c from public.couples where code = m.couple_code for update;
  if c.user_a = v_uid then v_role := 'A';
  elsif c.user_b = v_uid then v_role := 'B';
  else raise exception 'mission_not_found' using errcode = 'P0002';
  end if;
  -- only the target: stamped target_id (rows older than v11.3 have none: fall back to the seat)
  if m.target_id is distinct from v_uid and not (m.target_id is null and m.target_role = v_role) then
    raise exception 'not_your_mission' using errcode = 'P0001';
  end if;
  if not m.accepted then
    update public.daily_missions set accepted = true, accepted_at = now() where id = p_id;
    update public.couples
      set warmth_temp = least(45.0, warmth_temp + 1.2), completed_count = completed_count + 1
      where code = c.code;
  end if;
  return public.my_couple();
end
$fn$;
revoke all on function public.accept_mission(text) from public, anon, authenticated;
grant execute on function public.accept_mission(text) to authenticated;

-- ---------- security: 속마음 리포트 never uses 비밀방 (no topics, no partner post counts) ----------
create or replace function public.my_report()
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $fn$
declare c public.couples; e private.couple_entitlements; v_me text; v_partner text; v_paid boolean;
  v_total integer; v_way text; v_ready boolean;
begin
  if auth.uid() is null then return null; end if;
  if (private.paywall_on()).id is null then return jsonb_build_object('enabled', false); end if;
  select * into c from public.couples where user_a = auth.uid() or user_b = auth.uid() limit 1;
  if not found then return null; end if;
  if c.user_a is null or c.user_b is null then
    return jsonb_build_object('enabled', true, 'partner_joined', false);
  end if;
  v_me := case when c.user_a = auth.uid() then 'A' else 'B' end;
  v_partner := case when v_me = 'A' then 'B' else 'A' end;
  select * into e from private.couple_entitlements where couple_code = c.code;
  v_paid := coalesce(e.paid_until > now(), false);
  select count(*) into v_total from public.daily_missions d
    where d.couple_code = c.code and ((d.target_role = v_partner and d.accepted) or d.target_role = v_me);
  select w.k into v_way from (values
      ('penguin', 1, '안아|산책|걷|눈맞|눈 맞|폰|화면|티타임|톤'),
      ('parrot', 2, '말|톡|목소리|인사|한마디|문장|칭찬|안부|통화'),
      ('squirrel', 3, '약속|기념일|계획|코스'),
      ('bear', 4, '같이|함께|데이트|집에서|노래|영상'),
      ('rabbit', 5, '선물|깜짝|스티커|편지|비밀|이벤트')) as w(k, ord, re)
    join public.daily_missions d on d.couple_code = c.code and d.target_role = v_partner and d.accepted
      and (d.title || ' ' || d.message) ~ w.re
    group by w.k, w.ord order by count(*) desc, w.ord limit 1;
  v_ready := v_total >= 3 and v_way is not null;
  return jsonb_build_object(
    'enabled', true,
    'partner_joined', true,
    'partner_name', case when v_me = 'A' then c.name_b else c.name_a end,
    'ready', v_ready,
    'posts_ready', true,
    'pay_code', e.pay_code,
    'paid', v_paid,
    'way_key', case when v_ready then v_way end,
    'report', case when v_ready and v_paid then jsonb_build_object('mission_key', 'default') end);
end
$fn$;
revoke all on function public.my_report() from public, anon;
grant execute on function public.my_report() to authenticated;

commit;
notify pgrst, 'reload schema';
