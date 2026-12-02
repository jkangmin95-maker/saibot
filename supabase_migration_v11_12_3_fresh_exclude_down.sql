-- Rollback for supabase_migration_v11_12_3_fresh_exclude.sql: restores the v11 paywall log_event
-- (funnel events are recorded for every caller again). Safe to run more than once.
set client_encoding = 'UTF8';
begin;
create or replace function public.log_event(p_event text)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare c public.couples; v_n integer;
begin
  if p_event is null or p_event not in ('combo_view', 'combo_share_request', 'combo_shared',
      'quiz_start', 'quiz_finish', 'challenge_sent', 'quiz_kakao_start',
      'report_teaser_view', 'report_teaser_click', 'paywall_view', 'paywall_click', 'paywall_checkout_open',
      'pay_code_copy', 'report_view') then
    return false;
  end if;
  c := private.my_couple_row();
  if c.code is not null then
    select count(*) into v_n from private.funnel_events
      where couple_code = c.code and event = p_event and created_at > now() - interval '1 day';
    if v_n >= 200 then return false; end if;
  end if;
  begin
    perform private.bump_usage('event', 20000);
  exception when others then
    return false;
  end;
  insert into private.funnel_events(event, couple_code) values (p_event, c.code);
  return true;
end
$function$;
revoke all on function public.log_event(text) from public, anon, authenticated;
grant execute on function public.log_event(text) to anon, authenticated;
commit;
notify pgrst, 'reload schema';
