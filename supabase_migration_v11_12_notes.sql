-- 우리사이 v11.12 (owner orders): 다정함 쪽지 + 비밀방 미션은 '다음 날' 09:00 슬롯으로.
-- Run AFTER supabase_migration_v11_11_core.sql. NOT applied to prod. Apply only after Security PASS + owner 배포해.
-- Down: supabase_migration_v11_12_notes_down.sql. Tests: scripts/run_local_sql_tests_v11_12.sh (local Postgres only).
-- Safe to run more than once.
-- * private.gratitude_notes: schema private (no usage for anon/authenticated), RLS on, no policies, nothing granted.
--   Clients reach it only through three SECURITY DEFINER RPCs (search_path = public, pg_temp, execute to authenticated only):
--     send_note(p_id, p_body)  caller must be a member of a couple whose partner has joined; body trimmed, 1..300 chars
--                              (longer is cut to 300); p_id = client id (1..64 chars) for retry-safe idempotency;
--                              abuse limit 50 notes per sender per KST day. The FIRST note of the KST day calls
--                              public.send_gratitude() - the same per-person-per-day gratitude record the temperature
--                              already counts (+grat_step 0.2, cap grat_cap 1.5, deduped with hearts) -> no double count.
--     my_notes()               notes the CURRENT partner sent me in the last 14 KST days (newest first, max 30).
--     mark_note_seen(p_id)     only the recipient can mark; returns whether a row changed.
-- * private.deliver_slot: a reservation is delivered only from the NEXT KST day's 09:00 slot (was: any made before
--   that day's 09:00, so a reservation at 08:00 went out the same morning). FIFO, one per day, rest roll to later days.
-- * 미션 인증 (memo + photo): private.mission_proofs (private schema, RLS on, no policies, no grants).
--     add_mission_proof(p_id, p_memo, p_photo)  only the mission's own target, only after it is accepted; memo trimmed,
--                              cut to 40 chars (empty -> null); photo must be an object the caller uploaded to
--                              storage 'mission-proofs' at <couple_code>/<auth.uid()>/<name>.jpg|png|webp; one proof per mission.
--     my_partner_proofs()      the CURRENT partner's proofs of the last 7 KST days (title, memo, photo path), max 10.
--   Storage bucket 'mission-proofs': PRIVATE, file_size_limit 204800 (200KB), image/jpeg|png|webp only. Policies on
--   storage.objects: SELECT only for the two members of the couple in folder 1; INSERT only into
--   <my couple code>/<my uid>/ with an image extension. No UPDATE / DELETE policies (no overwrite, no delete by clients).
--   Photos are shown through short-lived signed URLs (the bucket is never public).
-- * 온도 재기 주기 14 -> 7 days (private.temp_config.interval_days). my_temp / submit_temp compute the next date from the
--   last measurement + interval_days, so everyone already past 7 days can measure right away.
set client_encoding = 'UTF8';
begin;
create table if not exists private.gratitude_notes (
  id uuid primary key default gen_random_uuid(),
  couple_code text not null references public.couples(code) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  target_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null check (char_length(client_id) between 1 and 64),
  body text not null check (char_length(body) between 1 and 300),
  created_at timestamptz not null default now(),
  seen_at timestamptz
);
create unique index if not exists gratitude_notes_client on private.gratitude_notes(sender_id, client_id);
create index if not exists gratitude_notes_inbox on private.gratitude_notes(target_id, created_at desc);
alter table private.gratitude_notes enable row level security;
revoke all on table private.gratitude_notes from public, anon, authenticated;

create or replace function public.send_note(p_id text, p_body text)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, pg_temp
as $fn$
declare
  v_uid uuid := auth.uid();
  c public.couples;
  v_target uuid;
  v_body text := left(btrim(regexp_replace(coalesce(p_body, ''), '\s+', ' ', 'g')), 300);
  v_day_start timestamptz := ((now() at time zone 'Asia/Seoul')::date)::timestamp at time zone 'Asia/Seoul';
  v_new integer := 0;
  v_today integer;
  n private.gratitude_notes;
  g jsonb;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into c from public.couples where user_a = v_uid or user_b = v_uid order by created_at limit 1;
  if not found then raise exception 'couple_not_found' using errcode = 'P0002'; end if;
  v_target := case when c.user_a = v_uid then c.user_b else c.user_a end;
  if v_target is null then raise exception 'partner_not_joined' using errcode = 'P0001'; end if;
  if p_id is null or char_length(p_id) not between 1 and 64 or v_body = '' then
    raise exception 'bad_note' using errcode = '22023';
  end if;
  perform 1 from public.couples where code = c.code for update;
  select * into n from private.gratitude_notes where sender_id = v_uid and client_id = p_id;
  if n.id is null then
    select count(*) into v_today from private.gratitude_notes where sender_id = v_uid and created_at >= v_day_start;
    if v_today >= 50 then raise exception 'too_many_notes' using errcode = 'P0001'; end if;
    insert into private.gratitude_notes(couple_code, sender_id, target_id, client_id, body)
    values (c.code, v_uid, v_target, p_id, v_body)
    returning * into n;
    v_new := 1;
  end if;
  -- the temperature counts gratitude per person per KST day (private.gratitude_sends -> gratitude_senders); a second
  -- note the same day is a no-op there, so sending many notes never adds more than the one daily +0.2
  g := public.send_gratitude();
  return g || jsonb_build_object('note_id', n.id, 'sent', true, 'new', v_new = 1);
end
$fn$;

create or replace function public.my_notes()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $fn$
declare v_uid uuid := auth.uid(); c public.couples; v_partner uuid; v_from text;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into c from public.couples where user_a = v_uid or user_b = v_uid order by created_at limit 1;
  if not found then return '[]'::jsonb; end if;
  v_partner := case when c.user_a = v_uid then c.user_b else c.user_a end;
  if v_partner is null then return '[]'::jsonb; end if;
  v_from := case when c.user_a = v_uid then c.name_b else c.name_a end;
  return coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'body', x.body, 'from', v_from,
            'created_at', x.created_at, 'seen', x.seen_at is not null) order by x.created_at desc)
    from (select * from private.gratitude_notes g
           where g.couple_code = c.code and g.target_id = v_uid and g.sender_id = v_partner
             and g.created_at >= (((now() at time zone 'Asia/Seoul')::date - 13)::timestamp at time zone 'Asia/Seoul')
           order by g.created_at desc limit 30) x), '[]'::jsonb);
end
$fn$;

create or replace function public.mark_note_seen(p_id uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, pg_temp
as $fn$
declare v_uid uuid := auth.uid(); v_n integer;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  update private.gratitude_notes set seen_at = now() where id = p_id and target_id = v_uid and seen_at is null;
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', v_n = 1);
end
$fn$;

revoke all on function public.send_note(text, text) from public, anon, authenticated;
grant execute on function public.send_note(text, text) to authenticated;
revoke all on function public.my_notes() from public, anon, authenticated;
grant execute on function public.my_notes() to authenticated;
revoke all on function public.mark_note_seen(uuid) from public, anon, authenticated;
grant execute on function public.mark_note_seen(uuid) to authenticated;

-- ---------- 미션 인증 (memo + photo) ----------
create table if not exists private.mission_proofs (
  mission_id text primary key references public.daily_missions(id) on delete cascade,
  couple_code text not null references public.couples(code) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  memo text check (memo is null or char_length(memo) between 1 and 40),
  photo_path text check (photo_path is null or char_length(photo_path) between 1 and 200),
  created_at timestamptz not null default now(),
  check (memo is not null or photo_path is not null)
);
create index if not exists mission_proofs_couple on private.mission_proofs(couple_code, created_at desc);
alter table private.mission_proofs enable row level security;
revoke all on table private.mission_proofs from public, anon, authenticated;

insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values ('mission-proofs', 'mission-proofs', false, 204800, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = false, file_size_limit = 204800, allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp'];
drop policy if exists "mission_proofs_member_read" on storage.objects;
create policy "mission_proofs_member_read" on storage.objects for select to authenticated
  using (bucket_id = 'mission-proofs'
         and exists (select 1 from public.couples c
                      where c.code = (storage.foldername(name))[1] and auth.uid() in (c.user_a, c.user_b)));
drop policy if exists "mission_proofs_member_insert" on storage.objects;
create policy "mission_proofs_member_insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'mission-proofs'
              and array_length(storage.foldername(name), 1) = 2
              and (storage.foldername(name))[2] = auth.uid()::text
              and name ~ '\.(jpg|png|webp)$'
              and exists (select 1 from public.couples c
                           where c.code = (storage.foldername(name))[1] and auth.uid() in (c.user_a, c.user_b)));

create or replace function public.add_mission_proof(p_id text, p_memo text, p_photo text)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, pg_temp
as $fn$
declare
  v_uid uuid := auth.uid();
  d public.daily_missions;
  v_memo text := nullif(left(btrim(regexp_replace(coalesce(p_memo, ''), '\s+', ' ', 'g')), 40), '');
  v_photo text := nullif(btrim(coalesce(p_photo, '')), '');
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into d from public.daily_missions m where m.id = p_id;
  if not found or d.target_id is distinct from v_uid then raise exception 'not_your_mission' using errcode = '42501'; end if;
  if not d.accepted then raise exception 'not_done' using errcode = 'P0001'; end if;
  if v_memo is null and v_photo is null then raise exception 'empty_proof' using errcode = '22023'; end if;
  if v_photo is not null and (
       char_length(v_photo) > 200
       or split_part(v_photo, '/', 1) <> d.couple_code or split_part(v_photo, '/', 2) <> v_uid::text
       or split_part(v_photo, '/', 3) !~ '^[A-Za-z0-9_-]{1,80}\.(jpg|png|webp)$' or split_part(v_photo, '/', 4) <> ''
       or not exists (select 1 from storage.objects o where o.bucket_id = 'mission-proofs' and o.name = v_photo)) then
    raise exception 'bad_photo' using errcode = '22023';
  end if;
  insert into private.mission_proofs(mission_id, couple_code, user_id, memo, photo_path)
  values (d.id, d.couple_code, v_uid, v_memo, v_photo)
  on conflict (mission_id) do update set memo = coalesce(excluded.memo, private.mission_proofs.memo),
                                         photo_path = coalesce(excluded.photo_path, private.mission_proofs.photo_path);
  return jsonb_build_object('ok', true, 'memo', v_memo, 'photo', v_photo is not null);
end
$fn$;

create or replace function public.my_partner_proofs()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $fn$
declare v_uid uuid := auth.uid(); c public.couples; v_partner uuid; v_from text;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into c from public.couples where user_a = v_uid or user_b = v_uid order by created_at limit 1;
  if not found then return '[]'::jsonb; end if;
  v_partner := case when c.user_a = v_uid then c.user_b else c.user_a end;
  if v_partner is null then return '[]'::jsonb; end if;
  v_from := case when c.user_a = v_uid then c.name_b else c.name_a end;
  return coalesce((select jsonb_agg(jsonb_build_object('id', x.mission_id, 'title', x.title, 'memo', x.memo, 'photo', x.photo_path,
            'from', v_from, 'created_at', x.created_at) order by x.created_at desc)
    from (select p.*, d.title from private.mission_proofs p join public.daily_missions d on d.id = p.mission_id
           where p.couple_code = c.code and p.user_id = v_partner
             and p.created_at >= (((now() at time zone 'Asia/Seoul')::date - 6)::timestamp at time zone 'Asia/Seoul')
           order by p.created_at desc limit 10) x), '[]'::jsonb);
end
$fn$;
revoke all on function public.add_mission_proof(text, text, text) from public, anon, authenticated;
grant execute on function public.add_mission_proof(text, text, text) to authenticated;
revoke all on function public.my_partner_proofs() from public, anon, authenticated;
grant execute on function public.my_partner_proofs() to authenticated;

-- ---------- 온도 재기 주기 14 -> 7 days ----------
update private.temp_config set interval_days = 7 where id = 1;

-- ---------- 비밀방 미션: next KST day's 09:00 slot ----------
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
     and m.delivered_on is null
     -- v11.12: only reservations made on an EARLIER KST day (sent today, even before 09:00, goes out tomorrow 09:00)
     and m.created_at < (p_day::timestamp at time zone 'Asia/Seoul')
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
revoke all on function private.deliver_slot(uuid, date) from public, anon, authenticated;

commit;
notify pgrst, 'reload schema';
