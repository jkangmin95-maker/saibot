#!/bin/bash
# Throwaway local Postgres check for v11.12 (다정함 쪽지 + next-day 비밀방 delivery). Never point it at Supabase.
# PGHOST=localhost PGPORT=55432 PGUSER=postgres bash scripts/run_local_sql_tests_v11_12.sh
set -u
cd "$(dirname "$0")/.."
export PGHOST=${PGHOST:-localhost} PGPORT=${PGPORT:-55432} PGUSER=${PGUSER:-postgres}
DB=${DB:-urisai_v1112_test}
P="psql -q -X"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
$P -d postgres -c "drop database if exists $DB" -c "create database $DB" >/dev/null
$P -d $DB -v ON_ERROR_STOP=1 -f scripts/local_supabase_stub.sql >/dev/null 2>&1 || { echo "stub failed"; exit 1; }
$P -d $DB -v ON_ERROR_STOP=1 -f scripts/local_storage_stub.sql >/dev/null 2>&1 || { echo "storage stub failed"; exit 1; }
for f in supabase_schema.sql supabase_migration_v8_kakao.sql supabase_migration_v9_chat.sql supabase_migration_v9_1_review.sql supabase_migration_v10_share_quiz.sql supabase_migration_v10_4_gratitude.sql supabase_migration_v10_5_book_clicks.sql supabase_migration_v11_paywall.sql supabase_migration_v11_2_book_click_paywall.sql supabase_migration_v11_3_temp.sql supabase_migration_v11_5_heart.sql supabase_migration_v11_9_temp_scale.sql supabase_migration_v11_9_review.sql supabase_migration_v11_9_prompt_encoding.sql supabase_migration_v11_9_1_review_link.sql supabase_migration_v11_11_core.sql supabase_migration_v11_11_prompt.sql; do
  sed -E 's/^create extension if not exists http with schema extensions;//' $f | $P -d $DB -v ON_ERROR_STOP=1 -f - >/dev/null 2>&1 || { echo "FAILED $f"; exit 1; }
done
FAILS=0; PASSES=0
a() { $P -d $DB -v ON_ERROR_STOP=1 -f "$1" >/dev/null 2>$TMP/err && { echo "  PASS $2"; PASSES=$((PASSES + 1)); } || { echo "  FAIL $2"; cat $TMP/err; FAILS=$((FAILS + 1)); }; }
x() { $P -d $DB -v ON_ERROR_STOP=1 -c "$1" >/dev/null 2>$TMP/err && { echo "  FAIL $2 (no error)"; FAILS=$((FAILS + 1)); } || { grep -q "$3" $TMP/err && { echo "  PASS $2"; PASSES=$((PASSES + 1)); } || { echo "  FAIL $2"; cat $TMP/err; FAILS=$((FAILS + 1)); }; }; }
c() { if [ "$2" = "$3" ]; then echo "  PASS $1"; PASSES=$((PASSES + 1)); else echo "  FAIL $1 (got $2, want $3)"; FAILS=$((FAILS + 1)); fi; }
q() { $P -d $DB -tAc "$1" 2>&1 | tail -1; }
as() { echo "select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated')::text, false); set role authenticated;"; }
A=0c000000-0000-0000-0000-00000000000a; B=0c000000-0000-0000-0000-00000000000b; X=0c000000-0000-0000-0000-00000000000c; Y=0c000000-0000-0000-0000-00000000000d; S=0c000000-0000-0000-0000-00000000000e
$P -d $DB -v ON_ERROR_STOP=1 >/dev/null <<SQL || { echo "seed failed"; exit 1; }
insert into auth.users(id) values ('$A'), ('$B'), ('$X'), ('$Y'), ('$S');
insert into public.couples(code, user_a, user_b, name_a, name_b, created_at) values ('S2-AAAAAA', '$A', '$B', '민수', '지은', now() - interval '60 days'),
  ('S2-XXXXXX', '$X', '$Y', 'x', 'y', now() - interval '60 days'), ('S2-SSSSSS', '$S', null, 's', null, now() - interval '1 day');
insert into public.sai_chat_usage(couple_code, day, call_count) values ('S2-AAAAAA', (now() at time zone 'Asia/Seoul')::date, 1);
SQL
TODAY=$(q "select (now() at time zone 'Asia/Seoul')::date")

a supabase_migration_v11_12_notes.sql "v11.12 up"; a supabase_migration_v11_12_notes.sql "v11.12 up again (idempotent)"

# 1) security shape
c "gratitude_notes not readable by authenticated" "$($P -d $DB -tAc "$(as $A) select count(*) from private.gratitude_notes;" 2>&1 | grep -c 'permission denied')" "1"
c "RLS on, no policies" "$(q "select relrowsecurity::text||'/'||(select count(*) from pg_policies where tablename='gratitude_notes') from pg_class where oid='private.gratitude_notes'::regclass")" "true/0"
c "RPCs: authenticated yes, anon no" "$(q "select has_function_privilege('authenticated','public.send_note(text,text)','EXECUTE')::text||has_function_privilege('anon','public.send_note(text,text)','EXECUTE')::text||has_function_privilege('anon','public.my_notes()','EXECUTE')::text||has_function_privilege('anon','public.mark_note_seen(uuid)','EXECUTE')::text||has_function_privilege('authenticated','private.deliver_slot(uuid,date)','EXECUTE')::text")" "truefalsefalsefalsefalse"
c "all new functions SECURITY DEFINER, search_path ends with pg_temp" "$(q "select count(*) from pg_proc where proname in ('send_note','my_notes','mark_note_seen','deliver_slot') and prosecdef and array_to_string(proconfig, ',') like '%pg_temp'")" "4"
x "select set_config('request.jwt.claims', '{\"role\":\"anon\"}', false); select public.send_note('n1', 'hi')" "anonymous caller rejected" "not_authenticated"
x "$(as $S) select public.send_note('n1', 'hi')" "partner not joined rejected" "partner_not_joined"
x "$(as $A) select public.send_note('n0', '   ')" "empty note rejected" "bad_note"

# 2) note + temperature (+0.2 once per person per KST day)
$P -d $DB -c "insert into private.temp_measurements(couple_code, round, member_1, member_2, total, areas, measured_at) values ('S2-AAAAAA', 1, least('$A'::uuid,'$B'::uuid), greatest('$A'::uuid,'$B'::uuid), 36.5, array[36.5,36.5,36.5,36.5], now() - interval '2 days')" >/dev/null 2>$TMP/m || cat $TMP/m
L0=$(q "$(as $A) select public.my_temp()->'last'->>'live';")
c "A sends note -> first_today + note_id" "$(q "$(as $A) select (public.send_note('n1', '  어제 데리러 와줘서   고마워  ')->>'first_today');")" "true"
c "note body normalised" "$(q "select body from private.gratitude_notes where client_id='n1'")" "어제 데리러 와줘서 고마워"
L1=$(q "$(as $A) select public.my_temp()->'last'->>'live';")
c "live temp +0.2 after first note" "$(q "select round($L1 - $L0, 1)")" "0.2"
c "second note same day sent" "$(q "$(as $A) select public.send_note('n2', '사랑해')->>'first_today';")" "false"
c "no double count: still +0.2" "$(q "$(as $A) select round((public.my_temp()->'last'->>'live')::numeric - $L0, 1);")" "0.2"
c "retry same client id = idempotent (1 row)" "$(q "$(as $A) select public.send_note('n2', 'x')->>'new';")|$(q "select count(*) from private.gratitude_notes where client_id='n2'")" "false|1"
c "body clamped to 300" "$(q "$(as $A) select public.send_note('n3', repeat('가', 600))->>'sent';")|$(q "select char_length(body) from private.gratitude_notes where client_id='n3'")" "true|300"
c "B's note adds B's own +0.2 (per person)" "$(q "$(as $B) select public.send_note('b1', '나도 고마워')->>'first_today';")|$(q "$(as $A) select round((public.my_temp()->'last'->>'live')::numeric - $L0, 1);")" "true|0.4"
c "old send_gratitude same day = no extra" "$(q "$(as $A) select public.send_gratitude()->>'first_today';")|$(q "$(as $A) select round((public.my_temp()->'last'->>'live')::numeric - $L0, 1);")" "false|0.4"
c "gratitude cap still 1.5" "$(q "select (private.temp_bonus('S2-AAAAAA', '$A', '$B', now() - interval '400 days', now() - interval '400 days'))[1] <= 1.5")" "t"

# 3) inbox
c "B sees A's 3 notes, newest first, from name" "$(q "$(as $B) select jsonb_array_length(public.my_notes())||'/'||(public.my_notes()->0->>'from')||'/'||(public.my_notes()->-1->>'body');")" "3/민수/어제 데리러 와줘서 고마워"
c "A sees only B's note" "$(q "$(as $A) select jsonb_array_length(public.my_notes());")" "1"
c "other couple sees nothing" "$(q "$(as $X) select jsonb_array_length(public.my_notes());")" "0"
NID=$(q "select id from private.gratitude_notes where client_id='n1'")
c "sender cannot mark own note seen" "$(q "$(as $A) select public.mark_note_seen('$NID')->>'ok';")" "false"
c "outsider cannot mark seen" "$(q "$(as $X) select public.mark_note_seen('$NID')->>'ok';")" "false"
c "recipient marks seen once" "$(q "$(as $B) select public.mark_note_seen('$NID')->>'ok';")|$(q "$(as $B) select public.mark_note_seen('$NID')->>'ok';")" "true|false"
c "seen flag returned" "$(q "$(as $B) select count(*) from jsonb_to_recordset(public.my_notes()) as r(seen boolean) where seen;")" "1"
$P -d $DB -c "insert into private.gratitude_notes(couple_code, sender_id, target_id, client_id, body) select 'S2-AAAAAA', '$X', '$Y', 'spam'||g, 'x' from generate_series(1,50) g" >/dev/null 2>$TMP/s || cat $TMP/s
$P -d $DB -c "update private.gratitude_notes set sender_id='$A', target_id='$B' where client_id like 'spam%'" >/dev/null
x "$(as $A) select public.send_note('n51', 'x')" "abuse limit 50/day" "too_many_notes"

# 4) 비밀방: reservation goes out only from the NEXT KST day's 09:00 slot
D2=$(q "select ('$TODAY'::date - 1)")
q "$(as $A) select public.send_secret_mission('m-1764000000001', '아침 예약', '', '본문이에요.');" >/dev/null
# made yesterday 08:00 KST (before that day's 09:00) -> must NOT go out yesterday, but the day after
$P -d $DB -c "update private.mission_reservations set created_at = (('$D2'::date + time '08:00') at time zone 'Asia/Seoul') where client_id='m-1764000000001'" >/dev/null
c "reserved before 09:00 -> same day's slot is basic" "$(q "select private.deliver_slot('$B', '$D2') is not null")|$(q "select kind from private.daily_slots where target_id='$B' and day='$D2'")" "t|basic"
if [ "$(q "select now() >= ((now() at time zone 'Asia/Seoul')::date + time '09:00') at time zone 'Asia/Seoul'")" = "t" ]; then
  c "next day's 09:00 slot = the reservation" "$(q "$(as $B) select public.deliver_today()->>'ok';")|$(q "select kind from private.daily_slots where target_id='$B' and day='$TODAY'")" "true|secret"
  q "$(as $A) select public.send_secret_mission('m-1764000000002', '오늘 예약', '', '본문.');" >/dev/null
  c "reservation made today stays reserved today" "$(q "select delivered_on is null from private.mission_reservations where client_id='m-1764000000002'")" "t"
else
  c "before 09:00: deliver_today no-op" "$(q "$(as $B) select public.deliver_today()->>'ok';")" "false"
fi
# multiple reservations roll one per day
$P -d $DB -c "delete from private.daily_slots where couple_code='S2-XXXXXX'; delete from public.daily_missions where couple_code='S2-XXXXXX'" >/dev/null
$P -d $DB -c "insert into private.mission_reservations(couple_code, sender_id, target_id, client_id, title, message, created_at) values ('S2-XXXXXX', '$X', '$Y', 'r1', '첫째', 'm', now() - interval '10 days'), ('S2-XXXXXX', '$X', '$Y', 'r2', '둘째', 'm', now() - interval '10 days' + interval '1 minute')" >/dev/null
for k in 5 4 3; do q "select private.deliver_slot('$Y', '$TODAY'::date - $k)" >/dev/null; done
c "two reservations roll over two days, then basic" "$(q "select string_agg(kind, ',' order by day) from private.daily_slots where target_id='$Y'")" "secret,secret,basic"

# 4b) partner sees nothing of a reservation before its 09:00 slot
q "$(as $A) select public.send_secret_mission('m-1764000000005', '비밀 예약', '', '본문.');" >/dev/null
c "partner: no daily_missions row, no reservation visible before delivery" "$(q "$(as $B) select count(*) from public.daily_missions where title='비밀 예약';")|$(q "$(as $B) select jsonb_array_length(public.my_reservations());")|$($P -d $DB -tAc "$(as $B) select count(*) from private.mission_reservations;" 2>&1 | grep -c 'permission denied')" "0|0|1"
c "deliver_today for partner today cannot pick a reservation made today" "$(q "$(as $B) select public.deliver_today();" >/dev/null; q "select count(*) from public.daily_missions where title='비밀 예약'")" "0"

# 6) 미션 인증 (memo + photo) + storage policies
c "bucket private, 200KB, images only" "$(q "select public::text||'/'||file_size_limit||'/'||array_to_string(allowed_mime_types, ',') from storage.buckets where id='mission-proofs'")" "false/204800/image/jpeg,image/png,image/webp"
PM=$(q "select private.deliver_slot('$B', '$TODAY'::date - 8)")
[ -n "$PM" ] && [ "$PM" != "" ] || PM=$(q "select mission_id from private.daily_slots where target_id='$B' order by day limit 1")
x "$(as $B) select public.add_mission_proof('$PM', '좋았어', null)" "proof before done rejected" "not_done"
q "$(as $B) select public.accept_mission('$PM');" >/dev/null
x "$(as $A) select public.add_mission_proof('$PM', 'x', null)" "proof by non-target rejected" "not_your_mission"
x "$(as $B) select public.add_mission_proof('$PM', '   ', null)" "empty proof rejected" "empty_proof"
c "memo trimmed + cut to 40" "$(q "$(as $B) select public.add_mission_proof('$PM', repeat('하', 70), null)->>'ok';")|$(q "select char_length(memo) from private.mission_proofs where mission_id='$PM'")" "true|40"
c "storage: B uploads into own couple/user folder" "$(q "$(as $B) insert into storage.objects(bucket_id, name) values ('mission-proofs', 'S2-AAAAAA/$B/p1.jpg') returning 'ok';")" "ok"
x "$(as $B) insert into storage.objects(bucket_id, name) values ('mission-proofs', 'S2-AAAAAA/$A/p2.jpg')" "storage: cannot upload into partner's user folder" "row-level security"
x "$(as $X) insert into storage.objects(bucket_id, name) values ('mission-proofs', 'S2-AAAAAA/$X/p3.jpg')" "storage: outsider cannot upload into the couple folder" "row-level security"
x "$(as $B) insert into storage.objects(bucket_id, name) values ('mission-proofs', 'S2-AAAAAA/$B/p4.html')" "storage: non-image extension rejected" "row-level security"
x "$(as $B) insert into storage.objects(bucket_id, name) values ('mission-proofs', 'S2-AAAAAA/$B/sub/p5.jpg')" "storage: nested path rejected" "row-level security"
c "storage: partner A can read it, outsider X cannot" "$(q "$(as $A) select count(*) from storage.objects where bucket_id='mission-proofs';")|$(q "$(as $X) select count(*) from storage.objects where bucket_id='mission-proofs';")" "1|0"
c "storage: no update/delete by clients" "$(q "$(as $B) with u as (update storage.objects set name='S2-AAAAAA/$B/z.jpg' where bucket_id='mission-proofs' returning 1) select count(*) from u;")|$(q "$(as $B) with d as (delete from storage.objects where bucket_id='mission-proofs' returning 1) select count(*) from d;")" "0|0"
x "$(as $B) select public.add_mission_proof('$PM', null, 'S2-AAAAAA/$B/nothere.jpg')" "photo must exist in the bucket" "bad_photo"
x "$(as $B) select public.add_mission_proof('$PM', null, 'S2-XXXXXX/$B/p1.jpg')" "photo must be in own couple folder" "bad_photo"
c "proof with photo saved" "$(q "$(as $B) select public.add_mission_proof('$PM', '짠', 'S2-AAAAAA/$B/p1.jpg')->>'photo';")" "true"
c "partner A sees B's proof (memo + photo path + title)" "$(q "$(as $A) select jsonb_array_length(public.my_partner_proofs())||'/'||(public.my_partner_proofs()->0->>'memo')||'/'||(public.my_partner_proofs()->0->>'photo')||'/'||(public.my_partner_proofs()->0->>'from');")" "1/짠/S2-AAAAAA/$B/p1.jpg/지은"
c "B (author) and outsider see no partner proofs" "$(q "$(as $B) select jsonb_array_length(public.my_partner_proofs());")|$(q "$(as $X) select jsonb_array_length(public.my_partner_proofs());")" "0|0"
c "mission_proofs not readable by authenticated" "$($P -d $DB -tAc "$(as $A) select count(*) from private.mission_proofs;" 2>&1 | grep -c 'permission denied')" "1"
c "proof RPCs: anon no, authenticated yes" "$(q "select has_function_privilege('anon','public.add_mission_proof(text,text,text)','EXECUTE')::text||has_function_privilege('anon','public.my_partner_proofs()','EXECUTE')::text||has_function_privilege('authenticated','public.my_partner_proofs()','EXECUTE')::text")" "falsefalsetrue"

# 7) 온도 재기 7일
c "interval_days = 7" "$(q "select interval_days from private.temp_config where id=1")" "7"
$P -d $DB -c "update private.temp_measurements set measured_at = now() - interval '8 days' where couple_code='S2-AAAAAA'" >/dev/null
c "measured 8 days ago -> can measure now (status not done, days_left 0)" "$(q "$(as $A) select (public.my_temp()->>'status')||'/'||(public.my_temp()->>'days_left');")" "not_started/0"
$P -d $DB -c "update private.temp_measurements set measured_at = now() - interval '3 days' where couple_code='S2-AAAAAA'" >/dev/null
c "measured 3 days ago -> 4 days left" "$(q "$(as $A) select (public.my_temp()->>'status')||'/'||(public.my_temp()->>'days_left');")" "done/4"

# 5) down / up
a supabase_migration_v11_12_notes_down.sql "down"; a supabase_migration_v11_12_notes_down.sql "down again"
c "down: notes/proof tables + RPCs gone" "$(q "select (select count(*) from pg_tables where schemaname='private' and tablename in ('gratitude_notes','mission_proofs'))||'/'||(select count(*) from pg_proc where proname in ('send_note','my_notes','mark_note_seen','add_mission_proof','my_partner_proofs'))")" "0/0"
c "down: storage policies gone, non-empty bucket kept, interval back to 14" "$(q "select (select count(*) from pg_policies where schemaname='storage' and policyname like 'mission_proofs%')||'/'||(select count(*) from storage.buckets where id='mission-proofs')||'/'||(select interval_days from private.temp_config where id=1)")" "0/1/14"
c "down: v11.11 deliver_slot back" "$(q "select (pg_get_functiondef('private.deliver_slot'::regproc) like '%m.created_at < v_slot%')::text||(pg_get_functiondef('private.deliver_slot'::regproc) like '%v11.12%')::text")" "truefalse"
c "down: deliver_slot still not executable by clients" "$(q "select has_function_privilege('authenticated','private.deliver_slot(uuid,date)','EXECUTE')::text")" "false"
$P -d $DB -c "delete from storage.objects where bucket_id='mission-proofs'" >/dev/null
a supabase_migration_v11_12_notes_down.sql "down with empty bucket"
c "down: empty bucket removed" "$(q "select count(*) from storage.buckets where id='mission-proofs'")" "0"
a supabase_migration_v11_12_notes.sql "up after down"
c "up after down: works" "$(q "$(as $B) select public.send_note('again', '다시')->>'sent';")" "true"
[ -n "${KEEP:-}" ] || { $P -d postgres -c "drop database if exists $DB" >/dev/null && echo "dropped $DB"; }
echo "TOTAL PASS = $PASSES  FAIL = $FAILS"
[ $FAILS -eq 0 ]
