#!/bin/bash
# Throwaway local Postgres check for v11.11 (09:00 delivery, live temp, ratio, my_insight, prompt). Never point it at Supabase.
# PGHOST=localhost PGPORT=55432 PGUSER=postgres bash scripts/run_local_sql_tests_v11_11.sh
set -u
cd "$(dirname "$0")/.."
export PGHOST=${PGHOST:-localhost} PGPORT=${PGPORT:-55432} PGUSER=${PGUSER:-postgres}
DB=${DB:-urisai_v1111_test}
P="psql -q -X"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
$P -d postgres -c "drop database if exists $DB" -c "create database $DB" >/dev/null
$P -d $DB -v ON_ERROR_STOP=1 -f scripts/local_supabase_stub.sql >/dev/null 2>&1 || { echo "stub failed"; exit 1; }
for f in supabase_schema.sql supabase_migration_v8_kakao.sql supabase_migration_v9_chat.sql supabase_migration_v9_1_review.sql supabase_migration_v10_share_quiz.sql supabase_migration_v10_4_gratitude.sql supabase_migration_v10_5_book_clicks.sql supabase_migration_v11_paywall.sql supabase_migration_v11_2_book_click_paywall.sql supabase_migration_v11_3_temp.sql supabase_migration_v11_5_heart.sql supabase_migration_v11_9_temp_scale.sql supabase_migration_v11_9_review.sql supabase_migration_v11_9_prompt_encoding.sql supabase_migration_v11_9_1_review_link.sql; do
  sed -E 's/^create extension if not exists http with schema extensions;//' $f | $P -d $DB -v ON_ERROR_STOP=1 -f - >/dev/null 2>&1 || { echo "FAILED $f"; exit 1; }
done
FAILS=0; PASSES=0
a() { $P -d $DB -v ON_ERROR_STOP=1 -f "$1" >/dev/null 2>$TMP/err && { echo "  PASS $2"; PASSES=$((PASSES + 1)); } || { echo "  FAIL $2"; cat $TMP/err; FAILS=$((FAILS + 1)); }; }
x() { $P -d $DB -v ON_ERROR_STOP=1 -c "$1" >/dev/null 2>$TMP/err && { echo "  FAIL $2 (no error)"; FAILS=$((FAILS + 1)); } || { grep -q "$3" $TMP/err && { echo "  PASS $2"; PASSES=$((PASSES + 1)); } || { echo "  FAIL $2"; cat $TMP/err; FAILS=$((FAILS + 1)); }; }; }
c() { if [ "$2" = "$3" ]; then echo "  PASS $1"; PASSES=$((PASSES + 1)); else echo "  FAIL $1 (got $2, want $3)"; FAILS=$((FAILS + 1)); fi; }
q() { $P -d $DB -tAc "$1" 2>&1 | tail -1; }
as() { echo "select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated')::text, false); set role authenticated;"; }
A=0c000000-0000-0000-0000-00000000000a; B=0c000000-0000-0000-0000-00000000000b; X=0c000000-0000-0000-0000-00000000000c; Y=0c000000-0000-0000-0000-00000000000d
$P -d $DB -v ON_ERROR_STOP=1 >/dev/null <<SQL || { echo "seed failed"; exit 1; }
insert into auth.users(id) values ('$A'), ('$B'), ('$X'), ('$Y');
insert into public.couples(code, user_a, user_b, name_a, name_b, created_at) values ('S2-AAAAAA', '$A', '$B', 'a', 'b', now() - interval '60 days'),
  ('S2-XXXXXX', '$X', '$Y', 'x', 'y', now() - interval '60 days');
insert into public.sai_chat_usage(couple_code, day, call_count) values ('S2-AAAAAA', (now() at time zone 'Asia/Seoul')::date, 1);
SQL
# KST clock helper: pretend "now" is a given KST day/time by shifting rows instead of the clock -> we use days in the past
TODAY=$(q "select (now() at time zone 'Asia/Seoul')::date")
BEFORE9=$(q "select now() < ((now() at time zone 'Asia/Seoul')::date + time '09:00') at time zone 'Asia/Seoul'")

a supabase_migration_v11_11_core.sql "core up"; a supabase_migration_v11_11_core.sql "core up again (idempotent)"
a supabase_migration_v11_11_prompt.sql "prompt up"; a supabase_migration_v11_11_prompt.sql "prompt up again"
c "20 owner basic missions, titles <= 15" "$(q "select count(*)||'/'||max(char_length(title)) from private.basic_missions")" "20/15"
c "new tables not readable by authenticated" "$($P -d $DB -tAc "$(as $A) select count(*) from private.mission_reservations;" 2>&1 | grep -c 'permission denied')" "1"
c "deliver_slot / temp_bonus not executable by authenticated" "$(q "select has_function_privilege('authenticated','private.deliver_slot(uuid,date)','EXECUTE')::text||has_function_privilege('anon','public.deliver_today()','EXECUTE')::text||has_function_privilege('authenticated','public.deliver_today()','EXECUTE')::text")" "falsefalsetrue"

# 1) reserve: nothing in daily_missions
c "send_secret_mission = reserve" "$(q "$(as $A) select public.send_secret_mission('m-1764000000001', '달콤한 마음 전하기', '온도 미션', '오늘 하루 고마웠던 점 하나를 톡으로 보내 보세요.')->>'reserved';")" "true"
q "$(as $A) select public.send_secret_mission('m-1764000000002', '아주아주아주아주긴제목입니다열여섯자', '', '두 번째 예약이에요.');" >/dev/null
c "reserve is idempotent per client id" "$(q "$(as $A) select public.send_secret_mission('m-1764000000001', 't', '', 'm')->>'id';")" "m-1764000000001"
c "no daily_missions row after reserve" "$(q "select count(*) from public.daily_missions")" "0"
c "long title clamped to 15" "$(q "select max(char_length(title)) from private.mission_reservations")" "15"
c "sender sees 2 reserved" "$(q "$(as $A) select string_agg(status, ',') from jsonb_to_recordset(public.my_reservations()) as r(status text);")" "reserved,reserved"
c "target sees no reservations" "$(q "$(as $B) select jsonb_array_length(public.my_reservations());")" "0"
c "self mission still created after reserve" "$(q "$(as $A) select (public.create_self_mission()->>'id') is not null;")" "t"

# 2) delivery: reservations made before the slot (move them to yesterday); slots for past days via deliver_slot as owner
$P -d $DB -c "update private.mission_reservations set created_at = created_at - interval '3 days'" >/dev/null
D1=$(q "select ('$TODAY'::date - 2)"); D2=$(q "select ('$TODAY'::date - 1)")
M1=$(q "select private.deliver_slot('$B', '$D1')")
c "B day1 = oldest reservation (FIFO)" "$(q "select kind||':'||title from private.daily_slots s join public.daily_missions d on d.id = s.mission_id where s.target_id='$B' and s.day='$D1'")" "secret:달콤한 마음 전하기"
c "deliver_slot idempotent (same id)" "$(q "select private.deliver_slot('$B', '$D1')")" "$M1"
c "one mission per recipient per day" "$(q "select count(*) from public.daily_missions where target_id='$B'")" "1"
q "select private.deliver_slot('$B', '$D2')" >/dev/null; q "select private.deliver_slot('$A', '$D1')" >/dev/null; q "select private.deliver_slot('$A', '$D2')" >/dev/null
c "B day2 = 2nd reservation; A gets basics" "$(q "select string_agg(s.kind, ',' order by s.target_id, s.day) from private.daily_slots s where s.couple_code='S2-AAAAAA'")" "basic,basic,secret,secret"
c "reservations marked delivered" "$(q "$(as $A) select string_agg(status, ',') from jsonb_to_recordset(public.my_reservations()) as r(status text);")" "delivered,delivered"
c "anonymity: secret and basic rows same badge, sender_id null, 09:00 KST, same id shape" "$(q "select count(*) from public.daily_missions where badge='온도 미션' and sender_id is null and to_char(created_at at time zone 'Asia/Seoul','HH24:MI')='09:00' and id ~ '^m-[0-9]{14}\$'")" "4"
c "anonymity: B reading daily_missions via API sees no sender" "$(q "$(as $B) select count(*) from public.daily_missions where sender_id is not null;")" "0"
c "anonymity: B cannot read mission_sources" "$($P -d $DB -tAc "$(as $B) select count(*) from private.mission_sources;" 2>&1 | grep -c 'permission denied')" "1"
c "a reservation made after the slot waits for the next day" "$(q "$(as $A) select public.send_secret_mission('m-1764000000003', '새 예약', '', '본문이에요.')->>'reserved';")" "true"
if [ "$BEFORE9" = "t" ]; then
  c "deliver_today before 09:00 KST = no-op" "$(q "$(as $B) select public.deliver_today()->>'ok';")" "false"
else
  c "deliver_today after 09:00: basic (new reservation not eligible)" "$(q "$(as $B) select public.deliver_today()->>'ok';")|$(q "select kind from private.daily_slots where target_id='$B' and day='$TODAY'")" "true|basic"
  c "deliver_today again = same slot" "$(q "$(as $B) select public.deliver_today()->>'ok';")|$(q "select count(*) from private.daily_slots where target_id='$B' and day='$TODAY'")" "true|1"
fi
# rotation: 20 basics without repeats for Y
for i in $(seq 1 25); do q "select private.deliver_slot('$Y', '$TODAY'::date - 30 + $i)" >/dev/null; done
c "rotation: first 20 basic slots use 20 distinct missions" "$(q "select count(distinct basic_idx) from (select basic_idx from private.daily_slots where target_id='$Y' order by day limit 20) s")" "20"
c "rotation: next cycle starts with no repeat inside it" "$(q "select count(distinct basic_idx) from (select basic_idx from private.daily_slots where target_id='$Y' order by day offset 20) s")" "5"
q "select private.deliver_all_today()" >/dev/null
c "deliver_all_today again = 0 new slots (idempotent)" "$(q "select private.deliver_all_today()")" "0"

# 3) heart notice still reaches the secret sender (A) when B completes
$P -d $DB -c "update public.daily_missions set accepted = true, accepted_at = now() where id = '$M1'" >/dev/null
c "heart notice to secret sender A" "$(q "$(as $A) select jsonb_array_length(public.my_heart_notices());")" "1"
c "no heart notice for a basic mission" "$(q "$(as $B) select jsonb_array_length(public.my_heart_notices());")" "0"

# 4) live temp vs measurement (X/Y couple)
$P -d $DB -c "delete from public.daily_missions where couple_code='S2-XXXXXX'; delete from private.daily_slots where couple_code='S2-XXXXXX'" >/dev/null
q "$(as $X) select public.submit_temp(array[1,1,1,1,1,1,1,1,1,1]::smallint[]);" >/dev/null
q "$(as $Y) select public.submit_temp(array[1,1,1,1,1,1,1,1,1,1]::smallint[]);" >/dev/null
c "first measurement all-middle = 36.5, live = 36.5" "$(q "$(as $X) select (public.my_temp()->'last'->>'total')||'/'||(public.my_temp()->'last'->>'live');")" "36.5/36.5"
c "area ratio 0.5 (answers only)" "$(q "$(as $X) select public.my_temp()->'last'->'areas'->0->>'ratio';")" "0.500"
$P -d $DB -c "update private.temp_measurements set measured_at = now() - interval '15 days' where couple_code='S2-XXXXXX'" >/dev/null
q "select private.deliver_slot('$X', '$TODAY'::date - 2)" >/dev/null; q "select private.deliver_slot('$Y', '$TODAY'::date - 1)" >/dev/null
$P -d $DB -c "update public.daily_missions set accepted = true, accepted_at = now() - interval '1 hour' where couple_code='S2-XXXXXX'" >/dev/null
$P -d $DB -c "insert into private.gratitude_sends(couple_code, sender_role, sent_on) values ('S2-XXXXXX', 'A', ('$TODAY'::date - 1))" >/dev/null 2>&1
$P -d $DB -c "insert into private.gratitude_senders(couple_code, sender_role, sent_on, user_id) values ('S2-XXXXXX', 'A', ('$TODAY'::date - 1), '$X') on conflict do nothing" >/dev/null
c "live = 36.5 + 2 missions (0.6) + 1 gratitude day (0.2) = 37.3" "$(q "$(as $X) select public.my_temp()->'last'->>'live';")" "37.3"
c "live areas: 표현 +0.2, 행동 +0.6" "$(q "$(as $X) select (public.my_temp()->'last'->'areas'->0->>'live')||'/'||(public.my_temp()->'last'->'areas'->3->>'live');")" "36.7/37.1"
q "$(as $X) select public.submit_temp(array[1,1,1,1,1,1,1,1,1,1]::smallint[]);" >/dev/null
q "$(as $Y) select public.submit_temp(array[1,1,1,1,1,1,1,1,1,1]::smallint[]);" >/dev/null
c "next measurement (same answers) = home live before it (37.3); live resets" "$(q "$(as $X) select (public.my_temp()->'last'->>'total')||'/'||(public.my_temp()->'last'->>'live');")" "37.3/37.3"
c "mission cap: live bonus never above +1.5 missions" "$(q "select (private.temp_bonus('S2-XXXXXX', '$X', '$Y', now() - interval '400 days', now() - interval '400 days'))[2] <= 1.5")" "t"

# 4b) security: A alone cannot raise the temperature through missions
LIVE0=$(q "$(as $X) select public.my_temp()->'last'->>'live';")
x "$(as $X) insert into public.daily_missions(id, couple_code, target_role, title, message, accepted, accepted_at) values ('m-99999999999', 'S2-XXXXXX', 'B', 't', 'm', true, now())" "A cannot INSERT a done mission for partner" "permission denied"
x "$(as $X) update public.daily_missions set created_at = now() where couple_code = 'S2-XXXXXX'" "A cannot UPDATE created_at/accepted" "permission denied"
x "$(as $X) delete from public.daily_missions where couple_code = 'S2-XXXXXX'" "A cannot DELETE missions" "permission denied"
YM=$(q "select private.deliver_slot('$Y', '$TODAY'::date)")
x "$(as $X) select public.accept_mission('$YM')" "A cannot accept the partner's mission" "not_your_mission"
c "A alone: live temp unchanged" "$(q "$(as $X) select public.my_temp()->'last'->>'live';")" "$LIVE0"
c "A still reads couple missions (SELECT kept)" "$(q "$(as $X) select (count(*) > 0)::text from public.daily_missions;")" "true"
c "target accepts own mission via RPC" "$(q "$(as $Y) select (public.accept_mission('$YM')->>'code') is not null;")" "t"
c "reserved message clamped to 300" "$(q "$(as $A) select public.send_secret_mission('m-1764000000009', '긴 본문', '', repeat('가', 550))->>'reserved';")|$(q "select char_length(message) from private.mission_reservations where client_id = 'm-1764000000009'")" "true|300"
c "sai_chat no longer records 비밀방 topics" "$(q "select (pg_get_functiondef('public.sai_chat'::regproc) like '%perform private.record_secret_topic%')::text||'/'||(pg_get_functiondef('public.sai_chat'::regproc) like '%주제로 정리%')::text")" "false/false"
c "sai_chat search_path ends with pg_temp" "$(q "select array_to_string(proconfig, ',') like '%extensions, pg_temp%' from pg_proc where proname='sai_chat'")" "t"

# 5) my_insight entitlement
$P -d $DB -c "insert into private.paywall_config(id, enabled, price_krw, checkout_url, unlock_eta) values (true, true, 4900, 'https://example.com', 'x') on conflict (id) do update set enabled = true, price_krw = 4900, checkout_url = 'https://example.com', unlock_eta = 'x'" >/dev/null 2>$TMP/pw || cat $TMP/pw
c "free: my_insight has top but no caution/keywords" "$(q "$(as $X) select (public.my_insight() ? 'top')::text||(public.my_insight() ? 'caution')::text||(public.my_insight() ? 'keywords')::text||(public.my_insight()->>'paid');")" "truefalsefalsefalse"
$P -d $DB -c "insert into private.couple_entitlements(couple_code, pay_code, paid_until) values ('S2-XXXXXX', 'UR-ABCDEF', now() + interval '30 days')" >/dev/null
c "Plus: caution + mission + keywords" "$(q "$(as $X) select (public.my_insight()->>'paid')||'/'||(public.my_insight()->'caution' ? 'key')::text||'/'||(public.my_insight()->'mission' ? 'title')::text||'/'||(jsonb_typeof(public.my_insight()->'keywords'));")" "true/true/true/array"
c "my_report (Plus) has no 비밀방 topics" "$(q "$(as $X) select coalesce((public.my_report()->'report') ? 'topics', false)::text||'/'||(public.my_report()->>'posts_ready');")" "false/true"
c "my_report source does not read secret_topic_tags" "$(q "select (pg_get_functiondef('public.my_report'::regproc) like '%secret_topic_tags%')::text")" "false"
$P -d $DB -c "update private.couple_entitlements set paid_until = now() - interval '1 day'" >/dev/null
c "expired Plus: locked again" "$(q "$(as $X) select (public.my_insight() ? 'caution')::text;")" "false"
c "other couple can't read X's insight (own couple only)" "$(q "$(as $A) select coalesce(public.my_insight()->>'measured','null');")" "false"

# 6) down / up
a supabase_migration_v11_11_prompt_down.sql "prompt down"; a supabase_migration_v11_11_prompt_down.sql "prompt down again"
c "prompt down: old prompt back" "$(q "select (pg_get_functiondef('public.sai_chat'::regproc) like '%코칭 앱%')::text")" "true"
a supabase_migration_v11_11_core_down.sql "core down"; a supabase_migration_v11_11_core_down.sql "core down again"
c "core down: tables/functions gone, my_temp has no live" "$(q "select (select count(*) from pg_tables where schemaname='private' and tablename in ('daily_slots','mission_reservations','basic_missions'))||'/'||(select count(*) from pg_proc where proname in ('deliver_today','my_insight','temp_bonus','my_reservations'))||'/'||(pg_get_functiondef('public.my_temp'::regproc) like '%temp_bonus%')::text")" "0/0/false"
c "core down: v8 missions policy + grants back" "$(q "select (select count(*) from pg_policies where tablename='daily_missions' and policyname='missions_member_all')||'/'||has_table_privilege('authenticated','public.daily_missions','INSERT')::text")" "1/true"
x "select set_config('request.jwt.claims', json_build_object('sub', '$A', 'role', 'authenticated')::text, false); select public.deliver_today()" "core down: deliver_today gone" "does not exist"
a supabase_migration_v11_11_core.sql "core up after down"; a supabase_migration_v11_11_prompt.sql "prompt up after down"
[ -n "${KEEP:-}" ] || { $P -d postgres -c "drop database if exists $DB" >/dev/null && echo "dropped $DB"; }
echo "TOTAL PASS = $PASSES  FAIL = $FAILS"
[ $FAILS -eq 0 ]
