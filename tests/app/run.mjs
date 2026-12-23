// Headless checks of the app against a fake Supabase, at 390 and 1280 px.  bash tests/app/run.sh
import http from 'node:http'; import fs from 'node:fs'; import path from 'node:path';
import { createRequire } from 'node:module'; import { execFileSync } from 'node:child_process'; import { fileURLToPath } from 'node:url';
import { makeFake, sample, TABLES, TODAY } from './fake.mjs';
const require = createRequire(import.meta.url), here = path.dirname(fileURLToPath(import.meta.url)), root = path.resolve(here, '../..'), out = path.join(root, 'tests/out');
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const XLSX_FILE = path.join(out, 'xlsx/package/dist/xlsx.full.min.js'), XLSX = require(XLSX_FILE);
const only = process.env.ONLY, SHOTS = process.env.SHOTS; let pass = 0, bad = 0;
const ok = (c, name, extra = '') => { if (c) pass++; else { bad++; console.log('FAIL', name, extra); } };
const eq = (a, b, name) => ok(JSON.stringify(a) === JSON.stringify(b), name, `\n   got  ${JSON.stringify(a)}\n   want ${JSON.stringify(b)}`);

const types = { '.html': 'text/html', '.png': 'image/png', '.webmanifest': 'application/manifest+json' };
const server = http.createServer((q, r) => { const f = path.join(root, q.url.split(/[?#]/)[0].replace(/^\/hub\//, '/').replace(/\/$/, '/index.html')); if (!fs.existsSync(f)) { r.writeHead(404); return r.end(); } r.writeHead(200, { 'content-type': types[path.extname(f)] || 'text/plain' }); r.end(fs.readFileSync(f)); });
await new Promise(r => server.listen(0, r)); const base = `http://localhost:${server.address().port}/hub/`;
const browser = await chromium.launch();
const curl = url => execFileSync('curl', ['-sL', '-A', 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/130.0 Safari/537.36', url], { maxBuffer: 1e7 });

async function open({ width = 1280, w = makeFake(), signedIn = true, hash = '', theme, clock = TODAY + 'T09:00:00+11:00', expired, noXlsx } = {}) {
  const ctx = await browser.newContext({ viewport: { width, height: width < 700 ? 844 : 900 }, timezoneId: 'Australia/Melbourne', locale: 'en-AU', acceptDownloads: true, deviceScaleFactor: SHOTS ? 2 : 1 });
  const page = await ctx.newPage(); page.setDefaultTimeout(12000); w.errors = [];
  await page.clock.install({ time: new Date(clock) });
  page.on('pageerror', e => w.errors.push(e.message));
  page.on('dialog', d => { w.errors.push('dialog'); d.dismiss(); });
  await ctx.route('**/*', async r => {
    const u = r.request().url();
    if (u.startsWith(base)) return r.continue();
    if (u.includes('.supabase.co/')) { try { return await w.handle(r); } catch (e) { w.errors.push('fake: ' + e.message); return r.abort(); } }
    if (u.startsWith('https://cdnjs.cloudflare.com/ajax/libs/xlsx/0.18.5/') && !noXlsx) return r.fulfill({ path: XLSX_FILE, contentType: 'text/javascript' });
    if (SHOTS && /fonts\.(googleapis|gstatic)\.com/.test(u)) return r.fulfill({ body: curl(u), contentType: u.includes('css2') ? 'text/css' : 'font/woff2', headers: { 'access-control-allow-origin': '*' } });
    return r.abort();
  });
  const ses = signedIn ? w.session() : null;
  await page.addInitScript(([s, th, exp]) => { if (sessionStorage.getItem('seeded')) return; sessionStorage.setItem('seeded', '1');
    if (s) localStorage.setItem('jcm-sb-session', JSON.stringify({ at: s.access_token, rt: s.refresh_token, exp: exp ? 0 : Date.now() + 3e6, email: 'me@example.test' })); if (th) localStorage.setItem('hub-theme', th); }, [ses, theme, expired]);
  await page.goto(base + hash);
  return { page, w, ctx };
}
const text = (page, sel) => page.locator(sel).allInnerTexts().then(a => a.map(t => t.replace(/\s+/g, ' ').trim()));
const sideways = page => page.evaluate(() => document.documentElement.scrollWidth - innerWidth);
const shot = async (page, name) => { if (SHOTS) { fs.mkdirSync(SHOTS, { recursive: true }); await page.waitForTimeout(400); await page.screenshot({ path: path.join(SHOTS, name + '.png'), fullPage: true }); } };
const jobs = [];
const scenario = (name, fn) => { if (!only || name.includes(only)) jobs.push(() => run(name, fn)); };
async function run(name, fn) {
  let s; try { await fn(async o => (s = await open(o))); } catch (e) { ok(false, name, e.message.split('\n').slice(0, 4).join(' | ') + (s ? '\n   page: ' + (await s.page.locator('body').innerText().catch(() => '')).slice(-500) : '')); }
  if (s) { eq(s.w.errors, [], name + ': no page errors'); await s.ctx.close(); }
}
const ready = page => page.waitForSelector('.now, .counts');
const COUNTS = { Books: '3', Films: '2,303', TV: '2', Music: '2', Games: '2' };   // Removed and list-only titles left out

for (const width of [390, 1280]) {
  scenario(`home ${width}`, async start => {
    const { page, w } = await start({ width }); await ready(page);
    eq(await text(page, 'h1'), ['Wednesday 23 December'], 'the date');
    if (width === 390) { ok(!(await page.locator('.rail').isVisible()), 'no menu on the phone'); eq(await text(page, '.tiles li'), Object.entries(COUNTS).map(([a, b]) => `${a.toUpperCase()} ${b}`), 'phone tiles'); }
    else eq(await text(page, '.rail .navlink'), ['Home', ...Object.entries(COUNTS).map(([a, b]) => `${a} ${b}`), 'Settings'], 'menu counts');
    const now = (await text(page, '.now li .txt')).map(x => x.toLowerCase());
    eq(now, ['book piranesi page 68 of 272 25%', 'tv slow burn season 2', 'game gran turismo 7 41 h · normally 49 h 84%'], 'in progress');
    const soon = (await text(page, '.rows li')).map(x => x.toLowerCase()); eq(soon.length, 2, 'coming up: two, once each'); ok(soon.some(x => x.includes('boxing day film') && x.includes('cinema') && x.includes('3 days')), 'coming up detail', soon);
    const fin = await text(page, '.fin li'); eq(fin.length, 5, 'five finished');
    ok(fin[0].includes('Dune: Part Two') && fin[0].includes('9.5/10'), 'newest first, that viewing\'s rating', fin[0]); ok(fin[1].includes('<b>Tricky</b>'), 'titles are text, never HTML'); ok(fin[2].includes('88/100') && fin[2].includes('HOOKED'), 'hooked', fin[2]);
    ok(!fin.join().includes('Gone Book'), 'removed titles stay out');
    eq(await text(page, '.next li b'), ['Next Book', 'Too Far Off', 'Queue Show', 'Boxing Day Film'], 'next up takes turns');
    eq(await text(page, '.pagehead a'), ['Last download: 3 months ago'], 'last download');
    ok(await sideways(page) <= 0, 'no sideways scrolling'); eq(w.writes, [], 'opening the app writes nothing');
    await shot(page, `home-${width}`);
  });
  scenario(`sections and settings ${width}`, async start => {
    const { page } = await start({ width }); await ready(page);
    for (const [p, label] of [['books', 'Books'], ['films', 'Films'], ['tv', 'TV'], ['music', 'Music'], ['games', 'Games']]) {
      await page.click((width === 390 ? '.tiles' : '.rail') + ` a[href="#/${p}"]`); await page.waitForSelector('.strip');
      eq(await text(page, 'h1'), [label], label + ' heading'); eq((await text(page, '.counts dd'))[0], COUNTS[label], label + ' count'); ok(await sideways(page) <= 0, label + ' sideways');
      if (p === 'films') { eq(await text(page, '.counts dt'), ['In all', 'Watchlist', 'Watched'], 'film statuses'); await shot(page, `films-${width}`); }
      await page.click(width === 390 ? '.topbar a' : '.brand'); await page.waitForSelector('.now');
    }
    await page.click(width === 390 ? '.topbar a[href="#/settings"]' : '.foot a'); ok(await sideways(page) <= 0, 'settings sideways'); await shot(page, `settings-${width}`);
  });
  scenario(`sign-in page ${width}`, async start => { const { page } = await start({ width, signedIn: false }); await page.waitForSelector('#sign form'); ok(await sideways(page) <= 0, 'sign-in sideways'); await shot(page, `signin-${width}`); });
}

scenario('sign in with a code', async start => {
  const { page, w } = await start({ signedIn: false });
  ok(!(await page.locator('#app').isVisible()), 'signed out: no app'); eq(w.calls, [], 'signed out: nothing asked for');
  await page.click('text=Email me a code'); eq(await text(page, '.msg'), ['Type your email address first.'], 'needs an email');
  await page.fill('[name=email]', 'other@example.test'); await page.click('text=Email me a code'); await page.waitForSelector('text=doesn\'t have an account');
  await page.fill('[name=email]', 'me@example.test'); await page.click('text=Email me a code'); await page.waitForSelector('[name=code]');
  eq(w.otp, { email: 'me@example.test', create_user: false }, 'never makes an account'); eq(w.redirect, base, 'the link comes back here'); ok(await page.locator('#resend').isDisabled(), 'resend waits');
  await page.fill('[name=code]', '999999'); await page.press('[name=code]', 'Enter'); await page.waitForSelector('text=isn\'t right');
  await page.fill('[name=code]', '123 456'); await page.press('[name=code]', 'Enter'); await ready(page);
  const s = await page.evaluate(() => JSON.parse(localStorage.getItem('jcm-sb-session'))); eq(Object.keys(s), ['at', 'rt', 'exp', 'email'], 'the shared session shape'); eq(s.email, 'me@example.test', 'session email');
});
scenario('sign in with a password, then out', async start => {
  const { page, w } = await start({ signedIn: false }); await page.click('text=Use a password instead');
  await page.fill('[name=email]', 'me@example.test'); await page.fill('[name=password]', 'no'); await page.click('button[type=submit]'); await page.waitForSelector('text=didn\'t match');
  await page.fill('[name=password]', 'pw'); await page.click('button[type=submit]'); await ready(page);
  await page.click('.foot a'); await page.click('text=Sign out'); await page.waitForSelector('#sign form');
  ok(!(await page.content()).includes('Piranesi'), 'nothing left on the page'); eq(await page.evaluate(() => localStorage.getItem('jcm-sb-session')), null, 'session gone'); ok(w.calls.some(c => c.includes('logout')), 'told Supabase');
});
scenario('sign out while loading', async start => {
  const w = makeFake(); w.delay = 700; const { page } = await start({ w, hash: '#/settings' }); await page.click('text=Sign out'); await page.waitForTimeout(1800);
  ok(await page.locator('#sign form').isVisible() && !(await page.locator('#app').isVisible()), 'late data doesn\'t reopen the app');
});
scenario('email link', async start => {
  const w = makeFake(), s = w.session(); const { page } = await start({ w, signedIn: false, hash: `#access_token=${s.access_token}&refresh_token=${s.refresh_token}&expires_in=3600` }); await ready(page); ok(!page.url().includes('access_token'), 'token taken out of the address');
});
scenario('expired link', async start => { const { page } = await start({ signedIn: false, hash: '#error=x&error_description=Email+link+is+invalid' }); await page.waitForSelector('text=Email link is invalid'); });
scenario('expired session refreshes once', async start => { const { page, w } = await start({ expired: true }); await ready(page); eq(w.calls.filter(c => c.includes('refresh_token')).length, 1, 'one refresh'); });
scenario('dead session', async start => { const w = makeFake(); const { page } = await start({ w, expired: true, hash: '' }); await ready(page); w.good.clear(); w.rt = 'x'; await page.click('.foot a'); await page.click('#dlBtn'); await page.waitForSelector('text=You\'ve been signed out'); });
scenario('hub not exposed', async start => { const w = makeFake(); w.exposed = false; const { page } = await start({ w }); await page.waitForSelector('text=Exposed schemas'); });
scenario('offline, then back', async start => { const w = makeFake(); w.offline = true; const { page } = await start({ w }); await page.waitForSelector('text=Couldn\'t reach Supabase'); w.offline = false; await page.click('button:has-text("Try again")'); await ready(page); });
scenario('missing rows are an error, not a smaller count', async start => { const w = makeFake(); w.short = 'works'; const { page } = await start({ w }); await page.waitForSelector('text=rows of works arrived'); ok(!(await page.locator('.now').count()), 'no partial numbers'); });
scenario('empty account', async start => { const { page } = await start({ w: makeFake({ db: Object.fromEntries(TABLES.map(t => [t, []])) }) }); await page.waitForSelector('text=nothing here for this account'); eq(await text(page, '.pagehead a'), ['Last download: never'], 'never downloaded'); await page.click('.foot a'); await page.click('#dlBtn'); await page.waitForSelector('text=No file was made'); });

const lum = c => { const v = c.match(/[\d.]+/g).slice(0, 3).map(x => { x /= 255; return x <= .04045 ? x / 12.92 : ((x + .055) / 1.055) ** 2.4; }); return .2126 * v[0] + .7152 * v[1] + .0722 * v[2]; };
const contrast = (a, b) => { const [x, y] = [lum(a), lum(b)].sort((m, n) => n - m); return (x + .05) / (y + .05); };
scenario('themes', async start => {
  const { page } = await start({ hash: '#/settings' }); await page.waitForSelector('.navlink small'); const bgs = new Set();
  for (const t of ['Ink', 'Slate', 'Ember', 'Snug']) {
    await page.click(`.themes label:has-text("${t}")`); eq(await text(page, '.themes label small'), ['Snug', 'Ink', 'Slate', 'Ember'].map(x => x === t ? 'In use' : ''), t + ' marked');
    await page.waitForTimeout(250);
    const c = await page.evaluate(() => { const p = document.createElement('i'); document.body.append(p); const get = v => { p.style.color = `var(--${v})`; return getComputedStyle(p).color; }; const o = {}; for (const k of ['bg', 'fg', 'muted', 'soft', 'surface', 'raise', 'current', 'railfg', 'railmuted', 'btn', 'btnfg', 'btnhover', 'field', 'accent', 'book', 'film', 'tv', 'album', 'game']) o[k] = get(k); p.remove(); return o; });
    bgs.add(c.bg); for (const [f, b] of [['fg', 'bg'], ['muted', 'bg'], ['soft', 'bg'], ['railfg', 'raise'], ['railmuted', 'raise'], ['railmuted', 'surface'], ['railfg', 'current'], ['btnfg', 'btn'], ['btnfg', 'btnhover'], ['fg', 'field'], ['book', 'bg'], ['film', 'bg'], ['tv', 'bg'], ['album', 'bg'], ['game', 'bg']]) ok(contrast(c[f], c[b]) >= 4.5, `${t}: ${f} on ${b} reads`, contrast(c[f], c[b]).toFixed(2));
    if (SHOTS) { await page.evaluate(() => { location.hash = '#/'; }); await page.waitForSelector('.now'); await shot(page, 'theme-' + t.toLowerCase()); await page.evaluate(() => { location.hash = '#/settings'; }); await page.waitForSelector('.themes'); }
  }
  eq(bgs.size, 4, 'four different backgrounds');
  await page.click('.themes label:has-text("Ember")'); await page.reload(); await page.waitForSelector('.themes');
  eq(await page.evaluate(() => [document.documentElement.dataset.theme, getComputedStyle(document.body).backgroundColor, document.querySelector('meta[name=theme-color]').content]), ['ember', 'rgb(34, 22, 15)', '#22160f'], 'theme kept after a reload');
});

for (const width of [390, 1280]) scenario(`download ${width}`, async start => {
  const { page, w } = await start({ width, hash: '#/settings' }); await page.waitForSelector('text=3 months ago');
  const [d] = await Promise.all([page.waitForEvent('download'), page.click('#dlBtn')]); const file = path.join(out, `download-${width}.xlsx`); await d.saveAs(file);
  eq(d.suggestedFilename(), 'Entertainment Hub 2026-12-23.xlsx', 'file name'); await page.waitForSelector('text=Downloaded: 2,314 titles'); ok(await page.locator('#dlAgain').isVisible(), 'a second way to save it');
  eq(w.writes.length, 1, 'one write'); eq([w.writes[0].url, w.writes[0].body.key, w.writes[0].prefer], ['/rest/v1/settings?on_conflict=user_id,key', 'lastDownload', 'resolution=merge-duplicates,return=minimal'], 'only the date is saved');
  await page.click(width === 390 ? '.topbar a' : '.brand'); await page.waitForSelector('.now'); eq(await text(page, '.pagehead a'), ['Last download: today'], 'Home says today');
  if (width === 390) return;
  const wb = XLSX.read(fs.readFileSync(file)), db = sample(), rows = n => XLSX.utils.sheet_to_json(wb.Sheets[n], { raw: true, defval: null }), one = (n, t) => rows(n).find(r => r.Title === t), serial = s => Date.parse(s + 'T00:00:00Z') / 864e5 + 25569;
  eq(wb.SheetNames.slice(0, 5), ['About', 'Books', 'Book reads', 'Reading log', 'Films'], 'section tabs first');
  for (const t of TABLES) if (db[t].length) eq(rows('hub ' + t).length, db[t].length, `every row of ${t}`);
  const archive = { Films: ['Old id(s)', 'Title', 'Year', 'Status', 'Tier', 'Tier order', 'Rating', 'Old rating', 'Last watched', 'How watched', 'Favourite on', 'Director', 'Stars', 'Cinematographer', 'Genre', 'Release state', 'Release (as typed)', "Can't find it", 'Owned', 'Want to buy', 'Why', 'Notes'],
    TV: ['Old id', 'Title', 'Year', 'Status', 'Tier', 'Rating', 'Season on', 'Started', 'Finished', 'How watched', 'Favourite on', 'Genre', 'Stars', 'Based on', 'Source title', 'Release state', 'Release (as typed)', 'Owned', 'Want to buy', 'Why', 'Notes'],
    Games: ['Old id', 'Title', 'Year', 'Status', 'Tier', 'Tier order', 'Score', 'Old rating', 'Hooked', 'From memory', 'Console', 'Started', 'Finished', 'Hours', 'Genre', 'Release state', 'Owned', 'Want to buy', 'Subscription', 'Why', 'Notes'],
    Albums: ['Old id', 'Title', 'Artist', 'Year', 'Release date', 'Status', 'Rating', 'Genre', 'Owned', 'Want on vinyl', 'Want stage', 'Buy link', 'Shop', 'Listened on', 'Favourite on', 'Added', 'Release state', 'Why', 'Notes'] };
  for (const [n, head] of Object.entries(archive)) eq(XLSX.utils.sheet_to_json(wb.Sheets[n], { header: 1 })[0].slice(0, head.length), head, n + ': the archive\'s columns');
  const f = one('Films', 'Dune: Part Two'); eq([f.Rating, f['Last watched'], f['How watched'], f.Director, f.Owned, f.Tags], [10, serial('2026-12-21'), 'Plex', 'Denis Villeneuve', 'Yes', 'Desert'], 'a film row');
  const p = one('Books', 'Piranesi'); eq([p.Page, p['Times finished'], p['Owned as'], p['Lent to'], p.Finished], [68, 1, 'Kobo, Physical', 'Sam', serial('2021-01-09')], 'a book row'); ok(p.Notes.length <= 32767 && p.Notes.endsWith('[cut: too long]'), 'long text cut'); ok(XLSX.utils.sheet_to_csv(wb.Sheets.About).includes('Books, row 2, Notes'), 'and listed in About');
  const t = one('TV', 'Slow Burn'); eq([t['Season on'], t.Started], [2, serial('2026-12-01')], 'a TV row'); eq(rows('Seasons watched').length, 2, 'seasons'); eq(rows('Episode log')[0].Episode, 3, 'episode log'); eq(rows('Hours log')[0]['Running total (hours)'], 41, 'hours log');
  const g = one('Games', 'Gran Turismo 7'); eq([g.Score, g.Hooked, g.Console, g.Hours, g.Owned, g.Subscription], [90, 'Yes', 'PS5', 41, null, 'Yes'], 'a game row');
  const a = one('Albums', 'Frogstomp'); eq([a.Artist, a.Owned, a['Want on vinyl'], a['Listened on']], ['Silverchair', 'CD', 'Yes', 'Streaming'], 'an album row'); eq(rows('Members')[0].Other, 'Daniel Johns', 'band members');
  const cell = Object.values(wb.Sheets.Books).find(c => String(c.v).startsWith('=HYPER')); ok(cell && cell.t === 's' && !cell.f, 'a title starting with = stays text'); eq(rows('Reading log')[0].Title, 'A lost book', 'log rows with no book kept');
});
scenario('download fails cleanly', async start => { const { page, w } = await start({ hash: '#/settings', noXlsx: true }); await page.click('#dlBtn'); await page.waitForSelector('text=No file was made'); eq(w.writes, [], 'and the date isn\'t touched'); ok(await page.locator('#dlBtn').isEnabled(), 'can try again'); });
scenario('download refuses missing rows', async start => { const w = makeFake(); const { page } = await start({ w, hash: '#/settings' }); await page.waitForSelector('text=3 months ago'); w.short = 'entries'; await page.click('#dlBtn'); await page.waitForSelector('text=rows of entries arrived'); eq(w.writes, [], 'date not touched'); });

await Promise.all([1, 2, 3, 4].map(async () => { while (jobs.length) await jobs.shift()(); }));

// The built page and its files
const app = fs.readFileSync(path.join(root, 'app.html'), 'utf8'), index = fs.readFileSync(path.join(root, 'index.html'), 'utf8');
ok(index.endsWith(app), 'index.html is built from this app.html'); for (const i of ['favicon-32', 'apple-touch-icon', 'icon-192', 'icon-512']) ok(fs.existsSync(path.join(root, `icons/${i}.png`)), i);
await browser.close(); server.close();
console.log(`${pass} passed, ${bad} failed`); process.exit(bad ? 1 : 0);
