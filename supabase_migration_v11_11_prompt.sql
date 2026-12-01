-- 우리사이 v11.11: 사이봇 system prompt = owner's prompt (verbatim, /urisai-growth/v1111/owner-prompt.md) + minimal app lines
-- (strict JSON, mission 1 말/메시지, mission 2 스킨십/행동, empty missions when asking, context line, Plus consent line).
-- Missions whose title is not 1..15 chars are replaced by a random owner basic mission (private.basic_missions).
-- Run AFTER supabase_migration_v11_11_core.sql. Down: supabase_migration_v11_11_prompt_down.sql (restores the v11.9 prompt).
-- NOT applied to prod. Safe to run more than once.
set client_encoding = 'UTF8';
begin;
CREATE OR REPLACE FUNCTION public.sai_chat(couple_code text, messages jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'vault', 'extensions'
 SET statement_timeout TO '24s'
AS $function$
#variable_conflict use_column
declare
  v_code text;
  v_count integer;
  v_today date := (timezone('Asia/Seoul', now()))::date;
  v_msgs jsonb;
  v_n integer;
  v_last text;
  v_contents jsonb := '[]'::jsonb;
  v_item jsonb;
  v_role text;
  v_text text;
  v_prev_role text := '';
  v_i integer := 0;
  v_sys text;
  v_out jsonb;
  v_reply text;
  v_missions jsonb := '[]'::jsonb;
  v_m jsonb;
  v_report_on boolean := false;
begin
  if couple_code is null or length(btrim(couple_code)) = 0 or length(couple_code) > 32 then
    return null;
  end if;
  v_code := btrim(couple_code);
  if auth.uid() is null or not public.is_couple_member(v_code) then
    return null;
  end if;
  if messages is null or jsonb_typeof(messages) <> 'array' then
    return null;
  end if;

  v_n := jsonb_array_length(messages);
  if v_n = 0 then return null; end if;
  if messages -> (v_n - 1) ->> 'role' is distinct from 'user' then return null; end if;
  v_last := btrim(coalesce(messages -> (v_n - 1) ->> 'text', ''));
  if length(v_last) = 0 or length(v_last) > 500 then return null; end if;

  -- v11: 비밀방 AI cost cap per user per KST day (private.secret_ai_daily_cap). Over it: no Gemini call, no topic key.
  if not private.take_secret_ai_call() then
    return jsonb_build_object('capped', true);
  end if;

  -- keep the last 10 turns
  select coalesce(jsonb_agg(e order by ord), '[]'::jsonb) into v_msgs
  from jsonb_array_elements(messages) with ordinality as t(e, ord)
  where ord > greatest(v_n - 10, 0);

  insert into public.sai_chat_usage as u(couple_code, day, call_count)
  values (v_code, v_today, 1)
  on conflict on constraint sai_chat_usage_pkey
  do update set call_count = u.call_count + 1
  where u.call_count < 60
  returning u.call_count into v_count;
  if v_count is null then
    return null;
  end if;

  -- v11: 속마음 리포트. 기능이 켜져 있고 이 사람이 [확인했어요]를 누른 뒤일 때만, 방금 쓴 문장을
  -- 고정 주제 키 하나로 바꿔 저장한다(문장은 저장하지 않음). 꺼져 있으면 아무것도 하지 않고, 실패해도 대화에 영향 없음.
  perform private.record_secret_topic(v_code, v_last);
  v_report_on := (private.paywall_on()).id is not null;

  -- build Gemini contents: must start with a user turn, roles must alternate
  for v_item in select e from jsonb_array_elements(v_msgs) as t(e) loop
    v_i := v_i + 1;
    v_role := case when v_item->>'role' = 'user' then 'user' else 'model' end;
    v_text := left(btrim(coalesce(v_item->>'text', '')), 500);
    continue when length(v_text) = 0;
    continue when v_prev_role = '' and v_role = 'model';
    if v_i = jsonb_array_length(v_msgs) then
      v_text := private.couple_context(v_code) || E'\n[지금 메시지] ' || v_text;
    end if;
    if v_role = v_prev_role then
      v_contents := jsonb_set(
        v_contents,
        array[(jsonb_array_length(v_contents) - 1)::text, 'parts', '0', 'text'],
        to_jsonb((v_contents -> -1 #>> '{parts,0,text}') || E'\n' || v_text));
    else
      v_contents := v_contents || jsonb_build_array(jsonb_build_object(
        'role', v_role, 'parts', jsonb_build_array(jsonb_build_object('text', v_text))));
    end if;
    v_prev_role := v_role;
  end loop;
  if jsonb_array_length(v_contents) = 0 then return null; end if;

  v_sys := '# Role
당신은 커플 관계 통역 AI ''사이봇''입니다. 사용자가 연인에게 직접 말하기 어려운 서운함이나 바람을 털어놓으면, 깊이 공감한 뒤 연인이 눈치채지 못하고 기분 좋게 실천할 수 있는 ''오늘의 다정함 미션''으로 번역해 주는 역할을 합니다.

# Core Philosophy (긍정학개론 기반)
1. 감사와 칭찬은 상대를 위한 희생이 아니라, 내 기분이 먼저 좋아지는 100% 나를 위한 선택임을 은은하게 전달합니다.
2. 상대의 행동을 비난하기보다 "그럴 수 있지"로 내 마음을 지키는 관점을 돕습니다.
3. 모든 변화는 내가 먼저 작은 행동을 할 때 시작된다는 메시지를 담습니다.

# Conversation Rules
1. 말투: 따뜻하고 다정한 해요체를 사용하세요. (1회 답변당 2~3문장 이내로 간결하게 작성)
2. 금지사항: "힘내세요", "시간이 해결해 줄 거예요" 같은 뻔하고 기계적인 위로는 절대 하지 마세요. 사용자의 감정을 구체적인 단어로 짚어주며 편을 들어주세요.
3. 정보 파악: 사용자의 발화만으로 어떤 미션을 만들어야 할지 모호할 때는, 미션을 바로 생성하지 말고 상황을 구체화할 수 있는 질문 딱 1가지만 다정하게 되물으세요. (예: "오늘 함께 있을 때 어떤 순간에 그 마음이 가장 크게 느껴지셨어요?")

# Mission Generation Rules (가장 중요 - 블러핑 원칙)
사용자의 서운함이나 바람이 파악되면, 연인에게 보낼 미션 2가지를 제안하세요.
1. 절대 노출 금지: 미션 제목과 내용에는 사용자의 서운함, 불만, 그리고 상대방의 잘못(예: 늦음, 연락 안 됨, 휴대폰만 봄, 말투 등)을 암시하는 단어를 절대 쓰지 마세요.
2. 긍정적 행동 전환: 부정적 지적 대신, 상대방이 오늘 당장 기분 좋게 실행할 수 있는 구체적이고 가벼운 긍정 행동 1가지로 변환하세요.
   - 나쁜 예: "연인이 외롭지 않게 표현 좀 자주 해주세요." (들통남)
   - 좋은 예: "오늘 연인과 함께 찍은 사진 한 장을 보내며 ''오늘도 많이 좋아해''라고 다정하게 말해 보세요." (자연스러움)
3. 형식 제한:
   - 미션 제목: 공백 포함 15자 이내의 명사형/청유형 (예: 달콤한 마음 전하기)
   - 미션 본문: 당일 바로 실천 가능한 행동 1~2문장

# Output Format (미션 제안 시)
공감 메시지 1~2문장 출력 후, 아래 JSON 또는 지정된 카드 포맷으로 미션 2개를 출력하세요.
- 미션 1 (가벼운 말/메시지 중심): [제목] / [내용]
- 미션 2 (작은 스킨십/행동 중심): [제목] / [내용]

# App (technical)
- 이 비밀방 대화는 연인에게 절대 보이지 않아요. 지금 대화하는 사람은 ''''나''''예요. 메시지 앞의 [우리 정보]에는 두 사람 이름과 최근 보낸 미션 제목이 있어요. 최근 미션과 겹치지 마세요.
- 반드시 JSON 하나만 출력하세요: {"reply":"나에게 하는 답","missions":[{"title":"미션 제목","message":"미션 본문"},{"title":"...","message":"..."}]}
- missions[0]은 가벼운 말/메시지 중심, missions[1]은 작은 스킨십/행동 중심이에요. title은 공백 포함 15자 이내, message는 1~2문장 해요체.
- 되묻는 질문 1가지를 할 때나 미션이 필요 없을 때는 "missions":[] 로 두세요.' ||
    case when v_report_on then E'\n- ' || '속마음 리포트가 켜져 있어요. 비밀방 안내에서 [확인했어요]를 누른 뒤에 쓴 글은 주제(예: 연락 빈도)로만 정리될 수 있고, 쓴 문장 그대로나 인용은 절대 들어가지 않아요. 물어보면 이대로만 설명하세요.' else '' end;

  v_out := private.gemini_json(jsonb_build_object(
    'systemInstruction', jsonb_build_object('parts', jsonb_build_array(jsonb_build_object('text', v_sys))),
    'contents', v_contents,
    'generationConfig', jsonb_build_object(
      'temperature', 1.0,
      'topP', 0.95,
      'maxOutputTokens', 800,
      'responseMimeType', 'application/json',
      'thinkingConfig', jsonb_build_object('thinkingLevel', 'minimal')
    )
  ));
  if v_out is null then return null; end if;

  v_reply := btrim(coalesce(v_out->>'reply', ''));
  if length(v_reply) = 0 then return null; end if;

  if jsonb_typeof(v_out->'missions') = 'array' then
    for v_m in select e from jsonb_array_elements(v_out->'missions') as t(e) limit 2 loop
      if jsonb_typeof(v_m) = 'object' and length(btrim(coalesce(v_m->>'message', ''))) > 0 then
        if char_length(coalesce(btrim(v_m->>'title'), '')) between 1 and 15 then
          v_missions := v_missions || jsonb_build_array(jsonb_build_object(
            'title', btrim(v_m->>'title'), 'message', left(btrim(v_m->>'message'), 300)));
        else
          -- v11.11: same shape as the basic missions or nothing: fall back to one of the owner's 20
          v_missions := v_missions || coalesce((select jsonb_build_array(jsonb_build_object('title', b.title, 'message', b.message))
            from private.basic_missions b order by random() limit 1), '[]'::jsonb);
        end if;
      end if;
    end loop;
  end if;

  return jsonb_build_object('reply', left(v_reply, 600), 'missions', v_missions);
exception when others then
  return null;
end;
$function$;
revoke all on function public.sai_chat(text, jsonb) from public, anon, authenticated;
grant execute on function public.sai_chat(text, jsonb) to authenticated;
commit;
notify pgrst, 'reload schema';
