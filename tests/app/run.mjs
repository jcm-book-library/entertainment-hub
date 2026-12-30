// Headless checks of the app against a fake Supabase, at 390 and 1280 px.  bash tests/app/run.sh
import http from 'node:http'; import fs from 'node:fs'; import path from 'node:path';
import { createRequire } from 'node:module'; import { execFileSync } from 'node:child_process'; import { fileURLToPath } from 'node:url';
import { makeFake, sample, TABLES, TODAY } from './fake.mjs'; import { KEYS } from '../lookup/sources.mjs';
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
  let s; try { await fn(async o => (s = await open(o))); } catch (e) { ok(false, name, e.message.split('\n').slice(0, 14).join(' | ') + (s ? '\n   page: ' + (await s.page.locator('body').innerText().catch(() => '')).slice(-500) : '')); }
  if (s) { eq(s.w.errors, [], name + ': no page errors'); await s.ctx.close(); }
}
const ready = page => page.waitForSelector('.now');
const COUNTS = { Books: '3', Films: '2,303', TV: '2', Music: '2', Games: '2' };   // Removed and list-only titles left out

for (const width of [390, 1280]) {
  scenario(`home ${width}`, async start => {
    const { page, w } = await start({ width }); await ready(page);
    eq(await text(page, 'h1'), ['Wednesday 23 December'], 'the date');
    if (width === 390) { ok(!(await page.locator('.rail').isVisible()), 'no menu on the phone'); eq(await text(page, '.tiles li'), Object.entries(COUNTS).map(([a, b]) => `${a.toUpperCase()} ${b}`), 'phone tiles'); }
    else eq(await text(page, '.rail .navlink'), ['Home', ...Object.entries(COUNTS).map(([a, b]) => `${a} ${b}`), 'Goals', 'Settings'], 'menu counts');
    const now = (await text(page, '.now li .txt')).map(x => x.toLowerCase());
    eq(now, ['book piranesi page 68 of 272 25%', 'tv slow burn season 2', 'game gran turismo 7 41 h · story 49 h'], 'in progress');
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
      eq(await text(page, 'h1'), [label], label + ' heading'); await page.waitForSelector('#results'); eq((await text(page, '#results h2 small'))[0], COUNTS[label], label + ' count'); ok(await sideways(page) <= 0, label + ' sideways');
      
      await page.click(width === 390 ? '.topbar a' : '.brand'); await page.waitForSelector('.now');
    }
    await page.click(width === 390 ? '.topbar a[href="#/settings"]' : '.foot a[href="#/settings"]'); ok(await sideways(page) <= 0, 'settings sideways'); await shot(page, `settings-${width}`);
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
  await page.click('.foot a[href="#/settings"]'); await page.click('text=Sign out'); await page.waitForSelector('#sign form');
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
scenario('dead session', async start => { const w = makeFake(); const { page } = await start({ w, expired: true, hash: '' }); await ready(page); await page.click('.foot a[href="#/settings"]'); await page.waitForSelector('[aria-label="Weekly refresh"] >> text=are checked'); w.good.clear(); w.rt = 'x'; await page.click('#dlBtn'); await page.waitForSelector('text=You\'ve been signed out'); });
scenario('dead session, found on opening Settings', async start => { const w = makeFake(); const { page } = await start({ w }); await ready(page); w.good.clear(); w.rt = 'x'; await page.click('.foot a[href="#/settings"]'); await page.waitForSelector('text=You\'ve been signed out'); });
scenario('hub not exposed', async start => { const w = makeFake(); w.exposed = false; const { page } = await start({ w }); await page.waitForSelector('text=Exposed schemas'); });
scenario('offline, then back', async start => { const w = makeFake(); w.offline = true; const { page } = await start({ w }); await page.waitForSelector('text=Couldn\'t reach Supabase'); w.offline = false; await page.click('button:has-text("Try again")'); await ready(page); });
scenario('missing rows are an error, not a smaller count', async start => { const w = makeFake(); w.short = 'works'; const { page } = await start({ w }); await page.waitForSelector('text=rows of works arrived'); ok(!(await page.locator('.now').count()), 'no partial numbers'); });
scenario('empty account', async start => { const { page } = await start({ w: makeFake({ db: Object.fromEntries(TABLES.map(t => [t, []])) }) }); await page.waitForSelector('text=nothing here for this account'); eq(await text(page, '.pagehead a'), ['Last download: never'], 'never downloaded'); await page.click('.foot a[href="#/settings"]'); await page.click('#dlBtn'); await page.waitForSelector('text=No file was made'); });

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
    Games: ['Old id', 'Title', 'Year', 'Status', 'Tier', 'Tier order', 'Score', 'Old rating', 'Hooked', 'From memory', 'Console', 'Started', 'Finished', 'Hours', 'Progress %', 'Genre', 'Release state', 'Owned', 'Want to buy', 'Subscription', 'Why', 'Notes'],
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

// Books: the section page, a book's page and logging, on a bigger made-up shelf
const shelf = () => makeFake({ db: sample({ books: true }) });
const rowOf = (w, t, title) => { const wk = w.db.works.find(x => x.title === title), en = w.db.entries.find(x => x.work === wk.row_id); return t === 'works' ? wk : t === 'entries' ? en : w.db[t].filter(x => x.entry === en.row_id); };
const inBooks = async (start, o = {}) => { const s = await start({ w: shelf(), hash: '#/books', ...o }); await s.page.waitForSelector(o.at || '#results'); return s; };
const line = (page, title) => page.locator('.rn', { hasText: title });
const said = (page, t) => page.waitForSelector(`#toast :text("${t}")`);
const openBook = async (page, title) => { await page.fill('.search input', title); await page.click(`#results a:has-text("${title}")`); await page.waitForSelector('.halves'); };
const tap = (page, label) => page.click(`.field:has(.fl:text-is("${label}")) .val`);
for (const width of [390, 1280]) scenario(`books: the whole job ${width}`, async start => {
  const { page, w } = await start({ width, w: shelf() }); await ready(page);
  await page.click((width === 390 ? '.tiles' : '.rail') + ' a[href="#/books"]'); await page.waitForSelector('#results');
  ok(await sideways(page) <= 0, 'books sideways'); await shot(page, `books-${width}`); eq(w.writes, [], 'opening writes nothing');
  await page.fill('.search input', 'doomsday carl'); eq(await text(page, '#results .pt'), ['Carl\'s Doomsday Scenario'], 'search finds it, words in any order'); ok(!(await page.locator('#secTop').isVisible()), 'results come straight under the search'); eq(await page.evaluate(() => document.activeElement.type), 'search', 'still typing in the box');
  await page.click('#results a'); await page.waitForSelector('.halves'); eq(await text(page, 'h1'), ['Carl\'s Doomsday Scenario'], 'opens the book'); eq(await page.title(), 'Carl\'s Doomsday Scenario · Entertainment Hub', 'tab title'); ok(await sideways(page) <= 0, 'book sideways'); await shot(page, `book-${width}`);
  await tap(page, 'Pages'); await page.fill('.fe input', '370'); await page.press('.fe input', 'Enter'); await said(page, 'Pages saved');
  const wk = rowOf(w, 'works', 'Carl\'s Doomsday Scenario'); eq([wk.pages, wk.locked], [370, ['pages']], 'saved, and marked as mine'); ok((await text(page, '.facts'))[0].includes('370 pages'), 'the page shows it'); eq(await page.evaluate(() => document.activeElement.getAttribute('data-f')), 'works:pages', 'back on the line I tapped');
  await page.click('#toast button:has-text("Undo")'); await said(page, 'Undone'); eq([rowOf(w, 'works', 'Carl\'s Doomsday Scenario').pages, rowOf(w, 'works', 'Carl\'s Doomsday Scenario').locked], [364, []], 'undo puts both back');
  await page.click('.strip a'); await page.waitForSelector('#results'); eq(await page.inputValue('.search input'), 'doomsday carl', 'back to the same search'); await page.fill('.search input', '');
  const row = line(page, 'Masquerade'); await row.locator('input').fill('244'); await row.locator('button').click(); await said(page, 'Logged 24 pages');
  const rd = rowOf(w, 'reads', 'The Butcher\'s Masquerade')[0]; eq(rd.current, 244, 'page moved'); const l = w.db.log[w.db.log.length - 1]; eq([l.date, l.read, l.amount, l.unit, l.reached, l.logged_at, l.source], ['2026-12-23', rd.row_id, 24, 'pages', 244, '2026-12-23T09:00:00', 'app'], 'the log row');
  eq(w.writes[w.writes.length - 1].save.length, 2, 'page and log in one save'); ok((await row.innerText()).includes('page 244 of 708'), 'the line shows it'); eq(await row.locator('input').inputValue(), '', 'box cleared'); ok(await sideways(page) <= 0, 'still no sideways'); await page.click(width === 390 ? '.topbar a' : '.brand'); await page.waitForSelector('.now'); ok((await text(page, '.now')).join().includes('Page 244 of 708'), 'Home agrees');
});
scenario('books: reading now numbers', async start => {
  const { page } = await inBooks(start);
  const nums = async t => { const r = line(page, t); return (await r.locator('.fig').allInnerTexts()).map(x => x.trim()); };
  eq(await nums('Masquerade'), ['488', '37', 'Wed 6 Jan'], 'new book: pages over days since started');       // 220 / 6 days; 488 / 36.7 = 14 days
  eq(await nums('Long Haul'), ['300', '10', 'Fri 22 Jan'], 'long read: last 14 days, by page reached, not Kobo\'s totals');   // (300 - 160) / 14
  eq(await nums('Piranesi'), ['204', '5', 'Wed 3 Feb'], 'a third'); eq(await line(page, 'Long Haul').locator('.bars').getAttribute('aria-label'), '570 pages in the last 14 days', 'bars leave out deleted entries');
  eq((await text(page, '#secTop section:nth-of-type(3) li a'))[0], '=HYPERLINK("http://x","<b>Tricky</b>")', 'recently finished, newest first');
});
scenario('books: logging rules', async start => {
  const { page, w } = await inBooks(start); const row = line(page, 'Long Haul'), log = async v => { await row.locator('input').fill(v); await row.locator('input').press('Enter'); }, read = () => rowOf(w, 'reads', 'Long Haul')[0], logs = () => w.db.log.filter(l => l.read === read().row_id);
  await log('abc'); await page.waitForSelector('text=Type the page you\'re on.'); await log('601'); await page.waitForSelector('text=This book has 600 pages'); eq(w.writes, [], 'nothing saved for a wrong page'); eq(await row.locator('input').inputValue(), '601', 'what I typed is kept');
  await log('300'); await said(page, 'already on page 300'); eq(w.writes, [], 'the same page logs nothing');
  await log('340'); await said(page, 'Logged 40 pages'); await log('330'); await said(page, 'back to page 330'); eq([read().current, logs().at(-1).amount, logs().at(-1).reached], [330, 30, 330], 'a slip is put right in the last entry');
  const before = JSON.stringify(logs()); await log('200'); await said(page, 'back to page 200'); eq([read().current, JSON.stringify(logs()) === before], [200, true], 'going back further leaves the log alone'); await page.click('#toast button:has-text("Undo")'); await said(page, 'Undone'); eq(read().current, 330, 'undo');
  ok(logs().every(l => l.amount >= 0), 'never negative pages');
  await log('600'); await page.waitForSelector('text=That\'s the last page'); await page.click('.ask .chip:text-is("4.5")'); await shot(page, 'books-finish'); await page.click('.ask button:text-is("Finished")'); await said(page, 'Long Haul: Finished');
  eq([read().status, read().finished, read().rating, rowOf(w, 'entries', 'Long Haul').status, rowOf(w, 'entries', 'Long Haul').rating], ['Finished', '2026-12-23', 4.5, 'Finished', 4.5], 'finished and rated together'); eq(await line(page, 'Long Haul').count(), 0, 'leaves Reading now'); eq((await text(page, '.recent a'))[0], 'Long Haul', 'joins recently finished');
  await page.click('#toast button:has-text("Undo")'); await said(page, 'Undone'); eq([read().status, read().finished, read().rating, rowOf(w, 'entries', 'Long Haul').rating], ['Reading', null, null, null], 'undo finish');
});
scenario('books: two devices and a lost answer', async start => {
  const { page, w } = await inBooks(start), row = line(page, 'Masquerade'), read = () => rowOf(w, 'reads', 'The Butcher\'s Masquerade')[0], n = w.db.log.length;
  read().current = 260; await row.locator('input').fill('250'); await row.locator('button').click(); await said(page, 'changed since you opened it'); eq([read().current, w.db.log.length], [260, n], 'the other device\'s page is safe'); await page.waitForSelector('text=page 260 of 708'); eq(await row.locator('input').inputValue(), '250', 'my number is kept');
  w.dropAnswer = true; await row.locator('input').fill('270'); await row.locator('button').click(); await said(page, 'may not have saved'); await page.waitForSelector('text=page 270 of 708'); await row.locator('button').click(); await said(page, 'already on page 270'); eq(w.db.log.length, n + 1, 'trying again never logs twice');
  w.delay = 200; await row.locator('input').fill('280'); await row.locator('button').dblclick(); await said(page, 'Logged 10 pages').catch(() => {}); await page.waitForTimeout(900); eq(w.db.log.length, n + 2, 'a double tap logs once');
});
scenario('books: 07 not run yet', async start => { const w = shelf(); w.noSave = true; const { page } = await inBooks(start, { w }); await line(page, 'Masquerade').locator('input').fill('230'); await line(page, 'Masquerade').locator('button').click(); await said(page, 'run 07-save.sql'); eq(rowOf(w, 'reads', 'The Butcher\'s Masquerade')[0].current, 220, 'nothing changed'); });
scenario('books: filters, sorts and list', async start => {
  const { page, w } = await inBooks(start); const count = async () => (await text(page, '#results h2 small'))[0];
  eq(await count(), '47', 'everything but Removed'); eq(await page.locator('.posters:not(.five) li').count(), 24, 'about 24'); await page.click('text=Show more'); eq(await page.locator('.posters:not(.five) li').count(), 47, 'show more');
  await page.click('.chip:text-is("Read")'); eq(await count(), '33', 'Read includes a book being re-read'); await page.selectOption('select', 'title'); eq((await text(page, '#results .pt'))[0], 'Carl\'s Doomsday Scenario', 'by title'); ok((await text(page, '#results .ps')).some(x => x.includes('2×')), 're-reads marked');
  await page.click('.chip:text-is("Reading list")'); eq(await count(), '11', 'reading list'); eq((await text(page, '#results .pt'))[0], 'Next Book', 'in my order'); await page.click('.chip:text-is("Owned")'); eq(await count(), '2', 'owned');
  await page.click('.chip:text-is("Series")'); eq(await text(page, '.group h3'), ['Dungeon Crawler Carl'], 'series heading'); eq(await text(page, '#results .pt'), ['Carl\'s Doomsday Scenario', 'The Butcher\'s Masquerade'], 'in series order');
  await page.click('.chip:text-is("All")'); await page.click('.chip:text-is("List")'); eq(await page.locator('.blist li').count(), 24, 'list'); ok(await sideways(page) <= 0, 'list sideways'); await page.fill('.search input', 'ENARD'); eq(await text(page, '.blist .bt'), ['Long Haul'], 'accents don\'t matter'); await page.fill('.search input', 'zzz'); await page.waitForSelector('text=Nothing here matches'); eq(w.writes, [], 'looking writes nothing');
});
scenario('books: status, rating and re-reads', async start => {
  const { page, w } = await inBooks(start); await openBook(page, 'Next Book'); const st = async v => { await tap(page, 'Status'); await page.click(`.field.on .chip:text-is("${v}")`); await said(page, 'Next Book: ' + v); }, en = () => rowOf(w, 'entries', 'Next Book'), rd = () => rowOf(w, 'reads', 'Next Book').map(r => [r.status, r.started, r.finished]);
  await st('Reading'); eq([en().status, en().tier, en().tier_order, rd()], ['Reading', null, null, [['Reading', '2026-12-23', null]]], 'starting a book starts a read and leaves the plan'); await page.click('#toast button:has-text("Undo")'); await said(page, 'Undone'); eq([en().status, en().tier, en().tier_order, rd()], ['To read', 'Next 10', 1, []], 'undo');
  await st('Reading'); await page.fill('.logform input', '12'); await page.press('.logform input', 'Enter'); await said(page, 'Logged 12 pages'); eq(await text(page, '.loglist li'), ['23 Dec 26 12 pages, to page 12'], 'log on the page');
  await st('Paused'); await st('Reading'); eq(rd().length, 1, 'pausing keeps the same read'); await st('DNF'); eq(rd(), [['DNF', '2026-12-23', '2026-12-23']], 'DNF closes it'); await st('Reading'); eq(rd().length, 2, 'going again is a new read');
  await page.click('.strip a'); await openBook(page, 'Doomsday'); await tap(page, 'My rating'); await page.click('.field.on .chip:text-is("3.5")'); await said(page, 'Rated 3.5'); eq([rowOf(w, 'entries', 'Carl\'s Doomsday Scenario').rating, rowOf(w, 'reads', 'Carl\'s Doomsday Scenario').map(r => r.rating)], [3.5, [4, 3.5]], 'my rating is the last read\'s');
  await page.click('[aria-label="Each read"] li:nth-child(2) .field:has-text("Rating") .val'); await page.click('.field.on .chip:text-is("2")'); await said(page, 'Rated 2'); eq([rowOf(w, 'entries', 'Carl\'s Doomsday Scenario').rating, rowOf(w, 'reads', 'Carl\'s Doomsday Scenario').map(r => r.rating)], [3.5, [2, 3.5]], 'an older read keeps its own');
});
scenario('books: the other details', async start => {
  const { page, w } = await inBooks(start); await openBook(page, 'Piranesi'); const en = () => rowOf(w, 'entries', 'Piranesi'), cp = () => rowOf(w, 'copies', 'Piranesi').map(c => [c.format, c.lent, c.lent_to]);
  await tap(page, 'Favourite'); await said(page, 'Favourite saved'); eq([en().favourite, en().favourite_on], [true, '2026-12-23'], 'favourite and its date');
  await tap(page, 'Why'); await page.fill('.fe textarea', '<img src=x onerror=alert(1)>'); await page.click('.fe .btn'); await said(page, 'Why saved'); eq(en().why, '<img src=x onerror=alert(1)>', 'text is text'); eq(await page.locator('.field img').count(), 0, 'never HTML');
  await tap(page, 'Copies'); await page.click('.field.on .chip:text-is("PDF")'); await said(page, 'PDF copy added'); await page.click('.field.on .chip:text-is("Physical")'); await said(page, 'Physical copy removed'); await page.click('#toast button:has-text("Undo")'); await said(page, 'Undone'); eq(cp(), [['Kobo', false, null], ['PDF', false, null], ['Physical', true, 'Sam']], 'undo brings the loan back too'); await page.click('.field.on >> text=Close');
  await tap(page, 'Lent to'); await page.fill('.fe input', ''); await page.click('.fe .btn'); await said(page, 'back home'); eq(cp()[2], ['Physical', false, null], 'returned');
  await tap(page, 'Tags'); await page.fill('.fe input', 'desert'); await page.press('.fe input', 'Enter'); await said(page, 'Tagged Desert'); eq(w.db.tags.length, 1, 'uses the tag I have'); await page.fill('.fe input', 'Houses'); await page.press('.fe input', 'Enter'); await said(page, 'Tagged Houses'); eq([w.db.tags.length, w.db.work_tags.filter(x => x.work === rowOf(w, 'works', 'Piranesi').row_id).length], [2, 2], 'a new tag'); await page.click('.field.on >> text=Cancel'); eq((await text(page, '.field:has(.fl:text-is("Tags")) .val'))[0], 'Desert, Houses', 'shown');
  await tap(page, 'Title'); await page.fill('.fe input', ' '); await page.click('.fe .btn'); await page.waitForSelector('text=Title can\'t be empty'); await page.press('.fe input', 'Escape'); eq(await page.locator('.fe').count(), 0, 'Escape cancels'); await tap(page, 'Year'); await page.fill('.fe input', 'soon'); await page.click('.fe .btn'); await page.waitForSelector('text=Type a number'); await page.fill('.fe input', '2020'); await page.click('.fe .btn'); eq(await page.locator('.fe').count(), 0, 'the same value just closes');
  await page.click('[aria-label="Each read"] li:nth-child(2) .field:has-text("Finished") .val'); await page.fill('.fe input', '2020-01-01'); await page.click('.fe .btn'); await page.waitForSelector('text=can\'t finish before it started'); await page.fill('.fe input', '2021-01-12'); await page.click('.fe .btn'); await said(page, 'Finished saved'); eq(rowOf(w, 'reads', 'Piranesi')[0].finished, '2021-01-12', 'a date put right');
});
scenario('books: opened straight from a link', async start => { const { page } = await start({ w: shelf(), hash: '#/books/1' }); await page.waitForSelector('.halves'); eq(await text(page, 'h1'), ['Piranesi'], 'the book'); await page.evaluate(() => { location.hash = '#/books/99999'; }); await page.waitForSelector('text=isn\'t in the hub'); });
scenario('books: back to the same place', async start => { const { page } = await inBooks(start, { width: 390 }); await page.click('text=Show more'); await page.locator('#results li').nth(40).scrollIntoViewIfNeeded(); await page.waitForTimeout(150); const y = await page.evaluate(() => scrollY); await page.locator('#results li a').nth(40).click(); await page.waitForSelector('.halves'); eq(await page.evaluate(() => scrollY), 0, 'a book opens at the top'); await page.goBack(); await page.waitForSelector('#results'); ok(Math.abs(await page.evaluate(() => scrollY) - y) < 5, 'same place in the list'); });
scenario('books: missing rows are an error', async start => { const w = shelf(); w.short = 'reads'; const { page } = await start({ w, hash: '#/books' }); await page.waitForSelector('text=rows of reads arrived'); eq(await page.locator('#results').count(), 0, 'no partial list'); w.short = null; await page.click('button:has-text("Try again")'); await page.waitForSelector('#results'); });
scenario('books: sizes in between', async start => { const { page } = await inBooks(start, { width: 1280 }); for (const width of [320, 768, 900, 1024, 1160]) { await page.setViewportSize({ width, height: 800 }); ok(await sideways(page) <= 0, 'books at ' + width); } await openBook(page, 'Masquerade'); for (const width of [320, 768, 1024]) { await page.setViewportSize({ width, height: 800 }); ok(await sideways(page) <= 0, 'a book at ' + width); } });


// Films, TV, Music and Games on the same layout
const media = () => makeFake({ db: sample({ more: true }) });
const inSec = async (start, p, o = {}) => { const s = await start({ w: media(), hash: '#/' + p, ...o }); await s.page.waitForSelector('#results'); return s; };
const openOne = async (page, title) => { await page.fill('.search input', title); await page.click(`#results a:has-text("${title}")`); await page.waitForSelector('.halves'); };
const undo = async page => { await page.click('#toast button:has-text("Undo")'); await said(page, 'Undone'); };
const picks = (page, v) => page.click(`.field.on .chip:text-is("${v}")`);
const WHOLE = [['films', 'Arrakis Nights', 'Genre', 'genre'], ['tv', 'Slow Burn', 'Genre', 'genre'], ['music', 'Frogstomp', 'Label', 'label'], ['games', 'Gran Turismo 7', 'Studio', 'studio']];
for (const width of [390, 1280]) for (const [p, title, label, k] of WHOLE) scenario(`more: ${p} the whole job ${width}`, async start => {
  const { page, w } = await start({ width, w: media() }); await ready(page); await page.click((width === 390 ? '.tiles' : '.rail') + ` a[href="#/${p}"]`); await page.waitForSelector('#results');
  ok(await sideways(page) <= 0, 'section sideways'); await shot(page, `${p}-${width}`); await page.click('.chip:text-is("List")'); ok(await sideways(page) <= 0, 'list sideways'); eq(w.writes, [], 'opening writes nothing');
  await page.fill('.search input', title.toLowerCase()); eq(await text(page, '#results .bt'), [title], 'search'); await page.click('#results a'); await page.waitForSelector('.halves'); eq(await text(page, 'h1'), [title], 'opens'); eq(await page.title(), title + ' · Entertainment Hub', 'tab title');
  ok(await sideways(page) <= 0, 'title sideways'); await shot(page, `${p}-title-${width}`);
  const old = rowOf(w, 'works', title)[k]; await tap(page, label); await page.fill('.fe input', 'New value'); await page.press('.fe input', 'Enter'); await said(page, label + ' saved'); eq([rowOf(w, 'works', title)[k], rowOf(w, 'works', title).locked], ['New value', [k]], 'saved and marked as mine'); await undo(page); eq([rowOf(w, 'works', title)[k], rowOf(w, 'works', title).locked], [old, []], 'undo');
  await page.click('.strip a'); await page.waitForSelector('#results'); eq([await page.inputValue('.search input'), await page.locator('.blist').count()], [title.toLowerCase(), 1], 'back to the same search and view');
});
scenario('more: films, viewings and ratings', async start => {
  const { page, w } = await inSec(start, 'films'); const t = 'Arrakis Nights', en = () => rowOf(w, 'entries', t), rd = () => rowOf(w, 'reads', t).map(r => [r.finished, r.how, r.rating]);
  eq((await text(page, '.recent li'))[0], '21 Dec 26 Dune: Part Two Plex 9.5 /10', 'recently watched'); eq(await text(page, '#secTop .pt'), ['Too Far Off', 'Boxing Day Film'], 'Next 10 in order'); eq((await text(page, '#secTop .ps'))[1], 'Can\'t find it', 'can\'t find it shown');
  await openOne(page, t); ok((await text(page, '.facts'))[0].startsWith('Directed by Ana Énard · 2021 · Drama'), 'facts'); eq(await page.getAttribute('.facts a:has-text("IMDb")', 'href'), 'https://www.imdb.com/title/tt42/', 'IMDb link'); eq(await text(page, '.stats dd'), ['6/10', '7.1/10', '1 time'], 'figures'); eq(await text(page, '[aria-label="Credits"] .field'), ['Starring Zendaya'], 'credits'); ok((await text(page, '.field')).includes('Old rating 8'), 'old rating');
  await tap(page, 'My rating'); await picks(page, '5'); await said(page, 'Rated 5'); eq([en().rating, rd()[0][2]], [5, 8], 'a reviewed film keeps its viewing\'s own rating'); await undo(page); w.writes.length = 0;
  await page.click('text=Log a viewing'); await page.fill('.ask input', '2027-01-01'); await page.click('text=Save viewing'); await page.waitForSelector('text=Pick a day up to today'); eq(w.writes, [], 'no future viewing'); await page.fill('.ask input', '2026-12-22'); await page.click('.ask .chip:text-is("Plane")'); await page.click('.ask .chip:text-is("7")'); await shot(page, 'film-viewing'); await page.click('text=Save viewing'); await said(page, 'viewing logged');
  eq([rd(), en().rating, en().status], [[[null, null, 8], ['2026-12-22', 'Plane', 7]], 7, 'Watched'], 'a rewatch is its own line, and my rating follows it'); await undo(page); eq([rd().length, en().rating], [1, 6], 'undo');
  await page.click('text=Log a viewing'); await page.fill('.ask input', ''); await page.click('text=Save viewing'); await said(page, 'viewing logged'); eq([rd().at(-1), en().rating], [[null, null, null], 6], 'no date and no rating is fine');
  await page.click('.strip a'); await openOne(page, 'Too Far Off'); await page.click('text=Log a viewing'); await page.click('text=Save viewing'); await said(page, 'viewing logged'); const e2 = rowOf(w, 'entries', 'Too Far Off'); eq([e2.status, e2.tier, e2.tier_order, rowOf(w, 'reads', 'Too Far Off')[0].finished], ['Watched', null, null, '2026-12-23'], 'watching it takes it off the list');
  await tap(page, 'IMDb'); await page.fill('.fe input', 'nope'); await page.click('.fe .btn'); await page.waitForSelector('text=Paste the IMDb link'); await page.fill('.fe input', 'https://www.imdb.com/title/tt0816692/?ref_=x'); await page.click('.fe .btn'); await said(page, 'IMDb saved'); eq(rowOf(w, 'works', 'Too Far Off').imdb, 'tt0816692', 'the id from a pasted link');
  await tap(page, 'Release date'); await page.fill('.fe input', '2027-04-02'); await page.click('.fe .btn'); await said(page, 'Release date saved'); ok((await text(page, '.field')).includes('Release date 2 Apr 2027'), 'date shown in full');
});
scenario('more: copies', async start => {
  const { page, w } = await inSec(start, 'films'); await openOne(page, 'Arrakis Nights'); const cp = () => rowOf(w, 'copies', 'Arrakis Nights').map(c => [c.format, c.wanted]);
  await tap(page, 'Copies'); await picks(page, 'DVD'); await said(page, 'Your copy is DVD'); eq(cp(), [['DVD', false]], 'naming the copy that came without a format, not adding one'); await picks(page, 'Blu-ray'); await said(page, 'Blu-ray copy added'); await picks(page, 'DVD'); await said(page, 'DVD copy removed'); await undo(page); eq(cp().map(c => c[0]).sort(), ['Blu-ray', 'DVD'], 'undo'); await page.click('.field.on >> text=Close');
  await tap(page, 'Want to buy'); await picks(page, '4K'); await said(page, 'Want to buy: 4K'); eq(cp().find(c => c[0] === '4K'), ['4K', true], 'wanted'); await page.click('.field.on >> text=Close'); await tap(page, 'Copies'); await picks(page, '4K'); await said(page, '4K copy added'); eq(cp().filter(c => c[0] === '4K'), [['4K', false]], 'bought: the wanted one becomes mine'); await page.click('.field.on >> text=Close');
  await tap(page, 'Lent to'); await page.fill('.fe input', 'Sam'); await page.click('.fe .btn'); await said(page, 'Lent to Sam'); await page.click('.strip a'); await page.fill('.search input', ''); await page.click('.chip:text-is("Owned")'); eq((await text(page, '#results h2 small'))[0], '2', 'owned');
});
scenario('more: tv seasons', async start => {
  const { page, w } = await inSec(start, 'tv'); const t = 'Slow Burn', en = () => rowOf(w, 'entries', t), rd = () => rowOf(w, 'reads', t).map(r => [r.season, r.status, r.finished, r.close, r.rating]);
  eq(await text(page, '[aria-label="Coming up"] li'), ['26 Dec 26 Slow Burn Next episode or season 3 days'], 'coming up'); ok((await text(page, '.now .sub'))[0].startsWith('Season 2 · since 1 Dec 26'), 'the season I\'m on');
  ok((await text(page, '#results .ps')).includes('Finished · 2 seasons'), 'seasons, not times'); await page.click('text=Finish season 2'); await page.click('.ask .chip:text-is("Steady")'); await page.fill('.ask input', '11'); await page.click('text=Pause the show'); await page.waitForSelector('text=Type a score from 0 to 10'); eq(w.writes, [], 'no score over 10'); await page.fill('.ask input', '9.25'); await shot(page, 'tv-finish'); await page.click('.ask >> text=Start season 3'); await said(page, 'season 2 finished');
  eq([rd(), en().status, en().rating], [[[1, 'Finished', '2026-01-10', 'Binged', 8.4], [2, 'Finished', '2026-12-23', 'Steady', 9.25], [3, 'Reading', null, null, null]], 'Watching', 8], 'on to the next; my score is left alone'); await undo(page); eq(rd().length, 2, 'undo');
  await openOne(page, t); eq(await text(page, '[aria-label="Old episode log"] li'), ['2 Dec 26 Season 2, episode 3'], 'old episodes'); eq(await page.locator('text=Log episode').count(), 0, 'seasons only'); await page.click('text=Make 8.4 my score'); await said(page, 'Rated 8.4'); eq([en().rating, rd()[0][4]], [8.4, 8.4], 'the average');
  await tap(page, 'My rating'); await page.fill('.fe input', '7.5'); await page.press('.fe input', 'Enter'); await said(page, 'Rated 7.5'); eq([en().rating, rd().map(r => r[4])], [7.5, [8.4, null]], 'my score never changes a season\'s');
  await page.click('text=Finish season 2'); await page.click('text=Pause the show'); await said(page, 'season 2 finished'); eq([en().status, rd().length], ['Paused', 2], 'paused between seasons'); await page.click('text=Start season 3'); await said(page, 'Watching'); eq([en().status, rd().at(-1).slice(0, 2)], ['Watching', [3, 'Reading']], 'and on');
  await page.click('.strip a'); await openOne(page, 'Done Show'); await tap(page, 'Status'); await picks(page, 'Paused'); await said(page, 'Paused'); await tap(page, 'Status'); await picks(page, 'Finished'); await said(page, 'Done Show: Finished'); eq(rowOf(w, 'reads', 'Done Show').length, 2, 'finishing a show adds no made-up season');
  await page.click('.strip a'); await openOne(page, 'Fresh Show'); await page.click('text=Start season 1'); await said(page, 'Watching'); eq(rowOf(w, 'reads', 'Fresh Show').map(r => [r.season, r.started]), [[1, '2026-12-23']], 'season 1');
  await page.click('[aria-label="Seasons"] .field:has-text("Season") .val >> nth=0'); await page.fill('.fe input', '4'); await page.click('.fe .btn'); await said(page, 'Season saved'); eq(rowOf(w, 'reads', 'Fresh Show')[0].season, 4, 'a season put right');
});
scenario('more: music', async start => {
  const { page, w } = await inSec(start, 'music'); eq(await text(page, '#secTop .pt'), ['Dune Score'], 'listening queue'); for (const [f, n] of [['Queue', '1'], ['Listened', '1'], ['Want', '2'], ['Owned', '1'], ['Vinyl', '0'], ['Soundtracks', '1']]) { await page.click(`.chip:text-is("${f}")`); eq((await text(page, '#results h2 small'))[0], n, f); } await page.click('.chip:text-is("All")');
  await openOne(page, 'Dune Score'); await page.click('text=Log a listen'); await page.click('.ask .chip:text-is("Vinyl")'); await page.click('text=Save listen'); await said(page, 'listen logged'); eq([rowOf(w, 'entries', 'Dune Score').status, rowOf(w, 'reads', 'Dune Score').map(r => [r.finished, r.how])], ['Listened', [['2026-12-23', 'Vinyl']]], 'listened');
  await tap(page, 'My rating'); await picks(page, '9.5'); await said(page, 'Rated 9.5 out of 10'); eq([rowOf(w, 'entries', 'Dune Score').rating, rowOf(w, 'reads', 'Dune Score')[0].rating], [9.5, 9.5], 'half points'); await page.click('.strip a'); await page.fill('.search input', ''); eq(await text(page, '.recent li'), ['23 Dec 26 Dune Score Hans Zimmer · Vinyl 9.5 /10'], 'recently played');
});
scenario('more: games and hours', async start => {
  const { page, w } = await inSec(start, 'games'); const t = 'Gran Turismo 7', rd = () => rowOf(w, 'reads', t)[0], logs = () => w.db.log.filter(l => l.read === rd().row_id).map(l => [l.amount, l.reached]);
  const hrs = async v => { await page.fill('.logform [name=hours]', v); await page.press('.logform [name=hours]', 'Enter'); }; await hrs('lots'); await page.waitForSelector('text=Type the total hours'); eq(w.writes, [], 'not a number'); await hrs('41'); await said(page, 'already at 41 h');
  await hrs('43.5'); await said(page, '43.5 h'); eq([rd().hours, logs()], [43.5, [[0, 41], [2.5, 43.5]]], 'total and log'); eq(w.db.log.at(-1).unit, 'hours', 'in hours'); await hrs('43'); await said(page, '43 h'); eq([rd().hours, logs().at(-1)], [43, [2, 43]], 'a slip is put right'); await hrs('30'); await said(page, '30 h'); eq([rd().hours, logs().at(-1)], [30, [2, 43]], 'further back only moves the total'); await undo(page);
  await openOne(page, t); eq(await text(page, '[aria-label="Hours log"] li'), ['23 Dec 26 2 h, 43 h in all', '11 Nov 26 41 h in all'], 'hours log'); await tap(page, 'My rating'); await page.fill('.fe input', '101'); await page.click('.fe .btn'); await page.waitForSelector('text=whole number from 0 to 100'); await page.fill('.fe input', '95'); await page.click('.fe .btn'); await said(page, 'Rated 95 out of 100');
  await tap(page, 'Hooked'); await picks(page, 'No'); await said(page, 'Hooked saved'); eq(rowOf(w, 'entries', t).hooked, false, 'hooked'); await page.click('text=Finished it'); await said(page, 'Played'); eq([rd().status, rd().finished, rd().hours, rowOf(w, 'entries', t).status], ['Finished', '2026-12-23', 43, 'Played'], 'finished'); await tap(page, 'Completed it all'); await said(page, 'saved'); eq(rd().completionist, true, 'completionist');
  await page.click('.strip a'); await openOne(page, 'Astro Bot'); await page.click('text=Start playing'); await said(page, 'Playing'); eq([rowOf(w, 'reads', 'Astro Bot').map(r => [r.started, r.platform]), rowOf(w, 'entries', 'Astro Bot').tier], [[['2026-12-23', 'PS5']], null], 'on the console I own it for'); await hrs('2'); await said(page, '2 h'); eq(w.db.log.at(-1).amount, 2, 'first hours');
  await page.click('.strip a'); await page.fill('.search input', ''); await page.click('.chip:text-is("Owned")'); eq(await text(page, '#results .pt'), ['Astro Bot'], 'a subscription isn\'t owned');
});
scenario('more: games, progress as a %', async start => {
  const w = media(); rowOf(w, 'works', 'Gran Turismo 7').hours_complete = 120; const { page } = await inSec(start, 'games', { w }); const t = 'Gran Turismo 7', rd = () => rowOf(w, 'reads', t)[0], logs = () => w.db.log.filter(l => l.read === rd().row_id).length;
  const set = async (h, p) => { await page.fill('.logform [name=hours]', h); await page.fill('.logform [name=pct]', p); await page.press('.logform [name=pct]', 'Enter'); };
  ok((await text(page, '.now .sub'))[0].startsWith('41 h · story 49 h · everything 120 h'), 'hours are plain numbers'); eq(await page.locator('.now .ring').count(), 0, 'no %, no ring');
  for (const [h, p, say] of [['', '', 'how far through you are'], ['', '101', 'whole number from 0 to 100'], ['', '4.5', 'whole number from 0 to 100'], ['x', '50', 'Type the total hours']]) { await set(h, p); await page.waitForSelector('.logform .bad:has-text("' + say + '")'); } eq(w.writes, [], 'nothing saved from a slip');
  await set('', '45%'); await said(page, '45% through'); eq([rd().current, rd().hours, logs()], [45, 41, 1], 'only the % changes'); eq(await text(page, '.now .ring'), ['45%'], 'the ring is what I typed'); await shot(page, 'game-pct'); await undo(page); eq([rd().current, await page.locator('.now .ring').count()], [null, 0], 'undo');
  await set('44', '0'); await said(page, '44 h, 0% through'); eq([rd().current, rd().hours, logs()], [0, 44, 2], 'both at once'); eq(await text(page, '.now .ring'), ['0%'], '0% is a ring'); await set('44', '0'); await said(page, 'already at 44 h, 0% through');
  await openOne(page, t); eq(await text(page, '.stats dd'), ['90/100', '0%', '44 h', '49 h', '120 h'], 'figures'); await tap(page, 'Progress'); await page.fill('.fe input', '200'); await page.click('.fe .btn'); await page.waitForSelector('text=whole number from 0 to 100'); await page.fill('.fe input', '60'); await page.click('.fe .btn'); await said(page, 'Progress saved'); eq(rd().current, 60, 'on the playthrough');
  await tap(page, 'Progress'); await page.fill('.fe input', ''); await page.click('.fe .btn'); await said(page, 'Progress saved'); eq(rd().current, null, 'cleared');
});
const delBtn = (page, name) => page.click(`[data-f^="del"]:has-text("Delete ${name}") >> nth=0`), sure = (page, t) => page.click(`.delrow .btn:text-is("${t}")`), buttons = page => text(page, '.delrow .btn');
scenario('more: deleting a viewing', async start => {
  const { page, w } = await inSec(start, 'films'); const en = t => rowOf(w, 'entries', t), rd = t => rowOf(w, 'reads', t).map(r => [r.finished, r.how, r.rating]);
  let t = 'Dune: Part Two'; await openOne(page, t); await delBtn(page, 'this viewing'); await page.waitForSelector('text=Delete this viewing, 21 Dec 26?'); ok(await page.evaluate(() => document.activeElement.textContent === 'Cancel'), 'Cancel has the focus'); eq(await buttons(page), ['Delete'], 'seen twice, so the status holds'); await page.keyboard.press('Escape'); eq([await page.locator('.delrow .btn').count(), w.writes.length], [0, 0], 'Escape leaves it');
  await delBtn(page, 'this viewing'); await sure(page, 'Delete'); await said(page, 'viewing deleted'); eq([rd(t), en(t).status, en(t).rating], [[['2024-03-20', 'Cinema', 10]], 'Watched', 10], 'the wrong one is gone'); await undo(page); eq(rd(t), [['2024-03-20', 'Cinema', 10], ['2026-12-21', 'Plex', 9.5]], 'undo');
  await page.click('.strip a'); t = 'Too Far Off'; await openOne(page, t); await page.click('text=Log a viewing'); await page.click('.ask .chip:text-is("4")'); await page.click('text=Save viewing'); await said(page, 'viewing logged'); await delBtn(page, 'this viewing'); eq(await buttons(page), ['Delete, make it Watchlist', 'Delete, keep it as Watched'], 'the only viewing asks'); await shot(page, 'delete-viewing');
  await sure(page, 'Delete, make it Watchlist'); await said(page, 'Now Watchlist'); eq([rd(t), en(t).status, en(t).rating], [[], 'Watchlist', null], 'as if never watched'); await undo(page); eq([rd(t).length, en(t).status, en(t).rating], [1, 'Watched', 4], 'undo');
  await delBtn(page, 'this viewing'); await sure(page, 'Delete, keep it as Watched'); await said(page, 'viewing deleted'); eq([rd(t), en(t).status, en(t).rating], [[], 'Watched', 4], 'kept as watched');
  await page.click('.strip a'); t = 'Arrakis Nights'; await openOne(page, t); await page.click('text=Log a viewing'); await page.click('.ask .chip:text-is("7")'); await page.click('text=Save viewing'); await said(page, 'viewing logged'); await delBtn(page, 'this viewing'); await sure(page, 'Delete'); await said(page, 'still 7'); eq([rd(t), en(t).rating], [[[null, null, 8]], 7], 'a rating from before the film review never comes back');
  await page.click('.strip a'); t = 'Dune: Part Two'; await openOne(page, t); await page.click('text=Log a viewing'); await page.click('.ask .chip:text-is("3")'); await page.click('text=Save viewing'); await said(page, 'viewing logged'); if (en(t).rating === 3) { await delBtn(page, 'this viewing'); await sure(page, 'Delete'); await said(page, 'back to 9.5'); eq(en(t).rating, 9.5, 'my rating goes back too'); } else ok(false, 'the viewing should have set my rating');
  w.db.reads = w.db.reads.filter(r => r.entry !== en(t).row_id); await delBtn(page, 'this viewing'); await sure(page, 'Delete'); await said(page, 'changed since you opened it'); eq(rd(t), [], 'already gone on another device');
});
scenario('more: deleting a season, a listen and a playthrough', async start => {
  const { page, w } = await inSec(start, 'tv'); const en = t => rowOf(w, 'entries', t), reads = t => rowOf(w, 'reads', t), go = async (p, t) => { await page.evaluate(x => { location.hash = '#/' + x; }, p); await page.waitForSelector('#results'); await openOne(page, t); };
  let t = 'Slow Burn'; Object.assign(w.db.log.find(l => l.unit === 'episodes'), { minutes: 50, title: 'kept' }); const strip = l => Object.entries({ ...l, row_id: 0, read: 0 }).sort(), eps = () => w.db.log.filter(l => l.unit === 'episodes'), was = eps().map(strip); await openOne(page, t);
  await delBtn(page, 'season 2'); await page.waitForSelector('text=Its log entry goes too'); eq(await buttons(page), ['Delete, make it Paused', 'Delete, make it Finished'], 'the season I\'m on'); await sure(page, 'Delete, make it Paused'); await said(page, 'Now Paused'); eq([reads(t).map(r => r.season), eps().length, en(t).status], [[1], 0, 'Paused'], 'season and its log gone, season 1 kept');
  await undo(page); const back = reads(t).find(r => r.season === 2); eq([eps().map(strip), eps()[0].read === back.row_id, back.started, en(t).status], [was, true, '2026-12-01', 'Watching'], 'undo brings back every detail, joined up'); eq((await text(page, '[aria-label="Old episode log"] li')).length, 1, 'and on the page');
  await delBtn(page, 'season 1'); eq(await buttons(page), ['Delete'], 'an old season leaves the status alone'); await sure(page, 'Delete'); await said(page, 'season deleted'); eq([reads(t).map(r => r.season), en(t).status, en(t).rating], [[2], 'Watching', 8], 'my score stays');
  await go('music', 'Frogstomp'); await delBtn(page, 'this listen'); eq(await buttons(page), ['Delete, make it To listen', 'Delete, keep it as Listened'], 'the only listen'); await sure(page, 'Delete, keep it as Listened'); await said(page, 'listen deleted'); eq([reads('Frogstomp').length, en('Frogstomp').status, en('Frogstomp').rating], [0, 'Listened', 8], 'a listen');
  t = 'Gran Turismo 7'; await go('games', t); await delBtn(page, 'this playthrough'); await sure(page, 'Delete, make it Playlist'); await said(page, 'Now Playlist'); eq([reads(t).length, w.db.log.some(l => l.unit === 'hours'), en(t).status], [0, false, 'Playlist'], 'a playthrough and its hours');
  await undo(page); const id = reads(t)[0].row_id; for (let i = 0; i < 49; i++) w.db.log.push({ ...w.db.log.at(-1), row_id: 1000 + i, read: id, unit: 'hours', reached: 42 + i }); await page.reload(); await page.waitForSelector('.halves'); w.writes.length = 0; await delBtn(page, 'this playthrough'); await sure(page, 'Delete, make it Playlist'); await said(page, 'too many to delete'); eq([w.writes, reads(t).length], [[], 1], 'more than one save can take: nothing touched');
  await page.evaluate(() => { location.hash = '#/books'; }); await page.waitForSelector('#results'); await openOne(page, 'Piranesi'); eq(await page.locator('[data-f^="del"]').count(), 0, 'books keep their reads');
});
scenario('more: films filters, sorts and separate searches', async start => {
  const { page, w } = await inSec(start, 'films'); const n = async () => (await text(page, '#results h2 small'))[0]; await page.click('.chip:text-is("Can\'t find it")'); eq(await n(), '1', 'can\'t find it'); await page.click('.chip:text-is("Watchlist")'); eq((await text(page, '#results .pt')).slice(0, 2), ['Too Far Off', 'Boxing Day Film'], 'my order'); await page.click('.chip:text-is("All")'); await page.selectOption('select', 'year'); eq((await text(page, '#results .pt'))[0], 'Dune: Part Two', 'by year'); await page.fill('.search input', 'enard 2021'); eq(await n(), '1', 'director and year');
  await page.click('.rail a[href="#/tv"]'); await page.waitForSelector('text=All shows'); eq(await page.inputValue('.search input'), '', 'each section has its own search'); await page.click('.rail a[href="#/films"]'); await page.waitForSelector('#results h2:has-text("Found")'); eq(await page.inputValue('.search input'), 'enard 2021', 'and keeps it');
  await page.evaluate(() => { location.hash = '#/films/1'; }); await page.waitForSelector('text=That film isn\'t in the hub'); eq(w.writes, [], 'looking writes nothing');
});
scenario('more: sizes in between', async start => {
  const { page } = await inSec(start, 'tv'); await page.click('text=Finish season 2'); for (const p of ['tv', 'games', 'films', 'music']) { await page.evaluate(x => { location.hash = '#/' + x; }, p); await page.waitForTimeout(100); for (const width of [320, 768, 900, 1024, 1160]) { await page.setViewportSize({ width, height: 800 }); ok(await sideways(page) <= 0, p + ' at ' + width); } }
  for (const [p, t] of [['games', 'Gran Turismo 7'], ['tv', 'Slow Burn'], ['films', 'Arrakis Nights']]) { await page.evaluate(x => { location.hash = '#/' + x; }, p); await page.waitForSelector('#results'); await openOne(page, t); for (const width of [320, 768, 1024]) { await page.setViewportSize({ width, height: 800 }); ok(await sideways(page) <= 0, t + ' at ' + width); } }
});


// Add: find, check, place. The search goes through the real lookup function (tests/lookup/sources.mjs answers for the outside world)
const adding = async (start, p, o = {}) => { const s = await start({ w: media(), hash: `#/${p}/add`, ...o }); await s.page.waitForSelector('#addq'); return s; };
const look = async (page, q) => { await page.fill('#addq', q); await page.press('#addq', 'Enter'); await page.waitForSelector('.matches, #find [role=status] p:not(:text("Searching"))'); };
const take = async (page, t) => { await page.click(`.matches button.match:has-text("${t}") >> nth=0`); await page.waitForSelector('#place'); }, put = (page, v) => page.click(`#place .chip:text-is("${v}")`), go = page => page.click('.go');
const settled = async (page, w, n) => { for (let i = 0; i < 60 && w.writes.length < n; i++) await page.waitForTimeout(50); await page.waitForTimeout(80); };
for (const width of [390, 1280]) scenario(`add: a film, the whole job ${width}`, async start => {
  const { page, w } = await inSec(start, 'films', { width }); ok(await sideways(page) <= 0, 'section sideways'); await page.click('.tools a:has-text("Add a film")'); await page.waitForSelector('#addq'); eq([await text(page, 'h1'), await page.title()], [['Add a film'], 'Add a film · Entertainment Hub'], 'the page');
  await look(page, 'Signal Bay'); eq(await text(page, '.matches .mt'), ['Signal Bay 2024', 'Signal Bay 1961 La Baie'], 'matches'); await take(page, '2024'); eq(await page.inputValue('#ccreators'), 'Ana Énard', 'filled in'); ok((await text(page, '#check'))[0].includes('cast and crew, 2 release dates'), 'what else came'); eq(w.writes, [], 'nothing saved yet'); eq(await text(page, '.go'), ['Add as Watchlist'], 'the button says what it does');
  await put(page, 'Next 10'); eq(await text(page, '.go'), ['Add to Next 10'], 'and follows'); await put(page, 'Blu-ray'); await page.fill('[data-f=ptag]', 'desert'); await page.click('text=Add tag'); await page.fill('[data-f=ptag]', 'Fog'); ok(await sideways(page) <= 0, 'add sideways'); await shot(page, 'add-film-' + width);
  await go(page); await page.waitForSelector('.halves'); await said(page, 'Added Signal Bay to Next 10'); eq(await text(page, 'h1'), ['Signal Bay'], 'lands on its page'); await settled(page, w, 3);
  const wk = rowOf(w, 'works', 'Signal Bay'), en = rowOf(w, 'entries', 'Signal Bay'); eq([wk.id, wk.tmdb, wk.imdb, wk.locked, wk.release_date], [Math.max(...w.db.works.map(x => x.id)), '700', 'tt7000001', [], '2024-06-06'], 'the title'); eq([en.status, en.tier, en.added, en.rating], ['Watchlist', 'Next 10', '2026-12-23', null], 'my side'); eq(rowOf(w, 'copies', 'Signal Bay').map(c => c.format), ['Blu-ray'], 'a copy');
  const names = t => w.db.tags.find(x => x.row_id === t.tag).name; eq(w.db.work_tags.filter(t => t.work === wk.row_id).map(names), ['Desert', 'Fog'], 'a tag I had, a new one left in the box'); eq(w.db.tags.length, 2, 'no doubled tag');
  const cast = w.db.credits.filter(c => c.work === wk.row_id).map(c => [c.role, w.db.people.find(x => x.row_id === c.person).name]); eq(cast, [['Director', 'Ana Énard'], ['Star', 'Zendaya'], ['Star', 'Ana "Ace" O\'Neil'], ['Star', 'Bo, Jr.'], ['Cinematographer', 'Lee Lens'], ['Composer', 'Hans Zimmer']], 'cast and crew'); eq(w.db.people.filter(x => x.name === 'Zendaya').length, 1, 'someone already here is not added twice'); eq(w.db.release_dates.filter(d => d.work === wk.row_id).length, 2, 'dates');
  await page.waitForSelector('[aria-label="Credits"] :text("Zendaya")'); eq((await text(page, '[aria-label="Credits"]'))[0].split('Zendaya').length, 2, 'credits on the page, once'); await undo(page); eq([w.db.works.some(x => x.title === 'Signal Bay'), w.db.people.some(x => x.name === 'Lee Lens'), w.db.people.some(x => x.name === 'Zendaya'), w.db.credits.some(c => c.work === wk.row_id)], [false, false, true, false], 'undo takes it all away, and only that'); await page.waitForSelector('#results');
});
scenario('add: a film I\'ve seen, and one I have', async start => {
  const { page, w } = await adding(start, 'films'); await look(page, 'signal bay 1961'); await take(page, '1961'); await put(page, 'Watched'); eq(await page.locator('#place .chip:text-is("Next 10")').count(), 0, 'no plan once seen'); await page.fill('[data-f=pdate]', '2027-01-01'); await put(page, '8'); await go(page); await page.waitForSelector('text=Pick a day up to today'); eq(w.writes, [], 'no future viewing'); await page.fill('[data-f=pdate]', '2026-12-20'); await page.fill('#cyear', '1962'); await go(page); await said(page, 'as Watched');
  eq([rowOf(w, 'works', 'Signal Bay').year, rowOf(w, 'works', 'Signal Bay').locked, rowOf(w, 'entries', 'Signal Bay').rating, rowOf(w, 'reads', 'Signal Bay').map(r => [r.status, r.finished, r.rating])], [1962, ['year'], 8, [['Finished', '2026-12-20', 8]]], 'my fix is marked as mine, with the viewing and rating');
  await page.goto(base + '#/films/add'); await page.waitForSelector('#addq'); await look(page, 'signal bay'); eq(await text(page, '.matches a .mt'), ['Signal Bay 1961 La Baie In your hub · Watched'], 'only the same one is marked; the remake can still be added'); await look(page, 'Arrakis Nights'); eq(await page.locator('.matches a.match').count(), 1, 'known by name and year');
  await page.click('text=A different film?'); await page.waitForSelector('text=This is already in your hub'); ok(await page.isDisabled('.go'), 'its IMDb id says it\'s the same, so no double'); await page.click('.matches a.match'); await page.waitForSelector('h1:has-text("Arrakis Nights")');
});
scenario('add: a show, a game and an album', async start => {
  const { page, w } = await adding(start, 'tv'); const of = (t, x) => w.db[t].filter(r => r.work === rowOf(w, 'works', x).row_id); await look(page, 'Night Ferry'); await take(page, 'Night Ferry'); await put(page, 'Watching'); await page.fill('[data-f=pseason]', 'two'); await go(page); await page.waitForSelector('text=The season is a number'); await page.fill('[data-f=pseason]', '2'); await go(page); await said(page, 'as Watching'); await settled(page, w, 4);
  eq([rowOf(w, 'reads', 'Night Ferry').map(r => [r.season, r.status, r.started]), of('seasons', 'Night Ferry').length, rowOf(w, 'works', 'Night Ferry').where_to_find], [[[2, 'Reading', '2026-12-23']], 60, 'Stan'], 'on season 2, all 60 seasons in more than one save'); eq(of('credits', 'Night Ferry').length, 3, 'one person can have two roles'); ok(w.writes.every(x => x.save.length <= 50), 'never more than 50 at once'); await page.waitForSelector('text=Finish season 2');
  await page.goto(base + '#/games/add'); await page.waitForSelector('#addq'); await look(page, 'lantern deep'); await take(page, 'Lantern Deep'); await put(page, 'Playing'); await put(page, 'PS5'); await put(page, 'Disc'); await go(page); await said(page, 'as Playing'); await settled(page, w, 6);
  eq([rowOf(w, 'reads', 'Lantern Deep')[0].platform, rowOf(w, 'copies', 'Lantern Deep').map(c => [c.format, c.platform]), rowOf(w, 'works', 'Lantern Deep').hours_main, of('release_dates', 'Lantern Deep').map(d => [d.kind, d.date, d.year])], ['PS5', [['Disc', 'PS5']], 10, [['PS5', '2025-03-05', null], ['Switch 2', null, 2027]]], 'a game'); eq(await text(page, '.stats dd'), ['–/100', '10 h', '25 h'], 'hours to beat on its page');
  await page.goto(base + '#/games/add'); await page.waitForSelector('#addq'); await look(page, 'lantern deep'); await take(page, 'Some Day Game'); await put(page, 'Played'); await page.fill('[data-f=pscore]', '101'); await go(page); await page.waitForSelector('text=whole number from 0 to 100'); await page.fill('[data-f=pscore]', '77'); await go(page); await said(page, 'as Played'); eq([rowOf(w, 'entries', 'Some Day Game').rating, rowOf(w, 'reads', 'Some Day Game')[0].rating], [77, 77], 'a typed score');
  await page.goto(base + '#/music/add'); await page.waitForSelector('#addq'); await look(page, 'salt songs'); await shot(page, 'add-music'); await take(page, 'Soundtrack'); await put(page, 'Vinyl'); await go(page); await said(page, 'as To listen'); await settled(page, w, 11);
  eq([rowOf(w, 'works', 'Salt Songs').label, of('tracks', 'Salt Songs').map(t => t.title), rowOf(w, 'copies', 'Salt Songs').map(c => c.format)], ['Murmur', ['Tide', 'Foam'], ['Vinyl']], 'an album'); const tide = w.db.people.filter(x => ['Silverchair', 'The Tide'].includes(x.name)); eq(tide.map(x => [x.name, x.kind]), [['Silverchair', 'band'], ['The Tide', 'band']], 'the band I follow is reused');
});
scenario('add: a book, its covers and its series\' tags', async start => {
  const db = shelf().db, dcc = db.works.filter(x => x.series === 'Dungeon Crawler Carl').map(x => x.row_id); db.tags.push({ row_id: 50, user_id: 'u1', name: 'LitRPG' }); dcc.forEach((work, i) => db.work_tags.push({ row_id: 60 + i, user_id: 'u1', work, tag: 50 })); const { page, w } = await adding(start, 'books', { w: makeFake({ db }) });
  await look(page, 'paper reef'); await take(page, 'Paper Reef'); eq([await page.inputValue('#cseries'), await page.inputValue('#cseries_num'), await page.locator('.covers button').count()], ['Dungeon Crawler Carl', '8', 3], 'series and covers'); await page.click('.covers button >> nth=1'); await page.waitForSelector('#place .chip:text-is("LitRPG")'); eq(await page.getAttribute('#place .chip:text-is("LitRPG")', 'aria-pressed'), 'false', 'suggested, not assumed'); await put(page, 'LitRPG'); await put(page, 'Kobo'); await page.fill('#cpages', 'lots'); await go(page); await page.waitForSelector('text=Pages has to be a number'); await page.fill('#cpages', '420'); await shot(page, 'add-book'); await go(page); await said(page, 'as To read'); await settled(page, w, 3);
  const b = rowOf(w, 'works', 'The Paper Reef'); eq([b.pages, b.cover, b.locked, b.type, b.ol_work], [420, 'ol:56', ['pages', 'cover'], 'Book', 'OL77W'], 'my pages and cover are kept'); eq(w.db.work_tags.filter(x => x.work === b.row_id).map(x => x.tag), [50], 'tagged'); eq(rowOf(w, 'copies', 'The Paper Reef').map(c => c.format), ['Kobo'], 'on the Kobo');
});
scenario('add: by hand, and when search can\'t help', async start => {
  const w = media(); w.noLookup = true; const { page } = await inSec(start, 'films', { w }); await page.fill('.search input', 'Too New'); await page.click('#results a:has-text("Add a film")'); await page.waitForSelector('#addq'); eq(await page.inputValue('#addq'), 'Too New', 'brings what I searched for'); await page.press('#addq', 'Enter'); await page.waitForSelector('text=Search isn\'t switched on yet'); w.noLookup = false; w.keys = { ...KEYS, TMDB_TOKEN: '' }; await look(page, 'Too New'); ok((await text(page, '#find [role=status]'))[0].includes('add TMDB_TOKEN in Supabase'), 'a missing key says which'); w.keys = null; await look(page, 'Too New'); await page.waitForSelector('text=Nothing found for');
  await page.click('text=Not there? Type it in'); await page.waitForSelector('#place'); eq(await page.inputValue('#ctitle'), 'Too New', 'starts with the title'); await page.fill('#ctitle', ''); await go(page); await page.waitForSelector('text=Title can\'t be empty'); await page.fill('#ctitle', 'Too New To Know'); await page.fill('#cyear', '2028'); await go(page); await said(page, 'Added Too New To Know'); const k = rowOf(w, 'works', 'Too New To Know'); eq([k.year, k.kind, k.locked, k.tmdb], [2028, 'film', ['title', 'year'], null], 'typed in');
});
scenario('add: something removed comes back', async start => {
  const { page, w } = await adding(start, 'books'); await page.click('text=Type it in myself'); await page.fill('#ctitle', 'gone book'); await page.press('#ctitle', 'Tab'); await page.waitForSelector('text=in your hub before'); const n = w.db.works.length; await put(page, 'One day'); await go(page); await said(page, 'to One day'); eq([w.db.works.length, rowOf(w, 'entries', 'Gone Book').status, rowOf(w, 'entries', 'Gone Book').tier, rowOf(w, 'reads', 'Gone Book').length], [n, 'To read', 'One day', 1], 'the same title, with its old read'); await undo(page); eq([rowOf(w, 'entries', 'Gone Book').status, w.db.works.length], ['Removed', n], 'undo');
});
scenario('add: when saving goes wrong', async start => {
  const { page, w } = await adding(start, 'films'); await look(page, 'Signal Bay'); await take(page, '2024'); w.db.works.push({ ...w.db.works[0], row_id: 90000, id: 90000, title: 'From my phone', kind: 'film' }); await go(page); await said(page, 'Added Signal Bay'); eq(rowOf(w, 'works', 'Signal Bay').id, 90001, 'a title added on another device doesn\'t clash'); await settled(page, w, 3); await undo(page); await page.waitForSelector('#results');
  await page.click('.tools a:has-text("Add a film")'); await look(page, 'Signal Bay'); await take(page, '2024'); w.noSave = true; await go(page); await page.waitForSelector('#toast:has-text("run 07-save.sql")'); eq([w.db.works.some(x => x.title === 'Signal Bay'), await page.isEnabled('.go'), await page.inputValue('#ccreators')], [false, true, 'Ana Énard'], 'nothing saved, nothing lost'); w.noSave = false; w.offline = true; await go(page); await page.waitForSelector('text=Not added.'); w.offline = false; await go(page); await said(page, 'Added Signal Bay');
  await page.goto(base + '#/films/add'); await page.waitForSelector('#addq'); let slow; w.beforeLookup = () => new Promise(r => { slow = r; }); await page.fill('#addq', 'Signal Bay'); await page.press('#addq', 'Enter'); await page.waitForSelector('text=Searching'); await page.click('.rail a[href="#/tv"]'); await page.waitForSelector('text=All shows'); slow(); await page.waitForTimeout(150); eq(await text(page, 'h1'), ['TV'], 'a late answer never drags me back'); await page.click('.rail a[href="#/films"]'); await page.click('.tools a:has-text("Add a film")'); await page.waitForSelector('.matches'); 
});
scenario('add: sizes in between', async start => { const { page } = await adding(start, 'games'); await look(page, 'lantern deep'); await take(page, 'Lantern Deep'); await put(page, 'Played'); for (const width of [320, 768, 900, 1024, 1160]) { await page.setViewportSize({ width, height: 800 }); ok(await sideways(page) <= 0, 'add at ' + width); } });

// Deleting a title
scenario('delete a title: gone, and back', async start => {
  const { page, w } = await inSec(start, 'films'); const t = 'Dune: Part Two', full = structuredClone(w.db), total = await page.locator('.rail a[href="#/films"] small').innerText(); await openOne(page, t); const at = await page.evaluate(() => location.hash);
  await page.click('text=Delete this film from the hub'); const q = (await text(page, '.cut p'))[0]; ok(/^Delete Dune: Part Two from the hub\? This goes with it: your rating, 2 viewings/.test(q), 'says what goes: ' + q); ok(await page.evaluate(() => document.activeElement.textContent === 'Cancel'), 'Cancel has the focus'); for (const width of [390, 768, 1280]) { await page.setViewportSize({ width, height: 844 }); ok(await sideways(page) <= 0, 'delete at ' + width); if (width === 390) { await page.locator('.cut').scrollIntoViewIfNeeded(); await shot(page, 'delete-390'); } } await page.locator('.cut').scrollIntoViewIfNeeded(); await shot(page, 'delete-title');
  await page.keyboard.press('Escape'); eq([await page.locator('.cut .btn').count(), w.writes.length], [0, 0], 'Escape leaves it');
  await page.click('text=Delete this film from the hub'); await page.click('.cut .btn'); await said(page, 'is deleted'); await page.waitForSelector('#results'); eq([await page.evaluate(() => location.hash), w.db.works.some(x => x.title === t), await page.locator('.rail a[href="#/films"] small').innerText()], ['#/films', false, (Number(total.replace(',', '')) - 1).toLocaleString('en-AU')], 'back on the section, one fewer'); eq(w.writes.length, 1, 'one call');
  await page.click('#toast button:has-text("Undo")'); await said(page, 'is back'); eq([w.db.works, w.db.reads], [full.works, full.reads], 'undo'); await page.waitForFunction(n => document.querySelector('.rail a[href="#/films"] small').innerText === n, total); await page.goto(base + at); await page.waitForSelector('.halves'); ok(true, 'its page works again');
});
scenario('delete a title: put back from Settings', async start => {
  const { page, w } = await inSec(start, 'books'); await openOne(page, 'Piranesi'); await page.click('text=Delete this book from the hub'); await page.click('.cut .btn'); await said(page, 'is deleted'); await page.evaluate(() => { location.hash = '#/settings'; }); await page.waitForSelector('[aria-label="Deleted titles"] li:has-text("Piranesi")'); for (const width of [390, 1280]) { await page.setViewportSize({ width, height: 844 }); ok(await sideways(page) <= 0, 'deleted titles at ' + width); } await page.locator('[aria-label="Deleted titles"]').scrollIntoViewIfNeeded(); await shot(page, 'delete-settings');
  await page.click('[aria-label="Put back Piranesi"]'); await said(page, 'is back'); await page.waitForSelector('[aria-label="Deleted titles"]', { state: 'detached' }); ok(w.db.works.some(x => x.title === 'Piranesi'), 'it is');
});
scenario('delete a title: when it can\'t', async start => {
  const { page, w } = await inSec(start, 'games'); await openOne(page, 'Gran Turismo 7'); const cut = async () => { await page.click('text=Delete this game from the hub'); await page.click('.cut .btn'); }; w.noDelete = true; await cut(); await said(page, 'isn\'t switched on yet'); ok(await page.locator('.halves').count(), 'still on its page');
  w.noDelete = false; await page.click('.cut .textbtn'); w.db.works = w.db.works.filter(x => x.title !== 'Gran Turismo 7'); w.db.entries = w.db.entries.filter(x => w.db.works.some(y => y.row_id === x.work)); await cut(); await said(page, 'no longer in the hub'); await page.waitForSelector('text=isn\'t in the hub'); ok(true, 'already gone on another device');
});

// Refresh details, and how the weekly refresh is going
scenario('refresh: one title', async start => {
  const { page, w } = await inSec(start, 'films'); await openOne(page, 'Arrakis Nights'); await page.click('text=Find its details'); await page.waitForSelector('.fromweb .match'); await shot(page, 'refresh-pick'); ok(await sideways(page) <= 0, 'picker sideways'); w.db.works.find(x => x.title === 'Arrakis Nights').locked = ['genre']; await page.click('.fromweb .match'); await said(page, 'filled in'); await page.waitForSelector('text=Refresh details'); const a = w.db.works.find(x => x.title === 'Arrakis Nights'); eq([a.tmdb, a.genre, a.creators], ['702', 'Drama', 'Ana Énard'], 'matched, with what was there kept');
  eq(w.writes.at(-1).fill.p_replace, false, 'a first match only fills in'); await page.click('text=Refresh details'); await said(page, 'is up to date'); await page.click('text=Wrong one? Pick another'); await page.waitForSelector('.fromweb .match'); await page.fill('[data-f=matchq]', 'signal bay'); await page.press('[data-f=matchq]', 'Enter'); await page.waitForSelector('.fromweb .match:has-text("2024")'); await page.click('.fromweb .match:has-text("2024")'); await said(page, 'filled in'); eq([w.writes.at(-1).fill.p_replace, a.tmdb], [true, '700'], 'another pick replaces'); await page.waitForSelector('text=Synopsis');
  w.noRefresh = true; await page.click('text=Refresh details'); await page.waitForSelector('text=isn\'t switched on yet'); eq(await page.locator('.fromweb [data-f=refreshIt]').isEnabled(), true, 'can try again');
});
scenario('refresh: progress in Settings', async start => {
  const w = makeFake({ db: sample({ more: true }) }), film = w.db.works.find(x => x.title === 'Dune: Part Two'); w.status = { total: 2314, checked: 1204, last: '2026-12-23T00:00:00Z', failed: 2, why: 'IGDB needs its key', unsure: Array.from({ length: 12 }, (_, i) => ({ id: film.id, kind: 'film', title: 'Unclear ' + i, year: 1990 + i })), changes: [{ id: film.id, kind: 'film', title: film.title, what: 'release_date', was: '2027-03-01', now: '2027-05-06', found_at: '2026-12-23T00:00:00Z' }, { id: film.id, kind: 'tv', title: 'A Show', what: 'season', was: null, now: 'Season 3, 2027-01-10', found_at: '2026-12-23T00:00:00Z' }] };
  const { page } = await start({ w, hash: '#/settings' }); await page.waitForSelector('text=1,204 of 2,314 done'); const t = (await text(page, '[aria-label="Weekly refresh"]'))[0]; ok(t.includes('Release date: 6 May 27 (was 1 Mar 27)') && t.includes('New season: Season 3, 10 Jan 27'), 'changes in words'); ok(t.includes('Needs you: 12') && t.includes('IGDB needs its key'), 'what needs me'); eq(await page.locator('text=/^Unclear/').count(), 8, 'a few at first'); await page.click('text=Show all 12'); eq(await page.locator('text=/^Unclear/').count(), 12, 'then all'); ok(await sideways(page) <= 0, 'sideways'); await shot(page, 'refresh-settings');
});
scenario('refresh: not switched on yet', async start => { const w = makeFake(); w.noRefresh = true; const { page } = await start({ w, hash: '#/settings' }); await page.waitForSelector('text=The refresh isn\'t switched on yet'); await page.click('#dlBtn'); await page.waitForSelector('text=Downloaded:'); ok(true, 'the download still works'); });

// Goals and Books Insights (SPEC section 4). The made-up log stops on 21 Dec, two days ago
const charted = () => makeFake({ db: sample({ charts: true }) });
const insightOf = (page, q) => page.locator(`.ins[aria-label="${q}"]`), QUESTIONS = ['How much have I been reading?', 'How is this year going?', 'How old are the books I read?', 'Which themes rate highest?', 'What does a book I love look like?', 'Which series and authors do I come back to?'];
for (const width of [390, 1280]) scenario(`goals: the page ${width}`, async start => {
  const { page, w } = await start({ width, w: charted() }); await ready(page); await page.click((width === 390 ? '.topbar' : '.rail') + ' a[href="#/goals"]'); await page.waitForSelector('.goal'); ok(await sideways(page) <= 0, 'goals sideways'); await shot(page, `goals-${width}`);
  const says = () => page.locator('[data-says=book]').innerText(), b = '[aria-label="Books goal for 2027"]'; ok(/35 of 50 books, with 9 days left\. At this pace/.test((await says()).replace(/\s+/g, ' ')), 'where this year stands', await says());
  ok((await page.locator('.days p').innerText()).includes('up to 21 Dec 26'), 'the days stop where the copy does'); eq(await page.locator('.dayrow i').count(), 365, 'every day'); eq([await page.locator('.dayrow [title^="Mon 21 Dec"]').getAttribute('class') != null, await page.locator('.dayrow i').last().getAttribute('class')], [true, null], 'read, and not yet');
  await page.click('.chip:text-is("2027")'); await page.fill(b, '100'); ok(/1\.9 books a week, or \d+ pages a day/.test(await says()), 'says what it means while typing', await says()); eq(w.writes, [], 'nothing saved yet');
  await page.press(b, 'Enter'); await said(page, '2027 goal: 100 books'); eq(w.db.goals.map(g => [g.kind, g.year, g.target, g.unit]), [['book', 2027, 100, 'books']], 'saved'); ok(await sideways(page) <= 0, 'goals 2027 sideways'); await shot(page, `goals-next-${width}`);
  await page.fill(b, '80'); await page.press(b, 'Enter'); await said(page, '2027 goal: 80 books'); eq(w.db.goals.map(g => g.target), [80], 'changed, not doubled'); await page.click('#toast button:has-text("Undo")'); await said(page, 'Undone'); eq([w.db.goals.map(g => g.target), await page.inputValue(b)], [[100], '100'], 'undo');
  await page.fill(b, 'lots'); await page.press(b, 'Enter'); await page.waitForSelector('text=Type a whole number'); await page.fill(b, ''); await page.press(b, 'Enter'); await said(page, 'goal cleared'); eq(w.db.goals, [], 'cleared');
});
scenario('goals: nothing set, nothing logged', async start => {
  const { page, w } = await start({ hash: '#/goals' }); await page.waitForSelector('.goal'); ok((await page.locator('[data-says=film]').innerText()).includes('1 film so far. No goal set.'), 'films so far');
  const f = '[aria-label="Films goal for 2026"]'; await page.fill(f, '1'); await page.press(f, 'Enter'); await said(page, '2026 goal: 1 film.'); ok((await page.locator('[data-says=film]').innerText()).includes('Goal reached'), 'reached');
  w.db.goals.push({ row_id: 9, user_id: 'u1', kind: 'game', year: 2026, target: 5, unit: 'games' }); await page.fill('[aria-label="Games goal for 2026"]', '7'); await page.press('[aria-label="Games goal for 2026"]', 'Enter'); await page.waitForSelector('#toast :text("Something else was saved"), #toast :text("Not saved")'); eq(w.db.goals.length, 2, 'set on another device: not doubled');
});
for (const width of [390, 1280]) scenario(`insights: books ${width}`, async start => {
  const { page, w } = await start({ width, w: charted(), hash: '#/books' }); await page.waitForSelector('.today'); const line_ = (await text(page, '.today'))[0]; ok(/35 of 50 ?books this year/.test(line_) && line_.includes('Set your 2027 goal') && line_.includes('copied up to 21 Dec 26'), 'the line on Books', line_);
  ok(/\b26 ?days in a row/.test(line_), 'the streak stops at the last copied day', line_); await shot(page, `books-line-${width}`); await page.click('.strip a:has-text("Insights")'); await page.waitForSelector('.ins'); eq(await text(page, '.ins h2'), QUESTIONS, 'three general, three about my library'); ok(await sideways(page) <= 0, 'insights sideways'); await shot(page, `insights-${width}`);
  const much = insightOf(page, QUESTIONS[0]), sum = (from, to) => w.db.log.filter(l => l.unit === 'pages' && l.date >= from && l.date <= to).reduce((n, l) => n + l.amount, 0);
  eq((await much.locator('.figs b').first().innerText()).replace(',', ''), String(sum('2026-11-22', '2026-12-21')), '30 days of pages'); eq(await much.locator('.cols i').count(), 30, '30 bars');
  await much.locator('.chip:text-is("12 months")').click(); eq((await much.locator('.figs b').first().innerText()).replace(',', ''), String(sum('2026-01-01', '2026-12-21')), 'a year of pages'); eq(await much.locator('.cols i').count(), 12, '12 bars'); ok(/on the year before/.test(await much.innerText()), 'against the year before');
  await much.locator('.chip:text-is("90 days")').click(); eq(await much.locator('.cols i').count(), 13, '13 weeks'); await much.locator('.chip:text-is("Books")').click(); ok(/You finished 8 books/.test(await much.locator('.take').innerText()), 'books finished', await much.locator('.take').innerText()); await much.locator('text=Show as a table').click(); eq(await much.locator('tbody tr').count(), 13, 'as a table');
  const yr = insightOf(page, QUESTIONS[1]); ok(/35 books so far against a goal of 50\. At this pace you land on about 36\./.test(await yr.locator('.take').innerText()), 'against the goal', await yr.locator('.take').innerText()); await yr.locator('.plot').hover(); ok((await yr.locator('.tip').innerText()).includes('Goal pace'), 'a day read off the line'); await yr.locator('.chip:text-is("Pages")').click(); ok(/than by the same point last year|level with/.test(await yr.locator('.take').innerText()), 'pages against last year', await yr.locator('.take').innerText());
  ok((await insightOf(page, QUESTIONS[2]).innerText()).includes('1818'), 'the oldest'); const th = await insightOf(page, QUESTIONS[3]).innerText(); ok(!th.includes('Rare'), 'four books is too few for a theme'); ok(/run|are|look/.test(await insightOf(page, QUESTIONS[4]).locator('.take').innerText()), 'what I love'); ok(/14 of 20 read/.test(await insightOf(page, QUESTIONS[5]).innerText()), 'series against what is out');
  ok(await sideways(page) <= 0, 'still no sideways'); await shot(page, `insights-more-${width}`); eq(w.writes, [], 'reading the charts writes nothing');
});
for (const width of [390, 1280]) scenario(`plan buttons ${width}`, async start => {
  const w = shelf(); const wait = w.db.entries.filter(e => e.status === 'To read' || e.status === 'Want').filter(e => !e.tier && w.db.works.find(x => x.row_id === e.work).kind === 'book'); wait[0].tier = 'This year'; wait[1].tier = 'This year'; wait[2].tier = 'One day';
  const { page } = await start({ w, width, hash: '#/books' }); await page.waitForSelector('#results'); eq(await page.locator('.plans').count(), 0, 'only on the reading list'); await page.click('.chip:text-is("Reading list")');
  const plans = () => text(page, '.plans .chip'), press = t => page.locator('.plans .chip', { hasText: t }).click(), n = async () => (await text(page, '#results h2'))[0];
  const total = wait.length + 1; eq(await plans(), [`Everything ${total}`, 'Next 10 1', 'This year 2', 'One day 1', `No plan ${total - 4}`], 'each with its count');
  await press('This year'); eq(await n(), 'This year 2', 'named'); eq(await page.locator('#results .posters li').count(), 2, 'just those'); eq(await page.locator('.plans [aria-pressed=true]').innerText(), 'This year 2', 'pressed'); ok(await page.evaluate(() => document.activeElement.dataset.f === 'planThis year'), 'focus stays');
  await page.click('.chip:text-is("List")'); eq(await page.locator('#results .blist li').count(), 2, 'as a list'); await shot(page, `plans-${width}`); await page.fill('.search input', 'zzzz'); eq((await plans())[2], 'This year 0', 'counts follow the search'); await page.fill('.search input', '');
  await press('No plan'); eq(await n(), `No plan ${total - 4}`, 'no plan'); await page.click('.chip:text-is("Owned")'); eq(await page.locator('.plans').count(), 0, 'gone elsewhere'); await page.click('.chip:text-is("Reading list")'); eq(await n(), `Reading list ${total}`, 'back to all');
  await page.goto(base + '#/tv'); await page.click('.chip:text-is("Watchlist")'); await press('One day'); ok((await page.locator('#results').innerText()).includes('Nothing here is set to One day. Open a show'), 'empty says so'); ok(await sideways(page) <= 0, 'no sideways'); eq(w.writes, [], 'writes nothing');
});
scenario('insights: too little to say', async start => {
  const { page } = await start({ hash: '#/books/insights' }); await page.waitForSelector('.ins'); eq(await text(page, '.ins h2'), QUESTIONS.slice(0, 2), 'the rest stay hidden'); await page.goto(base + '#/films/insights'); await page.waitForSelector('#results'); eq(await text(page, 'h1'), ['Films'], 'no charts for films yet');
});
scenario('insights: early January', async start => {
  const { page } = await start({ w: charted(), hash: '#/books/insights', clock: '2027-01-03T09:00:00+11:00' }); await page.waitForSelector('.ins'); ok((await text(page, '.ins h2')).includes('How did 2026 go?'), 'last year until this one has something'); await page.goto(base + '#/goals'); await page.waitForSelector('.goal'); eq(await text(page, '.tools .chip'), ['2027', '2028'], 'years');
});
scenario('goals: after the switch', async start => {
  const w = charted(); w.db.settings.push({ row_id: 9002, key: 'switched', value: '2026-12-21', note: null }); w.db.log.push({ ...w.db.log.at(-1), row_id: 9001, date: '2026-12-22', amount: 40, source: 'app', legacy_book_id: null }); const { page } = await start({ w, hash: '#/books' }); await page.waitForSelector('.today'); const now = async () => (await text(page, '.today'))[0];
  ok(/^0 of 90 ?pages today/.test(await now()) && /27 ?days in a row/.test(await now()) && !(await now()).includes('copied'), 'runs to today, and today doesn\'t break the streak', await now());
  const row = page.locator('.rn', { hasText: 'Piranesi' }); await row.locator('input').fill('98'); await row.locator('button').click(); await said(page, 'Logged 30 pages'); ok(/^30 of 90 ?pages today/.test(await now()) && /28 ?days in a row/.test(await now()), 'logging counts at once', await now());
});
scenario('insights: sizes in between', async start => { const { page } = await start({ w: charted(), hash: '#/books/insights' }); await page.waitForSelector('.ins'); for (const hash of ['#/books/insights', '#/goals']) { await page.goto(base + hash); await page.waitForSelector(hash === '#/goals' ? '.goal' : '.ins'); for (const width of [320, 700, 768, 900, 1024]) { await page.setViewportSize({ width, height: 800 }); ok(await sideways(page) <= 0, `${hash} sideways at ${width}`); } } });

const [half, halves] = (process.env.PART || '1/1').split('/').map(Number); if (halves > 1) jobs.splice(0, jobs.length, ...jobs.filter((_, i) => i % halves === half - 1));
await Promise.all([1, 2, 3].map(async () => { while (jobs.length) await jobs.shift()(); }));

// The built page and its files
const app = fs.readFileSync(path.join(root, 'app.html'), 'utf8'), index = fs.readFileSync(path.join(root, 'index.html'), 'utf8');
ok(index.endsWith(app), 'index.html is built from this app.html'); for (const i of ['favicon-32', 'apple-touch-icon', 'icon-192', 'icon-512']) ok(fs.existsSync(path.join(root, `icons/${i}.png`)), i);
await browser.close(); server.close();
console.log(`${pass} passed, ${bad} failed`); process.exit(bad ? 1 : 0);
