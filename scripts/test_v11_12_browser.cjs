// v11.12 self-test: all Supabase calls mocked (no real backend). 390x844 + 360x780.
// Run: NODE_PATH=<dir with playwright> node scripts/test_v11_12_browser.cjs  (serves public/ on BR)
const { chromium } = require('playwright');
const fs = require('fs');
const OUT = '/workspace/saibot-forecast-shots';
const BR = process.env.BR || 'http://127.0.0.1:18972';
const SB = 'https://iyligsrpaxitlpuwbdjx.supabase.co';
const BIG = process.env.BIG_JPG || '/workspace/v1112-selftest/big.jpg';
const PHOTO = process.env.PHOTO_JPG || '/workspace/v1112-selftest/photo.jpg';
const errors = []; const results = [];
const check = (l, ok) => { results.push([l, !!ok]); console.log((ok ? 'PASS ' : 'FAIL ') + l); };
const COUPLE = { code: 'S2-AB12CD', name_a: '지수', name_b: '민준', warmth_temp: 39.1, completed_count: 7 };
const CFG_ON = { enabled: true, price_krw: 4900, checkout_url: 'https://example.imweb.me/shop_view/?idx=1', unlock_eta: '보통 2분 안에 열려요', report_consent: false };
const REP = { enabled: true, partner_joined: true, partner_name: '민준', ready: true, paid: false, pay_code: null, way_key: 'penguin', report: null, posts_ready: false };
const A = (key, temp, live, ratio) => ({ key, label: key, temp, live, ratio, why: 'x', cite: null, todo: 'x' });
const AREAS = [A('gratitude', 36.4, 36.6, 0.375), A('okay', 38.2, 38.2, 0.583), A('open', 41.1, 41.1, 0.833), A('resp', 36.9, 37.2, 0.5)];
const DONE = (live, days) => ({ status: 'done', days_left: days == null ? 4 : days, next_on: '2026-12-05', last: { total: 37.6, live, bonus: +(live - 37.6).toFixed(1), capped: false, measured_on: '2026-11-28', areas: AREAS } });
const kst9 = () => { const d = new Date(Date.now() + 9 * 3600e3).toISOString().slice(0, 10); return new Date(d + 'T09:00:00+09:00').toISOString(); };
const M9 = (id, title, message, extra) => Object.assign({ id, couple_code: COUPLE.code, target_role: 'A', title, message, badge: '온도 미션', accepted: false, accepted_at: null, sender_id: null, target_id: 'u-a', created_at: kst9() }, extra || {});
const TODAY_M = () => M9('m-20261201123456', '5초 동안 꽉 안아주기', '오늘 연인을 만나면 아무 말 없이 5초 동안 따뜻하게 안아 주세요.');
const PIXEL = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==', 'base64');
async function newCtx(browser, w, env) {
  const ctx = await browser.newContext({ viewport: { width: w, height: w === 360 ? 780 : 844 }, deviceScaleFactor: 2, serviceWorkers: 'block', locale: 'ko-KR', timezoneId: 'Asia/Seoul' });
  env = Object.assign({ temp: DONE(37.8), missions: [TODAY_M()], report: REP, insight: null, calls: [], notes: [], proofs: [], joined: true, uploads: [] }, env); ctx.env = env;
  await ctx.route(SB + '/**', async (route) => {
    const req = route.request(); const u = new URL(req.url()); const p = u.pathname;
    const H = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*' };
    const json = (s, b) => route.fulfill({ status: s, contentType: 'application/json', headers: H, body: JSON.stringify(b) });
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 200, headers: Object.assign({ 'access-control-allow-methods': '*' }, H) });
    const c = COUPLE; env.calls.push(p);
    let body = null; try { body = req.postDataJSON(); } catch (_e) {}
    if (p.startsWith('/auth/v1/')) return json(200, {});
    // real Supabase shape: POST /object/sign/<bucket>/<path> -> { signedURL: '/object/sign/<bucket>/<path>?token=...' }; GET that URL -> the image
    if (p.startsWith('/storage/v1/object/sign/') && req.method() === 'POST') { env.signed = (env.signed || []).concat(decodeURIComponent(p.replace('/storage/v1/object/sign/', ''))); const rel = p.replace('/storage/v1', '') + '?token=t'; return json(200, env.signShape === 'full' ? { signedUrl: SB + '/storage/v1' + rel } : { signedURL: rel }); }
    if (p.startsWith('/storage/v1/object/sign/') && req.method() === 'GET') { env.imgGets = (env.imgGets || 0) + 1; if (env.badPhoto) return route.fulfill({ status: 400, headers: H, contentType: 'application/json', body: '{"error":"InvalidJWT"}' }); return route.fulfill({ status: 200, contentType: 'image/jpeg', headers: H, body: fs.readFileSync(PHOTO) }); }
    if (p.startsWith('/storage/v1/object/mission-proofs/') && req.method() === 'POST') { env.uploads.push({ path: decodeURIComponent(p.replace('/storage/v1/object/mission-proofs/', '')), size: (req.postDataBuffer() || Buffer.alloc(0)).length, type: req.headers()['content-type'] }); return json(200, { Key: 'ok' }); }
    if (p.startsWith('/storage/v1/')) return route.fulfill({ status: 200, contentType: 'image/png', headers: H, body: fs.existsSync('/workspace/v1112-selftest/photo.png') ? fs.readFileSync('/workspace/v1112-selftest/photo.png') : PIXEL });
    if (p === '/rest/v1/rpc/my_couple') return json(200, { code: c.code, role: 'A', name_a: c.name_a, name_b: env.joined ? c.name_b : null, partner_joined: env.joined, warmth_temp: c.warmth_temp, completed_count: c.completed_count });
    if (p === '/rest/v1/couples') return json(200, [{ code: c.code, name_a: c.name_a, name_b: env.joined ? c.name_b : null, warmth_temp: c.warmth_temp, completed_count: c.completed_count, user_a: 'u-a', user_b: env.joined ? 'u-b' : null }]);
    if (p === '/rest/v1/daily_missions') return json(200, env.missions);
    if (p === '/rest/v1/rpc/get_paywall_config') return json(200, CFG_ON);
    if (p === '/rest/v1/rpc/my_report') return json(200, env.report);
    if (p === '/rest/v1/rpc/my_insight') return json(200, env.insight);
    if (p === '/rest/v1/rpc/my_temp') return json(200, env.temp);
    if (p === '/rest/v1/rpc/deliver_today') return json(200, { ok: true });
    if (p === '/rest/v1/rpc/accept_mission') { env.missions = env.missions.map((m) => Object.assign({}, m, { accepted: true, accepted_at: new Date().toISOString() })); env.temp = DONE(+(env.temp.last.live + 0.3).toFixed(1)); env.accepted = (env.accepted || 0) + 1; return json(200, { code: c.code, role: 'A', name_a: c.name_a, name_b: c.name_b, partner_joined: true, warmth_temp: c.warmth_temp, completed_count: 8 }); }
    if (p === '/rest/v1/rpc/add_mission_proof') { env.proof = body; return json(200, { ok: true }); }
    if (p === '/rest/v1/rpc/send_note') { env.sentNote = body; env.temp = DONE(+(env.temp.last.live + 0.2).toFixed(1)); return json(200, { sent_today: true, streak: 1, first_today: true, bump: 0.5, warmth_temp: 39.6, completed_count: 7, note_id: 'x', sent: true, new: true }); }
    if (p === '/rest/v1/rpc/my_notes') return json(200, env.notes);
    if (p === '/rest/v1/rpc/mark_note_seen') { env.marked = (env.marked || []).concat(body && body.p_id); return json(200, { ok: true }); }
    if (p === '/rest/v1/rpc/my_partner_proofs') return json(200, env.proofs);
    if (p === '/rest/v1/rpc/sai_chat') return json(200, { reply: '그 마음 충분히 이해돼요. 오늘 이렇게 전해 볼게요.', missions: [{ title: '오늘의 장점 하나 보내기', message: '오늘 문득 떠오른 연인의 예쁜 점 한 가지를 톡으로 보내 보세요.' }, { title: '5초 동안 꽉 안아주기', message: '오늘 만나면 아무 말 없이 5초 동안 따뜻하게 안아 주세요.' }] });
    if (p === '/rest/v1/rpc/send_secret_mission') { env.reserved = (env.reserved || 0) + 1; return json(200, { id: 'm-1', reserved: true }); }
    if (p === '/rest/v1/rpc/my_self_missions') return json(200, env.selfMissions || []);
    if (p === '/rest/v1/rpc/accept_self_mission') { env.selfMissions = (env.selfMissions || []).map((m) => Object.assign({}, m, { accepted: true, accepted_at: new Date().toISOString() })); env.temp = DONE(+(env.temp.last.live + 0.3).toFixed(1)); env.selfAccepted = (env.selfAccepted || 0) + 1; return json(200, { accepted: true, first: true }); }
    if (p === '/rest/v1/rpc/my_heart_notices') return json(200, []);
    if (p === '/rest/v1/rpc/create_self_mission') return json(400, { message: 'no' });
    if (p === '/rest/v1/rpc/am_reviewer') return json(200, false);
    if (p === '/rest/v1/rpc/my_share_consent') return json(200, null);
    if (p === '/rest/v1/rpc/log_event') return json(200, true);
    return json(200, null);
  });
  const page = await ctx.newPage(); page.on('pageerror', (e) => errors.push('pageerror: ' + e.message));
  page.on('dialog', (d) => d.dismiss().catch(() => {}));
  await page.addInitScript((o) => { if (sessionStorage.getItem('seeded')) return; sessionStorage.setItem('seeded', '1');
    localStorage.setItem('sb-iyligsrpaxitlpuwbdjx-auth-token', JSON.stringify({ access_token: 'mock-access', refresh_token: 'mock-refresh', expires_at: Math.floor(Date.now() / 1000) + 86400, expires_in: 86400, token_type: 'bearer', user: { id: 'u-a', aud: 'authenticated', role: 'authenticated', user_metadata: {} } }));
    localStorage.setItem('urisai_state_v8_u-a', JSON.stringify({ activeTab: 'saibot' }));
    localStorage.setItem('urisai_onboard_v3', '1'); if (!o.noIntro) localStorage.setItem('urisai_temp_intro_S2-AB12CD', '1'); }, { noIntro: !!env.noIntro });
  await page.goto(BR + '/index.html'); await page.waitForSelector('nav'); await page.waitForTimeout(1800);
  return { ctx, page };
}
const tab = async (page, t) => { await page.locator(`nav [data-action="switch-tab"][data-tab="${t}"]`).click(); await page.waitForTimeout(700); };
const inView = (page, sel) => page.evaluate((s) => { const e = document.querySelector(s); if (!e) return false; const r = e.getBoundingClientRect(); const nav = document.querySelector('nav').getBoundingClientRect(); return r.top >= 0 && r.bottom <= nav.top && r.height > 0; }, sel);
(async () => {
  const browser = await chromium.launch();
  for (const w of (process.env.W ? [Number(process.env.W)] : [390, 360])) {
    const sfx = (w === 390 ? 'm390' : 'm360') + '-';
    const shot = (page, name) => page.screenshot({ path: `${OUT}/${sfx}${name}-v11122.png` });
    // 1) home first screen: 홈 tab first + active on open, temp card 120px, mission button above the fold, no invite code
    let { ctx, page } = await newCtx(browser, w, {});
    const navTxt = await page.locator('nav').innerText();
    check(w + ' nav: 홈 first, no 사랑의 온도계 label', /^\s*🏠\s*홈/.test(navTxt) && !/사랑의 온도계/.test(navTxt));
    check(w + ' app opens on 홈 (even when last tab was 비밀방)', await page.locator('[data-warmth-card]').count() === 1);
    const tc = await page.locator('[data-warmth-card]').evaluate((e) => ({ h: Math.round(e.getBoundingClientRect().height), fs: getComputedStyle(e.querySelector('[data-warmth-num]')).fontSize }));
    check(w + ' temp card 120px, number 44px', tc.h === 120 && tc.fs === '44px');
    check(w + ' mission card + [했어요] above the fold', await inView(page, '[data-warmth-card]') && await inView(page, '[data-action="accept-mission"]'));
    check(w + ' 7-day cooldown copy: 다음 측정까지 4일', /다음 측정까지 4일/.test(await page.locator('[data-temp-next]').innerText()));
    check(w + ' home: no invite code when connected', await page.locator('main').innerText().then((t) => !/초대 코드/.test(t)));
    check(w + ' home: 다정함 쪽지 button, no 카톡으로 보내기 on gratitude', await page.locator('[data-gratitude-card] [data-action="send-gratitude"]').innerText().then((t) => /다정함 쪽지 보내기 💌/.test(t)) && !/카톡으로 보내기/.test(await page.locator('[data-gratitude-card]').innerText()));
    await page.waitForTimeout(1400);
    await shot(page, 'home-first-screen');
    // 2) settings: invite code directly under nickname
    await page.locator('[data-action="open-settings"]').first().click(); await page.waitForTimeout(500);
    const order = await page.evaluate(() => { const n = document.getElementById('set-my-name'); const inv = document.querySelector('[data-settings-invite]'); return n && inv ? inv.previousElementSibling && inv.previousElementSibling.contains(n) : false; });
    check(w + ' settings: invite code right under the nickname block', order && /S2-AB12CD/.test(await page.locator('[data-settings-invite]').innerText()));
    await shot(page, 'settings-invite-code');
    await page.locator('[data-action="close-modals"]').first().click(); await page.waitForTimeout(300);
    // 3) gratitude -> note: fly, sent state, +0.2 chip on home
    await page.locator('[data-gratitude-card]').scrollIntoViewIfNeeded();
    await page.locator('[data-gratitude-card] [data-action="send-gratitude"]').click();
    await page.waitForTimeout(180);
    check(w + ' note fly animation shown (bg #FFF0EE, radius 14px)', await page.evaluate(() => { const n = document.querySelector('[data-note-fly]'); if (!n) return false; const cs = getComputedStyle(n); return cs.backgroundColor === 'rgb(255, 240, 238)' && cs.borderRadius === '14px'; }));
    await shot(page, 'note-flying');
    await page.waitForSelector('[data-rise-chip]', { timeout: 4000 }).catch(() => {});
    const chip = await page.locator('[data-rise-chip]').innerText().catch(() => '');
    check(w + ' home temp chip +0.2°C after note', chip === '+0.2°C');
    await page.locator('[data-warmth-card]').scrollIntoViewIfNeeded().catch(() => {});
    await shot(page, 'note-sent-temp-up');
    await page.waitForTimeout(1200);
    check(w + ' note sent via send_note (no Kakao share), text sent', ctx.env.sentNote && typeof ctx.env.sentNote.p_body === 'string' && ctx.env.sentNote.p_body.length > 0 && !ctx.env.calls.includes('/rest/v1/rpc/send_gratitude'));
    check(w + ' card shows 쪽지 보냈어요 ✓ + 한 장 더', /쪽지 보냈어요 ✓/.test(await page.locator('[data-gratitude-card]').innerText()) && await page.locator('[data-action="note-again"]').count() === 1);
    check(w + ' home number = 38.0 live', /38\.0/.test(await page.locator('[data-warmth-num]').innerText()));
    await page.locator('[data-gratitude-card]').scrollIntoViewIfNeeded();
    await shot(page, 'note-sent-card');
    await ctx.close();
    // 4) receiver: sheet once, 고마워 marks seen, note stays in 오늘의 미션
    const NOTE = { id: '11111111-1111-1111-1111-111111111111', body: '어제 늦게까지 기다려줘서 고마워. 덕분에 하루가 따뜻했어', from: '민준', created_at: new Date().toISOString(), seen: false };
    ({ ctx, page } = await newCtx(browser, w, { notes: [NOTE] }));
    await page.waitForSelector('[data-note-sheet]', { timeout: 4000 }).catch(() => {});
    const sh = await page.evaluate(() => { const s = document.querySelector('[data-note-sheet]'); if (!s) return null; const cs = getComputedStyle(s); const r = s.getBoundingClientRect(); const b = s.querySelector('[data-action="note-thanks"]'); const t = s.querySelector('p'); const body = s.querySelector('[data-note-body]');
      return { radius: cs.borderRadius, left: Math.round(r.left), gap: Math.round(innerHeight - r.bottom), btnH: Math.round(b.getBoundingClientRect().height), btnBg: getComputedStyle(b).backgroundColor, top: t.textContent, topFs: getComputedStyle(t).fontSize, bodyFs: getComputedStyle(body).fontSize, img: !!s.querySelector('img') }; });
    check(w + ' receiver sheet: radius 24, margin 16, 「민준님이 쪽지를 보냈어요」 13px, body 17px, 사이봇, 고마워 48px coral', sh && sh.radius === '24px' && sh.left === 16 && sh.gap >= 16 && sh.top === '민준님이 쪽지를 보냈어요' && sh.topFs === '13px' && sh.bodyFs === '17px' && sh.img && sh.btnH === 48 && sh.btnBg === 'rgb(255, 138, 128)');
    await page.waitForTimeout(500);
    await shot(page, 'note-receiver-sheet');
    await page.locator('[data-action="note-thanks"]').click(); await page.waitForTimeout(400);
    check(w + ' 고마워 closes sheet + mark_note_seen', await page.locator('[data-note-sheet]').count() === 0 && (ctx.env.marked || []).includes(NOTE.id));
    await tab(page, 'missions');
    check(w + ' 오늘의 미션 tab keeps the note', /어제 늦게까지 기다려줘서 고마워/.test(await page.locator('[data-notes-card]').innerText()));
    check(w + ' 오늘의 미션 tab: no 대기 N개', !/대기 \d+개/.test(await page.locator('main').innerText()));
    await shot(page, 'missions-tab-note');
    await page.reload(); await page.waitForTimeout(2000);
    check(w + ' sheet shown once (not again after reopen)', await page.locator('[data-note-sheet]').count() === 0);
    await ctx.close();
    // 5) dark 비밀방 + reserve chip + new notice copy. Fresh couple like live (no measurement yet, intro flag not set)
    ({ ctx, page } = await newCtx(browser, w, { noIntro: true, temp: { status: 'not_started', days_left: 0, next_on: null, last: null } }));
    await tab(page, 'saibot');
    const dk = await page.evaluate(() => { const t = document.querySelector('[data-secret-tab]'); const bub = document.querySelector('[data-saibot-bubble="secret"] .bg-white'); const top = document.querySelector('[data-secret-top]');
      return { bg: getComputedStyle(t).backgroundColor, bub: bub && getComputedStyle(bub).backgroundColor, txt: bub && getComputedStyle(bub.querySelector('p')).color, top: top && top.textContent, topC: top && getComputedStyle(top).color, theme: document.querySelector('meta[name="theme-color"]').content, all: document.querySelector('[data-secret-tab]').innerText }; });
    await page.waitForTimeout(400);
    check(w + ' 비밀방 dark: bg #1E2233, bubble #2A2F45, text #F3F0EE, theme-color', dk.bg === 'rgb(30, 34, 51)' && dk.bub === 'rgb(42, 47, 69)' && dk.txt === 'rgb(243, 240, 238)' && dk.theme === '#1E2233');
    const hd = await page.evaluate(() => { const h = document.querySelector('[data-app-header]'); const g = h.querySelector('[data-action="open-settings"]'); return { bg: getComputedStyle(h).backgroundColor, name: getComputedStyle(h.querySelector('span')).color, sub: getComputedStyle(h.querySelector('p')).color, gear: getComputedStyle(g).backgroundColor }; });
    check(w + ' 비밀방 header dark: bg #1E2233, text #F3F0EE, gear #2A2F45', hd.bg === 'rgb(30, 34, 51)' && hd.name === 'rgb(243, 240, 238)' && hd.sub === 'rgb(243, 240, 238)' && hd.gear === 'rgb(42, 47, 69)');
    check(w + ' 비밀방 top line 🔒 나만 보는 방 #A9AEC2', dk.top === '🔒 나만 보는 방' && dk.topC === 'rgb(169, 174, 194)');
    check(w + ' new notice copy, old copy gone', /비밀방에서 보낸 미션은 다음 날 아침 기본 미션에 자연스럽게 섞여서 도착해요/.test(dk.all) && !/따뜻한 미션이 가요/.test(dk.all));
    await shot(page, 'secret-dark');
    await page.fill('#emotion-input', '요즘 연락이 너무 뜸해서 서운해요');
    await page.locator('[data-action="send-emotion"]').click();
    await page.waitForSelector('[data-action="send-nudge"]', { timeout: 15000 });
    await page.locator('[data-action="send-nudge"]').first().click();
    await page.waitForSelector('[data-reserved]', { timeout: 5000 }).catch(() => {});
    await page.waitForTimeout(300);
    const rc = await page.evaluate(() => { const r = document.querySelector('[data-reserved]'); return r && { t: r.textContent.trim(), fs: getComputedStyle(r).fontSize, c: getComputedStyle(r).color }; });
    check(w + ' reserved chip 「🌙 내일 아침 도착 예정」 13px #A9AEC2', rc && rc.t === '🌙 내일 아침 도착 예정' && rc.fs === '13px' && rc.c === 'rgb(169, 174, 194)');
    check(w + ' toast says tomorrow 9시', /내일 아침 9시/.test(await page.locator('[data-reserve-notice]').innerText().catch(() => '')));
    const tp = await page.evaluate(() => { const n = document.querySelector('[data-reserve-notice]'); const row = document.querySelector('[data-chip-row]'); const chip = document.querySelector('[data-reserved]'); if (!n || !row) return null; const nr = n.getBoundingClientRect(), rr = row.getBoundingClientRect(), cr = chip.getBoundingClientRect(), dl = chip.closest('[data-draft-list]').getBoundingClientRect();
      const tags = [...row.children].map((t) => t.getBoundingClientRect());
      return { gap: Math.round(rr.top - nr.bottom), overTags: tags.some((t) => !(nr.bottom <= t.top || nr.top >= t.bottom)), overChip: !(nr.bottom <= cr.top || nr.top >= cr.bottom), overCard: nr.top < dl.bottom && nr.bottom > dl.top }; });
    console.log('TOAST ' + JSON.stringify(tp));
    check(w + ' toast 8px above the hashtag chip row, not over the chips / mission card / 🌙 chip', tp && tp.gap === 8 && !tp.overTags && !tp.overChip && !tp.overCard);
    const lk = await page.evaluate(() => { const l = document.querySelector('[data-secret-lock]'); return l && { op: getComputedStyle(l).opacity, tr: getComputedStyle(l).transitionProperty }; });
    check(w + ' 🔒 notice faded to opacity 0 while the reservation toast is up', lk && lk.op === '0' && /opacity/.test(lk.tr || ''));
    await shot(page, 'secret-reserved');
    await shot(page, 'secret-after-send');
    await page.waitForTimeout(6500); // at least one 6s sync tick after sending
    check(w + ' real [이걸로 보내기]: stays on 비밀방 after send + sync (no jump to 홈), chip still visible', await page.locator('[data-secret-tab]').count() === 1 && await page.locator('[data-warmth-card]').count() === 0 && await page.locator('[data-reserved]').isVisible());
    const nv = await page.evaluate(() => { const n = document.querySelector('[data-app-nav]'); const btns = [...n.querySelectorAll('button')]; const sel = btns.find((b) => b.dataset.tab === 'saibot'); const un = btns.filter((b) => b.dataset.tab !== 'saibot');
      return { bg: getComputedStyle(n).backgroundColor, un: un.map((b) => getComputedStyle(b.querySelector('span:nth-child(2)')).color), sel: getComputedStyle(sel.querySelector('span:nth-child(2)')).color }; });
    console.log('NAV ' + JSON.stringify(nv));
    check(w + ' 비밀방 tab bar: bg #1E2233, unselected #A9AEC2, selected coral', nv.bg === 'rgb(30, 34, 51)' && nv.un.every((c) => c === 'rgb(169, 174, 194)') && nv.sel === 'rgb(255, 138, 128)');
    await page.locator('[data-app-nav]').screenshot({ path: `${OUT}/${sfx}secret-tabbar-v11122.png` });
    await page.waitForTimeout(2000);
    check(w + ' toast gone after 2s', await page.locator('[data-reserve-notice]').count() === 0);
    check(w + ' 🔒 notice restored after toast hides', await page.evaluate(() => getComputedStyle(document.querySelector('[data-secret-lock]')).opacity) === '1');
    await tab(page, 'warmth');
    await page.waitForTimeout(400);
    check(w + ' tab bar white again on leave', await page.evaluate(() => getComputedStyle(document.querySelector('[data-app-nav]')).backgroundColor) === 'rgb(255, 255, 255)');
    check(w + ' header light again on leave', await page.evaluate(() => getComputedStyle(document.querySelector('[data-app-header]')).backgroundColor) === 'rgb(255, 249, 245)');
    check(w + ' theme-color restored on leave', await page.evaluate(() => document.querySelector('meta[name="theme-color"]').content) === '#FFF9F5');
    await tab(page, 'missions');
    check(w + ' sender: no 대기 N개 after reserving', !/대기 \d+개/.test(await page.locator('main').innerText()));
    await ctx.close();
    // 6) mission proof: sheet, memo + photo (compressed <=200KB), same accept, partner card
    ({ ctx, page } = await newCtx(browser, w, {}));
    await page.locator('[data-action="accept-mission"]').first().click(); await page.waitForTimeout(600);
    const ps = await page.evaluate(() => { const s = document.querySelector('[data-proof-sheet]'); if (!s) return null; const b = s.querySelector('[data-action="proof-send"]');
      return { radius: getComputedStyle(s).borderRadius, btnH: Math.round(b.getBoundingClientRect().height), dis: b.disabled, skip: !!s.querySelector('[data-action="proof-skip"]'), max: s.querySelector('#proof-memo').maxLength, cam: !!s.querySelector('[data-proof-photo-btn]') }; });
    const PH = await page.evaluate(() => window.PROOF_PHOTO_ENABLED === true);
    check(w + ' proof sheet: radius 24, memo max 40, 📷 only if enabled, 보내기 48px enabled, 그냥 완료할게요', ps && ps.radius === '24px' && ps.max === 40 && ps.cam === PH && ps.btnH === 48 && !ps.dis && ps.skip);
    await page.fill('#proof-memo', '퇴근길에 꽉 안아줬어요. 둘 다 웃음 터짐');
    if (PH && fs.existsSync(BIG)) { await page.setInputFiles('#proof-file', BIG); await page.waitForSelector('[data-proof-preview]', { timeout: 15000 }).catch(() => {}); }
    await page.waitForTimeout(400);
    await shot(page, 'proof-sheet');
    await page.locator('[data-action="proof-send"]').click();
    await page.waitForTimeout(3500);
    const up = ctx.env.uploads[0];
    if (PH) check(w + ' photo compressed on device <= 200KB jpeg into couple/user folder', up && up.size > 0 && up.size <= 200 * 1024 && up.type === 'image/jpeg' && /^S2-AB12CD\/u-a\/[A-Za-z0-9_-]+\.jpg$/.test(up.path));
    console.log('UPLOAD_SIZE ' + w + ' ' + (up && up.size));
    check(w + ' accept_mission once (+0.3 same path) then add_mission_proof with memo + photo', ctx.env.accepted === 1 && ctx.env.proof && ctx.env.proof.p_memo === '퇴근길에 꽉 안아줬어요. 둘 다 웃음 터짐' && (PH ? ctx.env.proof.p_photo === (up && up.path) : !ctx.env.proof.p_photo && !ctx.env.uploads.length));
    await shot(page, 'proof-sent-sender');
    await ctx.close();
    ({ ctx, page } = await newCtx(browser, w, {}));
    await page.locator('[data-action="accept-mission"]').first().click(); await page.waitForTimeout(500);
    await page.locator('[data-action="proof-skip"]').click(); await page.waitForTimeout(2500);
    check(w + ' 그냥 완료할게요: accepted, no proof call', ctx.env.accepted === 1 && !ctx.env.proof && !ctx.env.calls.includes('/rest/v1/rpc/add_mission_proof'));
    await ctx.close();
    // v11.12-2: daily basic mission (오늘의 커플 추천 팁 = self mission) on 홈 also opens the sheet
    const SM = { id: 'sm-20261201-a', title: '고마운 일 하나 말로 전하기', badge: '오늘의 커플 추천 팁', message: '오늘 연인이 해 준 작은 일 하나를 골라 고맙다고 말해 보세요.', accepted: false, accepted_at: null, created_at: kst9() };
    ({ ctx, page } = await newCtx(browser, w, { missions: [], selfMissions: [SM] }));
    await tab(page, 'warmth');
    const bb = page.locator(`[data-action="accept-mission"][data-id="${SM.id}"]`).first();
    check(w + ' basic mission [했어요] visible on 홈', await bb.isVisible());
    await bb.click(); await page.waitForTimeout(600);
    const bs = await page.evaluate(() => { const s = document.querySelector('[data-proof-sheet]'); return s && { t: s.innerText, max: s.querySelector('#proof-memo').maxLength, skip: !!s.querySelector('[data-action="proof-skip"]'), cam: !!s.querySelector('[data-proof-photo-btn]') }; });
    check(w + ' basic mission: same proof sheet (memo 40, 📷, 그냥 완료할게요), not completed yet', bs && bs.max === 40 && bs.skip && bs.cam === PH && !ctx.env.selfAccepted);
    await page.fill('#proof-memo', '설거지 해줘서 고맙다고 말했어요');
    if (PH && fs.existsSync(BIG)) { await page.setInputFiles('#proof-file', BIG); await page.waitForSelector('[data-proof-preview]', { timeout: 15000 }).catch(() => {}); }
    await page.waitForTimeout(400);
    await shot(page, 'proof-sheet-basic');
    await page.locator('[data-action="proof-send"]').click(); await page.waitForTimeout(3500);
    const bu = ctx.env.uploads[0];
    check(w + ' basic mission: accept_self_mission once (+0.3) then add_mission_proof(memo + photo) for that id', ctx.env.selfAccepted === 1 && ctx.env.proof && ctx.env.proof.p_id === SM.id && ctx.env.proof.p_memo === '설거지 해줘서 고맙다고 말했어요' && (PH ? bu && bu.size <= 200 * 1024 && ctx.env.proof.p_photo === bu.path : true));
    await shot(page, 'proof-sent-basic');
    await ctx.close();
    ({ ctx, page } = await newCtx(browser, w, { missions: [], selfMissions: [SM] }));
    await tab(page, 'warmth');
    await page.locator(`[data-action="accept-mission"][data-id="${SM.id}"]`).first().click(); await page.waitForTimeout(500);
    await page.locator('[data-action="proof-skip"]').click(); await page.waitForTimeout(2500);
    check(w + ' basic mission 그냥 완료할게요: accepted (+0.3), no proof call', ctx.env.selfAccepted === 1 && !ctx.env.proof);
    await ctx.close();
    // partner side
    const PR = { id: 'm-20261201000009', title: '5초 동안 꽉 안아주기', memo: '퇴근길에 꽉 안아줬어요. 둘 다 웃음 터짐', photo: 'S2-AB12CD/u-b/m-1.jpg', from: '민준', created_at: new Date().toISOString() };
    ({ ctx, page } = await newCtx(browser, w, { proofs: [PR] }));
    await tab(page, 'missions');
    await page.waitForTimeout(800);
    const pc = await page.evaluate(() => { const c = document.querySelector('[data-proof-card]'); if (!c) return null; const img = c.querySelector('[data-proof-photo]'); const m = c.querySelector('[data-proof-memo]');
      const wr = c.querySelector('[data-proof-photo-wrap]');
      return { txt: c.innerText, img: img && wr && { r: getComputedStyle(wr).borderRadius, ar: Math.round(wr.getBoundingClientRect().width) === Math.round(wr.getBoundingClientRect().height) }, memoFs: m && getComputedStyle(m).fontSize, zzan: !!c.querySelector('[data-zzan]') }; });
    const PH2 = await page.evaluate(() => window.PROOF_PHOTO_ENABLED === true);
    check(w + ' partner proof card: 짠!, 민준님이 미션을 했어요, memo 15px, photo only if enabled', pc && pc.zzan && /짠!/.test(pc.txt) && /민준님이 미션을 했어요/.test(pc.txt) && pc.memoFs === '15px' && (PH2 ? pc.img && pc.img.r === '16px' && pc.img.ar : !pc.img && !(await page.locator('[data-proof-photo-wrap]').count())));
    if (!PH2) { await page.locator('[data-proof-card]').scrollIntoViewIfNeeded(); await shot(page, 'proof-partner-card'); await ctx.close(); }
    if (PH2) {
    check(w + ' photo via signed URL for bucket/path (relative signedURL shape)', (ctx.env.signed || []).includes('mission-proofs/' + PR.photo) && ctx.env.imgGets >= 1 && await page.evaluate(() => (document.querySelector('[data-proof-photo]') || {}).src || '').then((u) => u.startsWith('https://iyligsrpaxitlpuwbdjx.supabase.co/storage/v1/object/sign/mission-proofs/S2-AB12CD/u-b/m-1.jpg?token=')));
    const ld = await page.evaluate(() => { const i = document.querySelector('[data-proof-photo]'); const wr = document.querySelector('[data-proof-photo-wrap]'); if (!i || !wr) return null; const r = wr.getBoundingClientRect(); const cs = getComputedStyle(wr);
      return { nat: i.naturalWidth, op: getComputedStyle(i).opacity, fit: getComputedStyle(i).objectFit, sq: Math.abs(r.width - r.height) < 1, rad: cs.borderRadius, alt: i.alt, gap: Math.round(document.querySelector('[data-proof-memo]').getBoundingClientRect().top - r.bottom) }; });
    console.log('PHOTO ' + JSON.stringify(ld));
    check(w + ' real photo rendered (loaded, 1:1, r16, cover, no alt text, memo right below)', ld && ld.nat > 1 && ld.op === '1' && ld.fit === 'cover' && ld.sq && ld.rad === '16px' && ld.alt === '' && ld.gap >= 8 && ld.gap <= 12);
    await page.locator('[data-proof-card]').scrollIntoViewIfNeeded();
    await shot(page, 'proof-partner-card');
    await ctx.close();
    const PRB = { id: 'sm-20261201-b', title: '고마운 일 하나 말로 전하기', memo: '설거지 해줘서 고맙다고 말했어요', photo: 'S2-AB12CD/u-b/sm-1.jpg', from: '민준', created_at: new Date().toISOString() };
    ({ ctx, page } = await newCtx(browser, w, { proofs: [PRB] }));
    await tab(page, 'missions'); await page.waitForTimeout(1200);
    const pb = await page.evaluate(() => { const c = document.querySelector('[data-proof-card]'); const i = c && c.querySelector('[data-proof-photo]'); return c && { txt: c.innerText, zzan: !!c.querySelector('[data-zzan]'), nat: i ? i.naturalWidth : 0 }; });
    check(w + ' partner 짠! card for a basic mission (title + memo + photo)', pb && pb.zzan && /민준님이 미션을 했어요/.test(pb.txt) && /설거지 해줘서/.test(pb.txt) && (PH2 ? pb.nat > 1 : true));
    await page.locator('[data-proof-card]').scrollIntoViewIfNeeded();
    await shot(page, 'proof-partner-card-basic');
    await ctx.close();
    ({ ctx, page } = await newCtx(browser, w, { proofs: [PR], signShape: 'full' }));
    await tab(page, 'missions'); await page.waitForTimeout(1200);
    check(w + ' signed URL: full-URL shape (signedUrl) also renders', await page.evaluate(() => { const i = document.querySelector('[data-proof-photo]'); return !!i && i.naturalWidth > 1 && i.src.startsWith('https://iyligsrpaxitlpuwbdjx.supabase.co/storage/v1/object/sign/mission-proofs/'); }));
    await ctx.close();
    ({ ctx, page } = await newCtx(browser, w, { proofs: [PR], badPhoto: true }));
    await tab(page, 'missions'); await page.waitForTimeout(1200);
    const er = await page.evaluate(() => { const c = document.querySelector('[data-proof-card]'); return c && { wrap: !!c.querySelector('[data-proof-photo-wrap]'), img: !!c.querySelector('img[data-proof-photo]'), memo: !!c.querySelector('[data-proof-memo]'), h: Math.round(c.getBoundingClientRect().height) }; });
    console.log('PHOTOERR ' + JSON.stringify(er));
    check(w + ' photo error: photo area removed, memo only, no gap', er && !er.wrap && !er.img && er.memo && er.h < 200);
    await page.locator('[data-proof-card]').scrollIntoViewIfNeeded();
    await shot(page, 'proof-partner-card-photo-error');
    await ctx.close();
    }
    // 7) report: high temp -> praise only; sticky title at top vs scrolled; week label scrolls
    const HI_INS = { enabled: true, partner_joined: true, measured: true, paid: false, top: { key: 'open', temp: 39.5, delta: null } };
    ({ ctx, page } = await newCtx(browser, w, { insight: HI_INS, missions: [] }));
    await page.locator('[data-action="open-report"]').click(); await page.waitForTimeout(1200);
    const top = await page.locator('[data-report-top]').innerText();
    check(w + ' report top (39.5, care 0): praise only, no 첫 배려 nudge', /39\.5°C가 우리 사이를 데우고 있어요/.test(top) && !/첫 배려/.test(top));
    const h0 = await page.evaluate(() => { const h = document.querySelector('[data-report-head]'); const cs = getComputedStyle(h); return { pos: cs.position, h: Math.round(h.getBoundingClientRect().height), bg: cs.backgroundColor, sh: cs.boxShadow, title: h.innerText }; });
    check(w + ' report title sticky, 56px, white, no shadow at top, week label not inside', h0.pos === 'sticky' && h0.h === 56 && h0.bg === 'rgb(255, 255, 255)' && /rgba\(45, 52, 54, 0\)|none/.test(h0.sh) && !/주차/.test(h0.title));
    await shot(page, 'report-top');
    await ctx.close();
    // sticky title mid-scroll on the longer Plus report
    ({ ctx, page } = await newCtx(browser, w, { missions: [], report: Object.assign({}, REP, { paid: true, pay_code: 'UR-ABCDEF' }),
      insight: { enabled: true, partner_joined: true, measured: true, paid: true, top: { key: 'open', temp: 39.5, delta: 0.8 },
        keywords: [{ key: 'thanks', n: 5, delta: 2 }, { key: 'touch', n: 3, delta: 1 }, { key: 'time', n: 2, delta: 0 }],
        caution: { key: 'gratitude', temp: 36.4, change: -0.6, ratio: 0.375 }, mission: { title: '고마웠던 일 하나 말하기', message: '최근 연인이 해 준 사소한 배려 중 아직 고맙다고 못 한 일 하나를 콕 집어 말해 보세요.' } } }));
    await page.locator('[data-action="open-report"]').click(); await page.waitForTimeout(1500);
    await page.evaluate(() => { const m = document.querySelector('[data-report-modal]'); m.scrollTop = Math.round((m.scrollHeight - m.clientHeight) / 2); });
    await page.waitForTimeout(400);
    const h1 = await page.evaluate(() => { const m = document.querySelector('[data-report-modal]'); const h = document.querySelector('[data-report-head]'); const r = h.getBoundingClientRect(); const mr = m.getBoundingClientRect(); const cs = getComputedStyle(h); return { at: Math.round(r.top - mr.top), bc: cs.borderBottomColor, sh: cs.boxShadow, st: m.scrollTop, wk: document.querySelector('[data-report-week]').getBoundingClientRect().bottom < r.bottom }; });
    console.log('H1 ' + JSON.stringify(h1));
    check(w + ' mid-scroll: title stuck at top, border #F1E4E2 + shadow on, week label scrolled away', h1.st > 0 && h1.at === 0 && h1.bc === 'rgb(241, 228, 226)' && /rgba\(45, 52, 54, 0\.06\)/.test(h1.sh) && h1.wk);
    await shot(page, 'report-scrolled');
    await ctx.close();
    const LO_INS = { enabled: true, partner_joined: true, measured: true, paid: false, top: { key: 'gratitude', temp: 36.4, delta: null } };
    ({ ctx, page } = await newCtx(browser, w, { insight: LO_INS, missions: [] }));
    await page.locator('[data-action="open-report"]').click(); await page.waitForTimeout(1000);
    const lo = await page.locator('[data-report-top]').innerText();
    check(w + ' report low temp (36.4, care 0, no rise): nudge + plain temp, no 데우고', /이번 주 첫 배려를 기록해 보세요!/.test(lo) && !/데우고/.test(lo));
    await ctx.close();
    // 8) home before connect: code on home, no mission/gratitude
    ({ ctx, page } = await newCtx(browser, w, { joined: false, temp: null, missions: [] }));
    const hb = await page.locator('main').innerText();
    check(w + ' home before connect shows invite code', /우리 커플 초대 코드/.test(hb) && /S2-AB12CD/.test(hb));
    await shot(page, 'home-before-connect');
    await ctx.close();
    // 9) area names everywhere
    ({ ctx, page } = await newCtx(browser, w, {}));
    const html = await page.content();
    check(w + ' no 성숙/수용/갈등/해결 온도 anywhere in page', !/(성숙|수용|갈등|해결) 온도/.test(html));
    await ctx.close();
  }
  await browser.close();
  console.log('ERRORS', JSON.stringify(errors));
  console.log('TOTAL', results.filter((r) => r[1]).length, '/', results.length);
})();
