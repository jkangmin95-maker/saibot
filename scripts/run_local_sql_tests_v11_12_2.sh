#!/bin/bash
# Throwaway local Postgres check for v11.12-2 (self-mission proofs). Never point it at Supabase.
# PGHOST=localhost PGPORT=55432 PGUSER=postgres bash scripts/run_local_sql_tests_v11_12.sh
set -u
cd "$(dirname "$0")/.."
export PGHOST=${PGHOST:-localhost} PGPORT=${PGPORT:-55432} PGUSER=${PGUSER:-postgres}
DB=${DB:-urisai_v11122_test}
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

a supabase_migration_v11_12_notes.sql "v11.12 up"
a supabase_migration_v11_12_2_self_proofs.sql "v11.12-2 up"; a supabase_migration_v11_12_2_self_proofs.sql "v11.12-2 up again (idempotent)"
$P -d $DB -v ON_ERROR_STOP=1 >/dev/null <<SQL || { echo "seed2 failed"; exit 1; }
insert into private.self_missions(id, couple_code, user_id, title, message, accepted) values ('sm-a', 'S2-AAAAAA', '$A', '고마운 일 하나 말로 전하기', 'm', true), ('sm-x', 'S2-XXXXXX', '$X', 'tx', 'm', true);
insert into private.self_missions(id, couple_code, user_id, title, message, accepted, created_on) values ('sm-a2', 'S2-AAAAAA', '$A', 't2', 'm', false, (now() at time zone 'Asia/Seoul')::date - 1);
insert into public.daily_missions(id, couple_code, target_role, target_id, title, badge, message, accepted, accepted_at)
  select 'dm-b', 'S2-AAAAAA', case when user_a = '$B' then 'A' else 'B' end, '$B', '연인이 보낸 미션', 'b', 'm', true, now() from public.couples where code = 'S2-AAAAAA';
insert into storage.objects(bucket_id, name, owner) values ('mission-proofs', 'S2-AAAAAA/$A/p1.jpg', '$A');
SQL
c "self_mission_proofs: RLS on, no policies, no grants" "$(q "select relrowsecurity::text||'/'||(select count(*) from pg_policies where tablename='self_mission_proofs')||'/'||has_table_privilege('authenticated','private.self_mission_proofs','SELECT')::text from pg_class where oid='private.self_mission_proofs'::regclass")" "true/0/false"
c "anon cannot call add_mission_proof / my_partner_proofs" "$(q "select has_function_privilege('anon','public.add_mission_proof(text,text,text)','EXECUTE')::text||has_function_privilege('anon','public.my_partner_proofs()','EXECUTE')::text")" "falsefalse"
c "A proofs own accepted self mission (memo + photo)" "$(q "$(as $A) select public.add_mission_proof('sm-a', '  오늘   말했어 ', 'S2-AAAAAA/$A/p1.jpg')->>'ok';")|$(q "select memo from private.self_mission_proofs where mission_id='sm-a'")" "true|오늘 말했어"
c "memo clamped to 40" "$(q "$(as $A) select public.add_mission_proof('sm-a', repeat('가', 90), null)->>'ok';")|$(q "select char_length(memo)||'/'||(photo_path is not null)::text from private.self_mission_proofs where mission_id='sm-a'")" "true|40/true"
x "$(as $B) select public.add_mission_proof('sm-a', 'hi', null)" "partner cannot proof A's self mission" "not_your_mission"
x "$(as $X) select public.add_mission_proof('sm-a', 'hi', null)" "other couple cannot proof A's self mission" "not_your_mission"
x "$(as $A) select public.add_mission_proof('sm-a2', 'hi', null)" "not-yet-done self mission rejected" "not_done"
x "$(as $A) select public.add_mission_proof('sm-x', 'hi', null)" "other couple's self mission id rejected" "not_your_mission"
x "$(as $A) select public.add_mission_proof('nope', 'hi', null)" "unknown id rejected" "not_your_mission"
x "$(as $A) select public.add_mission_proof('sm-a', null, 'S2-XXXXXX/$A/p1.jpg')" "photo in other couple folder rejected" "bad_photo"
x "$(as $A) select public.add_mission_proof('sm-a', null, 'S2-AAAAAA/$A/missing.jpg')" "photo not in bucket rejected" "bad_photo"
x "$(as $A) select public.add_mission_proof('sm-a', '  ', null)" "empty proof rejected" "empty_proof"
c "daily mission proof still works (B, partner-sent)" "$(q "$(as $B) select public.add_mission_proof('dm-b', '했어', null)->>'ok';")" "true"
c "B sees A's self-mission proof with title + photo" "$(q "$(as $B) select (select string_agg(e->>'title'||'|'||coalesce(e->>'memo','')||'|'||(e->>'photo' is not null)::text, ',') from jsonb_array_elements(public.my_partner_proofs()) e);")" "고마운 일 하나 말로 전하기|$(printf '가%.0s' $(seq 40))|true"
c "A sees B's daily proof only" "$(q "$(as $A) select (select string_agg(e->>'title', ',') from jsonb_array_elements(public.my_partner_proofs()) e);")" "연인이 보낸 미션"
c "other couple sees nothing" "$(q "$(as $X) select jsonb_array_length(public.my_partner_proofs());")" "0"
a supabase_migration_v11_12_2_self_proofs_down.sql "v11.12-2 down"; a supabase_migration_v11_12_2_self_proofs_down.sql "v11.12-2 down again (idempotent)"
c "down: table gone" "$(q "select to_regclass('private.self_mission_proofs') is null")" "t"
x "$(as $A) select public.add_mission_proof('sm-a', 'hi', null)" "down: self mission id rejected again (v11.12 behaviour)" "not_your_mission"
c "down: daily proofs kept + still readable" "$(q "$(as $A) select jsonb_array_length(public.my_partner_proofs());")" "1"
a supabase_migration_v11_12_2_self_proofs.sql "re-up after down"
echo "RESULT: $PASSES passed, $FAILS failed"; [ $FAILS -eq 0 ]
