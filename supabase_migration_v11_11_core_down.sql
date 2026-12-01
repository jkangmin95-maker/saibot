-- Rollback for supabase_migration_v11_11_core.sql: restores the v11.10 functions (send_secret_mission delivers at once again,
-- my_temp without live/ratio, submit_temp v11.5 counting, heart via daily_missions.sender_id) and drops the v11.11 tables.
-- Also restores the v8 missions policy/grants, v9.1 accept_mission and v11 my_report.
-- Pending reservations are deleted (never delivered). Already delivered 09:00 missions stay in daily_missions (sender_id null).
set client_encoding = 'UTF8';
begin;
drop function if exists public.my_insight();
drop function if exists public.my_reservations();
drop function if exists public.deliver_today();
drop function if exists private.deliver_all_today();
drop function if exists private.deliver_slot(uuid, date);
CREATE OR REPLACE FUNCTION private.stamp_mission_ids()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if tg_op = 'INSERT' then
    new.sender_id := auth.uid();
    new.target_id := (select case new.target_role when 'A' then c.user_a when 'B' then c.user_b end
                        from public.couples c where c.code = new.couple_code);
  else
    new.sender_id := old.sender_id;
    new.target_id := old.target_id;
  end if;
  return new;
end
$function$;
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
       'areas', private.temp_areas_json(last.areas::numeric[])) end);
end
$function$;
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
    -- activity window
    if last.round is not null then
      v_start := last.measured_at;
      v_start_day := (v_start at time zone 'Asia/Seoul')::date;
      -- v11.5: a heart sent for the partner's mission counts as that sender's gratitude-day (same day counted once)
      select count(*) into v_grat from (
        select g.user_id, g.sent_on from private.gratitude_senders g
         where g.couple_code = c.code and g.user_id in (v_uid, v_partner) and g.sent_on > v_start_day
        union
        select h.sender_id, h.sent_on from private.mission_hearts h
         where h.couple_code = c.code and h.sender_id in (v_uid, v_partner) and h.doer_id in (v_uid, v_partner) and h.sent_on > v_start_day
      ) gd;
    else
      v_start := greatest(c.created_at, now() - make_interval(days => cfg.first_window_days));
      v_start_day := (v_start at time zone 'Asia/Seoul')::date;
      select count(*) into v_grat from (
        select g.user_id, g.sent_on from private.gratitude_senders g
         where g.couple_code = c.code and g.user_id in (v_uid, v_partner) and g.sent_on >= v_start_day
        union
        select h.sender_id, h.sent_on from private.mission_hearts h
         where h.couple_code = c.code and h.sender_id in (v_uid, v_partner) and h.doer_id in (v_uid, v_partner) and h.sent_on >= v_start_day
      ) gd;
    end if;
    -- missions: couple missions + both members' self missions, the same rule for both
    select count(*) filter (where done), count(*) filter (where missed) into v_done, v_miss from (
      select d.accepted and d.accepted_at > v_start and d.accepted_at <= now() as done,
             not d.accepted and d.created_at > v_start and d.created_at <= now() - make_interval(days => cfg.grace_days) as missed
        from public.daily_missions d where d.couple_code = c.code
         and d.sender_id in (v_uid, v_partner) and d.target_id in (v_uid, v_partner) and d.sender_id <> d.target_id
      union all
      select s.accepted and s.accepted_at > v_start and s.accepted_at <= now(),
             not s.accepted and s.created_at > v_start and s.created_at <= now() - make_interval(days => cfg.grace_days)
        from private.self_missions s where s.couple_code = c.code and s.user_id in (v_uid, v_partner)
    ) x;
    v_g := least(cfg.grat_cap, cfg.grat_step * v_grat);
    v_m := least(cfg.mission_cap, cfg.mission_step * v_done);
    v_pen := least(cfg.miss_cap, cfg.miss_step * v_miss);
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
CREATE OR REPLACE FUNCTION public.send_secret_mission(p_id text, p_title text, p_badge text, p_message text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  c public.couples;
  v_role text;
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  d public.daily_missions;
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
  -- 사이봇 was used by this couple today / yesterday (KST): the mission draft came from 비밀방
  if not exists (select 1 from public.sai_chat_usage u where u.couple_code = c.code and u.day >= v_today - 1 and u.call_count > 0)
     and not exists (select 1 from public.mission_gen_usage u where u.couple_code = c.code and u.day >= v_today - 1 and u.call_count > 0) then
    raise exception 'no_saibot_use' using errcode = 'P0001';
  end if;
  v_role := case when c.user_a = v_uid then 'A' else 'B' end;
  insert into public.daily_missions(id, couple_code, target_role, title, badge, message, accepted)
  values (p_id, c.code, case when v_role = 'A' then 'B' else 'A' end, btrim(p_title),
          coalesce(nullif(btrim(p_badge), ''), '오늘의 커플 추천 팁'), btrim(p_message), false)
  returning * into d;
  insert into private.mission_sources(mission_id, couple_code, sender_id, source) values (d.id, c.code, v_uid, 'secret');
  return jsonb_build_object('id', d.id, 'target_role', d.target_role, 'created_at', d.created_at);
end
$function$;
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
  if not exists (select 1 from private.mission_sources ms join public.daily_missions d on d.id = ms.mission_id
                  where ms.couple_code = c.code and ms.source = 'secret' and ms.sender_id = v_uid
                    and d.target_id = case when v_role = 'A' then c.user_b else c.user_a end
                    and ms.created_at > now() - interval '10 minutes') then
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
CREATE OR REPLACE FUNCTION private.heart_candidates(p_code text, p_doer uuid, p_caller uuid)
 RETURNS TABLE(mission_key text, done_on date)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select 'd:' || m.id, (m.accepted_at at time zone 'Asia/Seoul')::date
    from public.daily_missions m
   where m.couple_code = p_code and m.accepted and m.accepted_at is not null
     and m.target_id = p_doer and m.sender_id = p_caller
     and (m.accepted_at at time zone 'Asia/Seoul')::date >= (now() at time zone 'Asia/Seoul')::date - 1
$function$;
drop function if exists private.temp_bonus(text, uuid, uuid, timestamptz, timestamptz);
drop table if exists private.daily_slots;
drop table if exists private.mission_reservations;
drop table if exists private.basic_missions;
revoke all on function public.my_temp() from public, anon, authenticated;
grant execute on function public.my_temp() to authenticated;
revoke all on function public.submit_temp(smallint[]) from public, anon, authenticated;
grant execute on function public.submit_temp(smallint[]) to authenticated;
revoke all on function public.send_secret_mission(text, text, text, text) from public, anon, authenticated;
grant execute on function public.send_secret_mission(text, text, text, text) to authenticated;
revoke all on function public.create_self_mission() from public, anon, authenticated;
grant execute on function public.create_self_mission() to authenticated;
revoke all on function private.heart_candidates(text, uuid, uuid) from public, anon, authenticated;
revoke all on function private.stamp_mission_ids() from public, anon, authenticated;
drop policy if exists "missions_member_select" on public.daily_missions;
drop policy if exists "missions_member_all" on public.daily_missions;
create policy "missions_member_all" on public.daily_missions for all to authenticated
  using (public.is_couple_member(couple_code))
  with check (public.is_couple_member(couple_code));
grant select, insert, update, delete on public.daily_missions to authenticated;
CREATE OR REPLACE FUNCTION public.accept_mission(p_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  m public.daily_missions;
  c public.couples;
  v_role text;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into m from public.daily_missions where id = p_id for update;
  if not found then raise exception 'mission_not_found' using errcode = 'P0002'; end if;
  select * into c from public.couples where code = m.couple_code for update;
  if c.user_a = v_uid then v_role := 'A';
  elsif c.user_b = v_uid then v_role := 'B';
  else raise exception 'mission_not_found' using errcode = 'P0002';
  end if;
  if m.target_role <> v_role then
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
$function$;
CREATE OR REPLACE FUNCTION public.my_report()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare c public.couples; e private.couple_entitlements; v_me text; v_partner text; v_paid boolean;
  v_total integer; v_way text; v_topics jsonb; v_ready boolean; v_partner_uid uuid; v_secret_n integer;
  v_secret_hit boolean; snap private.report_snapshots;
  -- 비밀방 keys count only from posts written before today (KST): the gate and the report move at most once a day,
  -- at KST midnight, and a post cannot be tied to a report change the same day.
  v_cut timestamptz := date_trunc('day', now() at time zone 'Asia/Seoul') at time zone 'Asia/Seoul';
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
  v_partner_uid := case when v_me = 'A' then c.user_b else c.user_a end;
  select * into e from private.couple_entitlements where couple_code = c.code;
  v_paid := coalesce(e.paid_until > now(), false);

  -- the partner's 비밀방 entries written at/after the partner's own [확인했어요] for this couple
  select count(*) into v_secret_n from private.secret_topic_tags t
    join private.secret_report_consents s on s.user_id = t.author_user and s.couple_code = t.couple_code
    where t.couple_code = c.code and t.author_user = v_partner_uid and t.created_at >= s.consented_at and t.created_at < v_cut;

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

  if v_ready and v_paid then
    select * into snap from private.report_snapshots where couple_code = c.code and viewer_user = auth.uid();
    if found and snap.made_at > now() - interval '7 days' then
      v_topics := snap.topics;
    else
      select exists (select 1 from private.secret_topic_tags t
          join private.secret_report_consents s on s.user_id = t.author_user and s.couple_code = t.couple_code
          where coalesce(v_secret_n, 0) >= 3 and t.couple_code = c.code and t.author_user = v_partner_uid
            and t.created_at >= s.consented_at and t.created_at < v_cut and t.topic <> 'default'
          group by t.topic having count(*) >= 2)
        into v_secret_hit;

      select coalesce(jsonb_agg(t.k order by t.n desc, t.ord), '[]'::jsonb) into v_topics from (
        select x.k, x.ord, sum(x.n) n from (
          select w.k, w.ord, count(*) n from (values
              ('phone', 1, '폰|스마트폰|핸드폰|휴대폰|유튜브|인스타|릴스|게임|화면|만 보|만봐'),
              ('contact', 2, '연락|답장|읽씹|카톡|톡|전화|바빠|바쁘|바쁨|무소식|기다리'),
              ('affection', 3, '표현|사랑|좋아|예쁘|애정|스킨십|안아|고마|관심|무심|외로'),
              ('date', 4, '데이트|코스|계획|약속|주말|식당|카페|매번 나만|맨날 나만'),
              ('tone', 5, '말투|짜증|화내|차가|무뚝뚝|단답|퉁명|상처|예민')) as w(k, ord, re)
            join public.daily_missions d on d.couple_code = c.code and d.target_role = v_me
              and lower(d.title || ' ' || d.message) ~ w.re
            group by w.k, w.ord
          union all
          select t.topic, array_position(array['phone', 'contact', 'affection', 'date', 'tone'], t.topic), count(*)
            from private.secret_topic_tags t
            join private.secret_report_consents s on s.user_id = t.author_user and s.couple_code = t.couple_code
            where coalesce(v_secret_n, 0) >= 3
              and t.couple_code = c.code and t.author_user = v_partner_uid and t.created_at >= s.consented_at and t.created_at < v_cut
              and t.topic <> 'default'
            group by t.topic
            having count(*) >= 2
        ) x group by x.k, x.ord order by sum(x.n) desc, x.ord limit 3) t;

      if coalesce(v_secret_hit, false) then
        insert into private.report_snapshots(couple_code, viewer_user, topics, made_at)
          values (c.code, auth.uid(), v_topics, now())
        on conflict (couple_code, viewer_user) do update set topics = excluded.topics, made_at = excluded.made_at;
      end if;
    end if;
  end if;

  return jsonb_build_object(
    'enabled', true,
    'partner_joined', true,
    'partner_name', case when v_me = 'A' then c.name_b else c.name_a end,
    'ready', v_ready,
    'posts_ready', coalesce(v_secret_n, 0) >= 3,
    'pay_code', e.pay_code,
    'paid', v_paid,
    'way_key', case when v_ready then v_way end,
    'report', case when v_ready and v_paid then jsonb_build_object(
      'topics', v_topics,
      'mission_key', coalesce(v_topics ->> 0, 'default')) end);
end $function$;
revoke all on function public.accept_mission(text) from public, anon, authenticated;
grant execute on function public.accept_mission(text) to authenticated;
revoke all on function public.my_report() from public, anon;
grant execute on function public.my_report() to authenticated;
commit;
notify pgrst, 'reload schema';
