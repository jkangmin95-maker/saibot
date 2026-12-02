const { chromium } = require('playwright');
const path = require('path');
const results = [];
const errors = [];
const check = (l, ok) => { results.push([l, !!ok]); console.log((ok ? 'PASS ' : 'FAIL ') + l); };
const SB = 'https://iyligsrpaxitlpuwbdjx.supabase.co';
const BR = process.env.BR || 'http://127.0.0.1:18972';
const OUT = '/workspace/saibot-forecast-shots';
const COUPLE = { code: 'S2-AB12CD', name_a: '지수', name_b: '민준', warmth_temp: 37.8, completed_count: 7 };
const CFG_ON = { enabled: true };
const A = (key, temp, live, ratio) => ({ key, label: key, temp, live, ratio, why: 'x', cite: null, todo: 'x' });
const AREAS = [A('gratitude', 36.4, 36.6, 0.375), A('okay', 38.2, 38.2, 0.583), A('open', 41.1, 41.1, 0.833), A('resp', 36.9, 37.2, 0.5)];
const DONE = (live) => ({ status: 'done', days_left: 4, next_on: '2026-12-05', last: { total: 37.6, live, bonus: +(live - 37.6).toFixed(1), capped: false, measured_on: '2026-11-28', areas: AREAS } });
const jwt = (uid) => { const h=Buffer.from(JSON.stringify({alg:'HS256',typ:'JWT'})).toString('base64url'); const p=Buffer.from(JSON.stringify({sub:uid,role:'authenticated',aud:'authenticated',iss:'supabase',iat:Math.floor(Date.now()/1000),exp:Math.floor(Date.now()/1000)+86400})).toString('base64url'); return h+'.'+p+'.sig'; };
async function newCtx(browser, w, env) {
  const ctx = await browser.newContext({ viewport: { width: w, height: 844 }, deviceScaleFactor: 2, serviceWorkers: 'block', locale: 'ko-KR', timezoneId: 'Asia/Seoul' });
  env = Object.assign({ temp: DONE(37.8), missions: [], report: { enabled: true, partner_joined: true, partner_name: '민준', ready: true, paid: false }, insight: null, calls: [], notes: [], proofs: [], joined: true, users: {}, couples: {}, n: 0 }, env);
  ctx.env = env;
  await ctx.route(SB + '/**', async (route) => {
    const req = route.request(); const u = new URL(req.url()); const p = u.pathname;
    const H = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*' };
    const json = (s, b) => route.fulfill({ status: s, contentType: 'application/json', headers: H, body: JSON.stringify(b) });
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 200, headers: Object.assign({ 'access-control-allow-methods': '*' }, H) });
    env.calls.push(p);
    let body = null; try { body = req.postDataJSON(); } catch (_e) {}
    const auth = req.headers()['authorization'] || '';
    const tok = auth.replace(/^Bearer\s+/i, '');
    const sessOf = (uid) => {
      const user = env.users[uid] || { id: uid, aud: 'authenticated', role: 'authenticated', is_anonymous: true, email: null, user_metadata: { urisai_fresh: true }, app_metadata: { provider: 'anonymous', providers: ['anonymous'] } };
      env.users[uid] = user;
      return { access_token: jwt(uid), token_type: 'bearer', expires_in: 86400, expires_at: Math.floor(Date.now() / 1000) + 86400, refresh_token: 'rt-' + uid, user };
    };
    const uidOf = (t) => {
      try { return JSON.parse(Buffer.from(String(t).split('.')[1], 'base64url').toString()).sub; } catch (_e) { return ''; }
    };
    if (p === '/auth/v1/signup' && req.method() === 'POST') {
      env.n += 1;
      const uid = 'fresh-' + env.n + '-' + Math.random().toString(36).slice(2, 8);
      env.users[uid] = { id: uid, aud: 'authenticated', role: 'authenticated', is_anonymous: true, email: null, user_metadata: (body && body.data) || { urisai_fresh: true }, app_metadata: { provider: 'anonymous', providers: ['anonymous'] } };
      env.minted = (env.minted || []).concat(uid);
      return json(200, sessOf(uid));
    }
    if (p === '/auth/v1/token' && req.method() === 'POST') {
      const uid = (body && body.refresh_token && String(body.refresh_token).replace(/^rt-/, '')) || uidOf(tok);
      if (!uid || !env.users[uid]) return json(400, { error: 'invalid_grant' });
      return json(200, sessOf(uid));
    }
    if (p === '/auth/v1/user' && req.method() === 'GET') {
      const uid = uidOf(tok);
      if (!uid || !env.users[uid]) return json(401, { error: 'no' });
      return json(200, env.users[uid]);
    }
    if (p === '/auth/v1/logout') return json(204, {});
    if (p.startsWith('/auth/v1/')) return json(200, {});
    const uid = uidOf(tok) || 'u-a';
    if (p === '/rest/v1/rpc/my_couple') {
      const c = env.couples[uid];
      if (!c) return json(200, null);
      return json(200, c);
    }
    if (p === '/rest/v1/rpc/create_couple') {
      const code = 'S2-FR' + String(1000 + (env.n || 0)).slice(-4);
      const row = { code, role: 'A', name_a: (body && body.nickname) || '지수', name_b: null, partner_joined: false, warmth_temp: 36.5, completed_count: 0, user_a: uid, user_b: null };
      env.couples[uid] = row;
      env.createdCode = code;
      return json(200, row);
    }
    if (p === '/rest/v1/rpc/join_couple') {
      const code = body && body.p_code;
      const aId = Object.keys(env.couples).find((k) => env.couples[k].code === code);
      const base = aId ? env.couples[aId] : { code };
      const row = Object.assign({}, base, { role: 'B', name_b: (body && body.nickname) || '민준', partner_joined: true, user_b: uid });
      env.couples[uid] = row;
      if (aId) env.couples[aId] = Object.assign({}, env.couples[aId], { name_b: row.name_b, partner_joined: true, user_b: uid });
      return json(200, row);
    }
    if (p === '/rest/v1/rpc/log_event') { env.logged = (env.logged || []).concat(body && body.p_event); return json(200, true); }
    if (p === '/rest/v1/rpc/my_temp') return json(200, env.temp);
    if (p === '/rest/v1/rpc/my_report') return json(200, env.report);
    if (p === '/rest/v1/rpc/get_paywall_config') return json(200, CFG_ON);
    if (p === '/rest/v1/rpc/deliver_today') return json(200, { ok: true });
    if (p === '/rest/v1/rpc/my_notes') return json(200, []);
    if (p === '/rest/v1/rpc/my_partner_proofs') return json(200, []);
    if (p === '/rest/v1/rpc/my_self_missions' || p === '/rest/v1/rpc/my_heart_notices') return json(200, []);
    if (p === '/rest/v1/rpc/am_reviewer') return json(200, false);
    if (p === '/rest/v1/rpc/my_share_consent') return json(200, null);
    if (p === '/rest/v1/rpc/my_insight') return json(200, null);
    if (p === '/rest/v1/daily_missions') return json(200, []);
    if (p === '/rest/v1/couples') return json(200, []);
    return json(200, null);
  });
  const page = await ctx.newPage();
  page.on('pageerror', (e) => errors.push('pageerror: ' + e.message));
  page.on('dialog', (d) => d.dismiss().catch(() => {}));
  await page.addInitScript((o) => {
    if (sessionStorage.getItem('seeded')) return;
    sessionStorage.setItem('seeded', '1');
    const uid = o.uid || 'u-a';
    const now = Math.floor(Date.now() / 1000);
    const b64 = (o) => btoa(JSON.stringify(o)).replace(/=+$/,'').replace(/\+/g,'-').replace(/\//g,'_');
    const token = { access_token: b64({alg:'HS256',typ:'JWT'}) + '.' + b64({sub:uid,role:'authenticated',aud:'authenticated',iss:'supabase',iat:now,exp:now+86400}) + '.sig', refresh_token: 'rt-' + uid, expires_at: now + 86400, expires_in: 86400, token_type: 'bearer', user: { id: uid, aud: 'authenticated', role: 'authenticated', user_metadata: {} } };
    localStorage.setItem('sb-iyligsrpaxitlpuwbdjx-auth-token', JSON.stringify(token));
    localStorage.setItem('urisai_state_v8_' + uid, JSON.stringify({ activeTab: 'warmth' }));
    localStorage.setItem('urisai_onboard_v3', '1');
    if (o.intro) localStorage.setItem('urisai_temp_intro_S2-AB12CD', '1');
  }, { uid: env.seedUid || 'u-a', intro: env.intro !== false });
  const pathQs = env.qs || '/index.html';
  await page.goto(BR + pathQs);
  await page.waitForTimeout(2200);
  return { ctx, page };
}
const userId = async (page) => page.evaluate(() => {
  try {
    const t = JSON.parse(localStorage.getItem('sb-iyligsrpaxitlpuwbdjx-auth-token') || 'null');
    return (t && (t.user && t.user.id || t.currentSession && t.currentSession.user && t.currentSession.user.id)) || '';
  } catch (_e) { return ''; }
});
(async () => {
  const browser = await chromium.launch();
  const w = 390;
  // 1) existing session without param is kept
  let { ctx, page } = await newCtx(browser, w, { seedUid: 'u-keep', intro: true, couples: { 'u-keep': { code: COUPLE.code, role: 'A', name_a: '지수', name_b: '민준', partner_joined: true, warmth_temp: 37.8, completed_count: 7 } } });
  // seed couple lookup: the mock maps couples[uid] but uid from the seeded JWT may not parse if format differs
  ctx.env.users['u-keep'] = { id: 'u-keep', aud: 'authenticated', role: 'authenticated', user_metadata: {} };
  await page.reload(); await page.waitForTimeout(1800);
  const kept = await userId(page);
  const onbKept = await page.locator('#onb').count();
  console.log('KEEP', kept, 'onb', onbKept);
  check('normal link keeps the existing session (no first-run onboarding)', kept === 'u-keep' && onbKept === 0 && await page.locator('[data-warmth-card], [data-app-header]').count() > 0);
  await ctx.close();

  // 2) ?fresh=1 twice → two different new users, each on first onboarding
  const ids = [];
  for (let i = 0; i < 2; i++) {
    ({ ctx, page } = await newCtx(browser, w, { seedUid: 'u-old-' + i, qs: '/index.html?fresh=1' }));
    await page.waitForSelector('#onb', { timeout: 8000 }).catch(() => {});
    await page.waitForTimeout(500);
    const id = await userId(page);
    const onb = await page.evaluate(() => {
      const el = document.getElementById('onb');
      const k = el && el.querySelector('[data-action="kakao-login"]');
      const st = el && el.querySelector('[data-fresh-strip], #fresh-strip');
      return el && { vis: !!(el.offsetWidth && el.offsetHeight), kakao: !!(k && /카카오로 시작하기/.test(k.innerText)), strip: !!document.getElementById('fresh-strip'), stripT: (document.getElementById('fresh-strip') || {}).innerText || '', logged: false };
    });
    console.log('FRESH', i, id, JSON.stringify(onb), 'minted', ctx.env.minted);
    ids.push(id);
    check('fresh open #' + (i + 1) + ': new throwaway user, first onboarding screen, Kakao skipped as a login', id && id !== 'u-old-' + i && id !== 'u-keep' && onb && onb.vis && onb.kakao && onb.strip && /테스트 모드 · 처음부터 다시/.test(onb.stripT) && /연인 화면 보기/.test(onb.stripT) && !(ctx.env.logged && ctx.env.logged.length));
    if (i === 0) await page.screenshot({ path: `${OUT}/m390-fresh-first-screen-v11123.png` });
    await ctx.close();
  }
  check('opening ?fresh=1 twice mints two different users', ids[0] && ids[1] && ids[0] !== ids[1]);

  // 3) partner toggle connects a fresh partner
  ({ ctx, page } = await newCtx(browser, w, { seedUid: 'u-old-x', qs: '/index.html?fresh=1' }));
  await page.waitForSelector('#onb', { timeout: 8000 });
  const idA = await userId(page);
  await page.locator('[data-action="fresh-switch"]').click();
  await page.waitForTimeout(2500);
  const after = await page.evaluate(() => ({
    onb: !!document.getElementById('onb'),
    strip: (document.getElementById('fresh-strip') || {}).innerText || '',
    header: ((document.querySelector('[data-app-header]') || {}).innerText || '')
  }));
  const idB = await userId(page);
  console.log('SWITCH', idA, '->', idB, JSON.stringify(after), 'code', ctx.env.createdCode);
  check('연인 화면 보기: different partner user, already a couple, onboarding closed', idB && idA && idB !== idA && !after.onb && /내 화면 보기/.test(after.strip) && /민준|지수/.test(after.header));
  await page.screenshot({ path: `${OUT}/m390-fresh-partner-v11123.png` });
  await ctx.close();

  await browser.close();
  console.log('ERRORS', JSON.stringify(errors));
  console.log('TOTAL', results.filter((r) => r[1]).length, '/', results.length);
  process.exit(results.every((r) => r[1]) && errors.length === 0 ? 0 : 1);
})().catch((e) => { console.error(e); process.exit(1); });
