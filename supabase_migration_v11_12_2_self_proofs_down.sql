-- Rollback for supabase_migration_v11_12_2_self_proofs.sql: restores the v11.12 add_mission_proof / my_partner_proofs
-- (daily_missions only) and drops private.self_mission_proofs (self-mission memos are deleted; uploaded photos stay in the
-- private bucket, unreadable through the app). Safe to run more than once.
set client_encoding = 'UTF8';
begin;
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
drop table if exists private.self_mission_proofs;
commit;
notify pgrst, 'reload schema';
