-- Rollback for supabase_migration_v11_12_notes.sql: drops the 다정함 쪽지 RPCs and private.gratitude_notes (notes are
-- deleted; the gratitude-day records they created stay, like any 고마움 send) and restores the v11.11 deliver_slot
-- (reservations made before that day's 09:00 go out the same day). Also drops 미션 인증 (private.mission_proofs, the RPCs,
-- the two storage.objects policies -> nobody can read or upload proof photos any more) and sets 온도 재기 back to 14 days.
-- The 'mission-proofs' bucket is removed only when it is empty; Supabase blocks direct SQL deletes of stored files, so
-- uploaded photos must be emptied through the Storage API / dashboard first, then run this again. Safe to run more than once.
set client_encoding = 'UTF8';
begin;
drop function if exists public.send_note(text, text);
drop function if exists public.my_notes();
drop function if exists public.mark_note_seen(uuid);
drop table if exists private.gratitude_notes;
drop function if exists public.add_mission_proof(text, text, text);
drop function if exists public.my_partner_proofs();
drop table if exists private.mission_proofs;
drop policy if exists "mission_proofs_member_read" on storage.objects;
drop policy if exists "mission_proofs_member_insert" on storage.objects;
do $do$
begin
  if not exists (select 1 from storage.objects where bucket_id = 'mission-proofs') then
    delete from storage.buckets where id = 'mission-proofs';
  end if;
exception when others then
  raise notice 'mission-proofs bucket kept (%). Empty it through the Storage API, then delete it.', sqlerrm;
end
$do$;
update private.temp_config set interval_days = 14 where id = 1;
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
revoke all on function private.deliver_slot(uuid, date) from public, anon, authenticated;
commit;
notify pgrst, 'reload schema';
