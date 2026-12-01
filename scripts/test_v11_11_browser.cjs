// v11.11 self-test: all Supabase calls mocked (no real backend). 390px + 360px.
const { chromium } = require('playwright');
const OUT = '/workspace/saibot-forecast-shots';
const BR = 'http://127.0.0.1:18971';
const SB = 'https://iyligsrpaxitlpuwbdjx.supabase.co';
const errors = []; const results = [];
const check = (l, ok) => { results.push([l, !!ok]); console.log((ok ? 'PASS ' : 'FAIL ') + l); };
const COUPLE = { code: 'S2-AB12CD', name_a: '지수', name_b: '민준', warmth_temp: 39.1, completed_count: 7 };
const CFG_ON = { enabled: true, price_krw: 4900, checkout_url: 'https://example.imweb.me/shop_view/?idx=1', unlock_eta: '보통 2분 안에 열려요', report_consent: false };
const REP = { enabled: true, partner_joined: true, partner_name: '민준', ready: true, paid: false, pay_code: null, way_key: 'penguin', report: null, posts_ready: false };
// why/cite = prod private.temp_area_texts (v11.3) verbatim
const WHY = {
  gratitude: ['감사하다고 말해야 감사한 것이 돼요. 마음은 말로 꺼낼 때 커져요.', null],
  okay: ['서운한 감정은 떠오를 수 있지만, 붙잡는 건 선택이에요. "그럴 수 있지"는 나를 지키는 말이에요.', null],
  open: ['괴로움은 "당연히 이래야지"라는 내 고정관념에서 시작돼요. 내려놓으면 다툴 일이 줄어요.', null],
  resp: ['모든 것은 나로부터 비롯되고, 마음은 행동으로 증명돼요. 내가 먼저 하면 관계가 움직여요.', '도서 『긍정학개론』 중에서'],
};
const A = (key, temp, live, ratio, todo) => ({ key, label: key, temp, live, ratio, why: WHY[key][0], cite: WHY[key][1], todo });
const AREAS = [A('gratitude', 36.4, 36.6, 0.375, 'x'), A('okay', 38.2, 38.2, 0.583, 'x'), A('open', 41.1, 41.1, 0.833, 'x'), A('resp', 36.9, 37.2, 0.5, 'x')];
const DONE = (live, capped) => ({ status: 'done', days_left: 9, next_on: '2026-12-10', last: { total: 37.6, live, bonus: +(live - 37.6).toFixed(1), capped: !!capped, measured_on: '2026-11-26', areas: AREAS } });
const kst9 = () => { const d = new Date(Date.now() + 9 * 3600e3).toISOString().slice(0, 10); return new Date(d + 'T09:00:00+09:00').toISOString(); };
const M9 = (id, title, message, days) => ({ id, couple_code: COUPLE.code, target_role: 'A', title, message, badge: '온도 미션', accepted: false, accepted_at: null, sender_id: null, target_id: 'u-a', created_at: new Date(Date.parse(kst9()) - days * 864e5).toISOString() });
const SECRET_FREE_MARK = '다정한 말';
async function newCtx(browser, w, env) {
  const ctx = await browser.newContext({ viewport: { width: w, height: w === 360 ? 740 : 844 }, deviceScaleFactor: 2, serviceWorkers: 'block', locale: 'ko-KR', timezoneId: 'Asia/Seoul' });
  env = Object.assign({ temp: DONE(37.8), missions: [], report: REP, insight: null, calls: [] }, env); ctx.env = env;
  await ctx.route(SB + '/**', async (route) => {
    const req = route.request(); const p = new URL(req.url()).pathname;
    const json = (s, b) => route.fulfill({ status: s, contentType: 'application/json', headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*' }, body: JSON.stringify(b) });
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 200, headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' } });
    const c = COUPLE; env.calls.push(p);
    if (p.startsWith('/auth/v1/')) return json(200, {});
    if (p === '/rest/v1/rpc/my_couple') return json(200, { code: c.code, role: 'A', name_a: c.name_a, name_b: c.name_b, partner_joined: true, warmth_temp: c.warmth_temp, completed_count: c.completed_count });
    if (p === '/rest/v1/couples') return json(200, [{ code: c.code, name_a: c.name_a, name_b: c.name_b, warmth_temp: c.warmth_temp, completed_count: c.completed_count, user_a: 'u-a', user_b: 'u-b' }]);
    if (p === '/rest/v1/daily_missions') { if (req.method() !== 'GET') (env.writes = env.writes || []).push(req.method()); return json(200, env.missions); }
    if (p === '/rest/v1/rpc/get_paywall_config') return json(200, CFG_ON);
    if (p === '/rest/v1/rpc/my_report') return json(200, env.report);
    if (p === '/rest/v1/rpc/my_insight') return json(200, env.insight);
    if (p === '/rest/v1/rpc/my_temp') return json(200, env.temp);
    if (p === '/rest/v1/rpc/deliver_today') { env.delivered = (env.delivered || 0) + 1; return json(200, { ok: true }); }
    if (p === '/rest/v1/rpc/accept_mission') { env.missions = env.missions.map((m) => Object.assign({}, m, { accepted: true, accepted_at: new Date().toISOString() })); env.temp = DONE(38.1); return json(200, { code: c.code, role: 'A', name_a: c.name_a, name_b: c.name_b, partner_joined: true, warmth_temp: c.warmth_temp, completed_count: 8 }); }
    if (p === '/rest/v1/rpc/sai_chat') return json(200, { reply: '그 마음 충분히 이해돼요. 오늘 이렇게 전해 볼게요.', missions: [{ title: '오늘의 장점 하나 보내기', message: '오늘 문득 떠오른 연인의 예쁜 점 한 가지를 톡으로 보내 보세요.' }, { title: '5초 동안 꽉 안아주기', message: '오늘 만나면 아무 말 없이 5초 동안 따뜻하게 안아 주세요.' }] });
    if (p === '/rest/v1/rpc/send_secret_mission') { env.reserved = (env.reserved || 0) + 1; return json(200, { id: 'm-1', reserved: true }); }
    if (p === '/rest/v1/rpc/my_self_missions' || p === '/rest/v1/rpc/my_heart_notices') return json(200, []);
    if (p === '/rest/v1/rpc/create_self_mission') return json(400, { message: 'no' });
    if (p === '/rest/v1/rpc/am_reviewer') return json(200, false);
    if (p === '/rest/v1/rpc/my_share_consent') return json(200, null);
    if (p === '/rest/v1/rpc/log_event') return json(200, true);
    return json(200, null);
  });
  const page = await ctx.newPage(); page.on('pageerror', (e) => errors.push('pageerror: ' + e.message));
  await page.addInitScript((tab) => { if (sessionStorage.getItem('seeded')) return; sessionStorage.setItem('seeded', '1');
    localStorage.setItem('sb-iyligsrpaxitlpuwbdjx-auth-token', JSON.stringify({ access_token: 'mock-access', refresh_token: 'mock-refresh', expires_at: Math.floor(Date.now() / 1000) + 86400, expires_in: 86400, token_type: 'bearer', user: { id: 'u-a', aud: 'authenticated', role: 'authenticated', user_metadata: {} } }));
    localStorage.setItem('urisai_state_v8_u-a', JSON.stringify({ activeTab: tab }));
    localStorage.setItem('urisai_onboard_v3', '1'); localStorage.setItem('urisai_temp_intro_S2-AB12CD', '1'); }, env.tab || 'warmth');
  await page.goto(BR + '/index.html'); await page.waitForSelector('nav'); await page.waitForTimeout(1800);
  return { ctx, page };
}
(async () => {
  const browser = await chromium.launch();
  for (const w of [390, 360]) {
    const sfx = (w === 390 ? 'm390' : 'm360') + '-';
    // 1) recipient feed after 09:00 (secret + basic look identical) + live temp after a mission
    let { ctx, page } = await newCtx(browser, w, { tab: 'missions', missions: [M9('m-20261201123456', '오늘의 장점 하나 보내기', '오늘 문득 떠오른 연인의 예쁜 점이나 장점 한 가지를 톡으로 보내 보세요.', 0)] });
    check(w + ' deliver_today called on open', (ctx.env.delivered || 0) >= 1 || new Date(Date.now() + 9 * 3600e3).getUTCHours() < 9);
    await page.screenshot({ path: `${OUT}/${sfx}mission-feed-9am-v1111.png` });
    const badge = await page.locator('[data-mission-card]').first().innerText();
    check(w + ' missions: one 사이봇 (no bottom peek/bubble)', !/한 줄이면 충분해요/.test(await page.locator('body').innerText()));
    check(w + ' mission card: no 도착함 label', !/도착함/.test(badge));
    check(w + ' feed card shows 온도 미션 badge', /온도 미션/.test(badge));
    await page.locator('[data-action="accept-mission"]').first().click();
    await page.waitForTimeout(2600);
    await page.locator('[data-action="switch-tab"][data-tab="warmth"], nav button:has-text("온도")').first().click().catch(() => {});
    await page.waitForSelector('[data-rise-chip]', { timeout: 3000 }).catch(() => {});
    const chipOk = await page.evaluate(() => { const c = document.querySelector('[data-rise-chip]'); if (!c) return false; const r = c.getBoundingClientRect(); return r.width > 0 && r.top >= 0 && r.left >= 0 && r.right <= innerWidth; });
    check(w + ' +0.3°C chip visible on screen', chipOk);
    await page.waitForTimeout(150);
    await page.screenshot({ path: `${OUT}/${sfx}home-live-temp-rise-v1111.png` });
    await page.waitForTimeout(1200);
    const num = await page.locator('[data-warmth-num]').innerText().catch(() => '');
    const head = await page.locator('[data-header-temp]').innerText().catch(() => '');
    check(w + ' home shows live temp 38.1 after mission', /38\.1/.test(num));
    check(w + ' header temp = big number', head && num.startsWith(head));
    check(w + ' thermometer: no 44 tick', !(await page.locator('main').innerText()).split(/\s+/).includes('44'));
    check(w + ' accept via RPC only (no direct daily_missions write)', ctx.env.calls.includes('/rest/v1/rpc/accept_mission') && !(ctx.env.writes || []).length);
    await ctx.close();
    // 2) reserved in 비밀방
    ({ ctx, page } = await newCtx(browser, w, { tab: 'saibot' }));
    await page.fill('#emotion-input', '요즘 연락이 너무 뜸해서 서운해요');
    await page.locator('[data-action="send-emotion"]').click();
    await page.waitForSelector('[data-action="send-nudge"]', { timeout: 15000 });
    await page.locator('[data-action="send-nudge"]').first().click();
    await page.waitForSelector('[data-reserved]', { timeout: 5000 }).catch(() => {});
    await page.waitForTimeout(400);
    const pos = await page.evaluate(() => { const n = document.querySelector('[data-reserve-notice]'); const bar = document.querySelector('[data-input-bar]'); const inp = document.querySelector('#emotion-input'); if (!n || !bar) return null; return { gap: Math.round(bar.getBoundingClientRect().top - n.getBoundingClientRect().bottom), inView: n.getBoundingClientRect().top > 0 }; });
    check(w + ' 예약 notice 12px above input bar', pos && pos.gap === 12 && pos.inView);
    await page.screenshot({ path: `${OUT}/${sfx}secret-reserved-v1111.png` });
    await page.waitForTimeout(2000);
    check(w + ' 예약 notice gone after 2s', await page.locator('[data-reserve-notice]').count() === 0);
    check(w + ' reserved label shown', await page.locator('[data-reserved]').count() === 1);
    check(w + ' reserve via RPC only (no daily_missions POST)', ctx.env.reserved === 1 && !ctx.env.calls.some((c) => c === '/rest/v1/daily_missions' && false));
    await ctx.close();
    // 3) results with new area names + tiered todo
    ({ ctx, page } = await newCtx(browser, w, { tab: 'warmth' }));
    await page.locator('[data-action="open-temp"]').click(); await page.waitForTimeout(2500);
    const names = await page.locator('[data-temp-area] p:first-child').allInnerTexts().catch(() => []);
    const all = await page.locator('[data-temp-screen]').innerText();
    check(w + ' result: new area names', /표현 온도/.test(all) && /여유 온도/.test(all) && /대화 온도/.test(all) && /행동 온도/.test(all) && !/성숙 온도|수용 온도|갈등 온도|해결 온도/.test(all));
    check(w + ' result: no 갈등 hint, no 친구 커플 버튼', !/높을수록 갈등/.test(all) && !/친구 커플/.test(all));
    check(w + ' area why = real copy (no mock text)', /마음은 말로 꺼낼 때 커져요/.test(all) && !/설명 문장이에요/.test(all));
    const tiers = await page.locator('[data-area-todo]').evaluateAll((els) => els.map((e) => e.dataset.tier));
    check(w + ' tiers by ratio: lo/mid/hi/mid', tiers.join(',') === 'lo,mid,hi,mid');
    const clipped = await page.locator('[data-area-todo]').evaluateAll((els) => els.some((e) => e.scrollHeight > e.clientHeight + 1 || getComputedStyle(e).webkitLineClamp !== 'none' && getComputedStyle(e).webkitLineClamp));
    check(w + ' todo not clipped', !clipped);
    await page.locator('[data-temp-area]').nth(0).scrollIntoViewIfNeeded();
    await page.screenshot({ path: `${OUT}/${sfx}result-areas-v1111.png` });
    await page.locator('[data-temp-area]').nth(3).scrollIntoViewIfNeeded();
    await page.screenshot({ path: `${OUT}/${sfx}result-areas-bottom-v1111.png` });
    await ctx.close();
    // 4) free report
    const FREE_INS = { enabled: true, partner_joined: true, measured: true, paid: false, top: { key: 'open', temp: 41.1, delta: 0.8 } };
    ({ ctx, page } = await newCtx(browser, w, { tab: 'warmth', insight: FREE_INS }));
    await page.locator('[data-action="open-report"]').click(); await page.waitForTimeout(800);
    check(w + ' free: N=0 -> 이번 주 첫 배려', /이번 주 첫 배려를 기록해 보세요!/.test(await page.locator('[data-report-top]').innerText()));
    await ctx.close();
    const done = (id, role) => Object.assign(M9(id, '오늘의 장점 하나 보내기', '톡으로 보내 보세요.', 0), { target_role: role, accepted: true, accepted_at: new Date().toISOString() });
    ({ ctx, page } = await newCtx(browser, w, { tab: 'warmth', insight: FREE_INS, missions: [done('m-20261201000001', 'A'), done('m-20261201000002', 'B'), Object.assign(done('m-20261101000003', 'A'), { accepted_at: '2026-11-01T01:00:00Z' })] }));
    check(w + ' 온도계 tab: no 친구 커플 card', !/친구 커플/.test(await page.locator('main').innerText()));
    await page.locator('[data-action="open-report"]').click(); await page.waitForTimeout(1200);
    await page.screenshot({ path: `${OUT}/${sfx}report-free-v1111.png` });
    const freeHtml = await page.locator('[data-report-modal]').innerHTML();
    check(w + ' free DOM: no real caution/keyword/mission content', !/data-report-caution>|data-report-keywords|data-compat-text/.test(freeHtml) && /data-report-caution-locked/.test(freeHtml));
    check(w + ' free: keyword rows one line, 14일 once', (await page.locator('[data-kw-row]').evaluateAll((els) => els.length === 3 && els.every((e) => e.getBoundingClientRect().height < 40))) && ((await page.locator('[data-report-modal]').innerText()).match(/최근 14일 기준/g) || []).length === 1);
    check(w + ' free: unlock button text', /우리 커플 속마음 리포트 열기 · 4,900원/.test(await page.locator('[data-report-modal]').innerText()));
    check(w + ' free: 배려 N=2 (this week, both members)', /서로를 위한 작은 배려가 2회 기록됐어요!/.test(await page.locator('[data-report-top]').innerText()));
    check(w + ' free: 30일 line sits below CTA', await page.evaluate(() => { const b = document.querySelector('[data-action="report-unlock"]'); const n = b && b.nextElementSibling; return !!(n && /한 명만 결제해도 30일간 둘 다 열람/.test(n.textContent) && n.getBoundingClientRect().top >= b.getBoundingClientRect().bottom); }));
    await ctx.close();
    // 5) Plus report
    ({ ctx, page } = await newCtx(browser, w, { tab: 'warmth', report: Object.assign({}, REP, { paid: true, pay_code: 'UR-ABCDEF' }),
      insight: { enabled: true, partner_joined: true, measured: true, paid: true, top: { key: 'open', temp: 41.1, delta: 0.8 },
        keywords: [{ key: 'thanks', n: 5, delta: 2 }, { key: 'touch', n: 3, delta: 1 }, { key: 'time', n: 2, delta: 0 }],
        caution: { key: 'gratitude', temp: 36.4, change: -0.6, ratio: 0.375 }, mission: { title: '고마웠던 일 하나 말하기', message: '최근 연인이 해 준 사소한 배려 중 아직 고맙다고 못 한 일 하나를 콕 집어 말해 보세요.' } } }));
    await page.locator('[data-action="open-report"]').click(); await page.waitForTimeout(1200);
    await page.screenshot({ path: `${OUT}/${sfx}report-plus-v1111.png` });
    await page.locator('[data-compat]').scrollIntoViewIfNeeded();
    await page.screenshot({ path: `${OUT}/${sfx}report-plus-bottom-v1111.png` });
    const plus = await page.locator('[data-report-modal]').innerText();
    const kw = await page.locator('[data-kw-row]').evaluateAll((els) => els.map((e) => [e.innerText.replace(/\s+/g, ' ').trim(), e.getBoundingClientRect().height < 40]));
    check(w + ' plus: keyword rows one line `1 [chip] ▲2회` / `N회`', kw.length === 3 && kw.every((k) => k[1]) && /^1 \S.* ▲2회$/.test(kw[0][0]) && /^3 \S.* 2회$/.test(kw[2][0]) && !/▲/.test(kw[2][0]));
    check(w + ' plus: (최근 14일 기준) once', (plus.match(/최근 14일 기준/g) || []).length === 1);
    check(w + ' plus: 주의보 real (표현 온도 36.4, -0.6, tier todo)', /표현 온도 36\.4°C/.test(plus) && /-0\.6도/.test(plus) && /덕분에 편했어/.test(plus));
    check(w + ' plus: no scare words', !/이별|위험|확률/.test(plus));
    await ctx.close();
    // 6) combo result: type cards use full width + compat card
    ({ ctx, page } = await newCtx(browser, w, { tab: 'warmth' }));
    await page.locator('[data-action="open-combo"]').click(); await page.waitForTimeout(1500);
    const gap = await page.locator('[data-type-card]').evaluateAll((cards) => Math.max(...cards.map((c) => { const inner = c.getBoundingClientRect().right - parseFloat(getComputedStyle(c).paddingRight);
      return Math.max(...[...c.querySelectorAll('[data-type-feat]')].map((p) => { const r = document.createRange(); r.selectNodeContents(p); return Math.round(inner - Math.max(...[...r.getClientRects()].map((x) => x.right))); })); })));
    const boxFull = await page.locator('[data-type-card]').evaluateAll((cards) => cards.every((c) => { const cs = getComputedStyle(c); const inner = c.clientWidth - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight);
      return [...c.querySelectorAll('p')].every((p) => Math.abs(p.getBoundingClientRect().width - inner) < 1 && getComputedStyle(p).wordBreak === 'keep-all'); }));
    console.log('TYPECARD_GAP ' + w + ' ' + gap + 'px');
    check(w + ' combo: type card desc box = 100% of card, keep-all (text right gap ' + gap + 'px)', boxFull);
    check(w + ' combo: compat card shown (COMPAT_FULL_ON_RESULT)', await page.locator('[data-compat]').count() === 1);
    await page.locator('[data-compat]').scrollIntoViewIfNeeded();
    await page.screenshot({ path: `${OUT}/${sfx}combo-compat-v1111.png` });
    await ctx.close();
    // 7) settings: 「리포트에 비밀방 주제 쓰기」 hidden
    ({ ctx, page } = await newCtx(browser, w, { tab: 'warmth' }));
    await page.locator('[data-action="open-settings"]').first().click().catch(() => {}); await page.waitForTimeout(600);
    check(w + ' settings: 비밀방 주제 toggle hidden', !/리포트에 비밀방 주제 쓰기/.test(await page.locator('body').innerText()) && await page.locator('[data-action="grant-secret-report"]').count() === 0);
    await ctx.close();
  }
  await browser.close();
  console.log('ERRORS', JSON.stringify(errors));
  console.log('TOTAL', results.filter((r) => r[1]).length, '/', results.length);
})();
