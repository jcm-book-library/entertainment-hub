// A small stand-in for Supabase (sign-in and the hub tables) with made-up data.
// Like the real one it hands out at most 1,000 rows at a time and refuses a stale token.
import fs from 'node:fs';
import { handle } from '../../supabase/functions/lookup/index.ts';
import { KEYS } from '../lookup/sources.mjs';
const b64 = o => Buffer.from(JSON.stringify(o)).toString('base64url');
export const TODAY = '2026-12-23';
export const TABLES = ['works', 'entries', 'reads', 'log', 'copies', 'sets', 'tags', 'work_tags', 'links', 'lists', 'list_items', 'quotes', 'contents', 'rating_details',
  'settings', 'series', 'people', 'credits', 'person_links', 'seasons', 'release_dates', 'awards', 'tracks', 'gigs', 'gig_acts', 'characters', 'goals', 'legacy_books', 'checks', 'changes'];

const blankRow = { reads: { started: null, finished: null, rating: null, current: null, season: null, close: null, how: null, platform: null, completionist: false, hours: null, service: null, legacy_id: null },
  copies: { format: null, edition: null, platform: null, seasons: null, set_id: null, barcode: null, pressing: null, catalogue: null, discogs: null, value: null, value_on: null, wanted: false, to_sell: false, bundle: null, lent: false, lent_to: null, lent_on: null, bought: null },
  lists: { kind: null, year: null, ranked: false, ticks: false }, list_items: { work: null, title: null, kind: null, sort_order: null, status: null, notes: null, legacy_id: null, done_on: null },
  log: { minutes: null, title: null, logged_at: null, legacy_book_id: null }, tags: {}, work_tags: {}, people: { kind: 'person' }, credits: {}, seasons: {}, tracks: {}, release_dates: { region: 'AU', date: null, year: null },
  works: Object.fromEntries('creators,year,release_date,next_air,pages,hours_main,hours_complete,cover,where_to_find,legacy_id,genre,imdb,series,series_num,type,form,publisher,isbn,synopsis,release_state,runtime,studio,label,show_state,based_on,source_title,imdb_score,tmdb,igdb,mbid,ol_work'.split(',').map(k => [k, null]).concat([['award', false], ['locked', []]])),
  entries: { tier: null, tier_order: null, rating: null, hooked: null, cant_find: false, favourite: false, favourite_on: null, from_memory: false, why: null, notes: null, old_rating: null, added: null, stage: null, recommended_by: null, buy_link: null, buy_shop: null, watch_on: null } };
/* What goes with a row when it's deleted, as the database does it. */
const CASCADE = { works: [['list_items', 'work'], ['entries', 'work'], ['work_tags', 'work'], ['credits', 'work'], ['seasons', 'work'], ['release_dates', 'work'], ['tracks', 'work']], entries: [['reads', 'entry'], ['copies', 'entry']], people: [['credits', 'person']], tags: [['work_tags', 'tag']], lists: [['list_items', 'list']] };
const pad2 = n => String(n).padStart(2, '0');
export function sample(over = {}) {
  const db = Object.fromEntries([...TABLES, 'deleted'].map(t => [t, []]));
  const put = (t, row) => { const r = { row_id: db[t].length + 1, user_id: 'u1', ...(t === 'log' ? blankRow.log : {}), ...row }; db[t].push(r); return r.row_id; };
  const item = (work, entry, reads = [], copies = []) => {
    const w = put('works', { id: db.works.length + 1, creators: null, year: null, release_date: null, next_air: null, pages: null, hours_main: null, cover: null, where_to_find: null,
      legacy_id: null, award: false, locked: [], genre: null, imdb: null, series: null, series_num: null, type: null, form: null, publisher: null, isbn: null, synopsis: null, release_state: null, runtime: null, studio: null, label: null, show_state: null, based_on: null, source_title: null, imdb_score: null, hours_complete: null, tmdb: null, igdb: null, mbid: null, ol_work: null, ...work });
    if (!entry) return { w };
    const e = put('entries', { work: w, tier: null, tier_order: null, rating: null, hooked: null, cant_find: false, favourite: false, favourite_on: null, from_memory: false, why: null, notes: null, old_rating: null, added: null, stage: null, recommended_by: null, buy_link: null, buy_shop: null, watch_on: null, ...entry });
    const r = reads.map(x => put('reads', { entry: e, status: 'Finished', started: null, finished: null, rating: null, current: null, season: null, close: null, how: null, platform: null, completionist: false, hours: null, service: null, legacy_id: null, ...x }));
    copies.forEach(x => put('copies', { entry: e, ...blankRow.copies, ...x }));
    return { w, e, r };
  };
  // Books
  const p = item({ kind: 'book', title: 'Piranesi', creators: 'Susanna Clarke', year: 2020, pages: 272, legacy_id: 5, cover: 'ol:123' }, { status: 'Reading', notes: 'x'.repeat(40000) },
    [{ status: 'Finished', started: '2021-01-02', finished: '2021-01-09', rating: 4 }, { status: 'Reading', started: '2026-12-10', current: 68 }], [{ format: 'Kobo' }, { format: 'Physical', lent: true, lent_to: 'Sam' }]);
  put('log', { date: '2026-12-10', read: p.r[1], amount: 68, unit: 'pages', reached: 68, minutes: null, source: 'app', title: null, logged_at: null });
  put('log', { date: '2020-05-01', read: null, amount: 12, unit: 'pages', reached: null, minutes: null, source: null, title: 'A lost book' });
  item({ kind: 'book', title: '=HYPERLINK("http://x","<b>Tricky</b>")', creators: 'Bobby <script>', year: 1890, pages: 100 }, { status: 'Finished', rating: 4.5 }, [{ finished: '2026-12-20', rating: 4.5 }]);
  item({ kind: 'book', title: 'Next Book' }, { status: 'To read', tier: 'Next 10', tier_order: 1 });
  item({ kind: 'book', title: 'Gone Book', legacy_id: 9 }, { status: 'Removed', tier: 'Next 10', tier_order: 0 }, [{ finished: '2026-12-22' }]);
  item({ kind: 'book', title: 'Only on a list' }, null);
  if (over.books) {
    item({ kind: 'book', title: 'The Butcher\'s Masquerade', creators: 'Matt Dinniman', pages: 708, series: 'Dungeon Crawler Carl', series_num: 5 }, { status: 'Reading' }, [{ status: 'Reading', started: '2026-12-18', current: 220 }]);
    const long = item({ kind: 'book', title: 'Long Haul', creators: 'Ana Énard', pages: 600 }, { status: 'Reading' }, [{ status: 'Reading', started: '2026-10-01', current: 300 }]);
    for (const [date, amount, reached, source] of [['2026-12-01', 160, 160, 'app'], ['2026-12-12', 500, 230, 'kobo'], ['2026-12-20', 70, 300, 'app'], ['2026-12-21', 99, 399, 'deleted']]) put('log', { date, read: long.r[0], amount, unit: 'pages', reached, minutes: null, source, title: null, logged_at: null });
    item({ kind: 'book', title: 'Carl\'s Doomsday Scenario', creators: 'Matt Dinniman', pages: 364, series: 'Dungeon Crawler Carl', series_num: 2 }, { status: 'Finished', rating: 5 }, [{ finished: '2024-05-05', rating: 4 }, { started: '2026-11-01', finished: '2026-11-09', rating: 5, current: 364 }], [{ format: 'Kobo' }]);
    item({ kind: 'book', title: 'Paused Book', creators: 'Someone', pages: 200 }, { status: 'Paused' }, [{ status: 'Paused', started: '2026-06-01', current: 50 }]);
    for (let i = 1; i <= 40; i++) item({ kind: 'book', title: 'Shelf book ' + pad2(i), creators: 'Writer ' + i % 7 }, { status: i % 4 ? 'Finished' : 'Want', rating: i % 4 ? i % 5 + 1 : null }, i % 4 ? [{ finished: `2025-01-${pad2(i % 28 + 1)}`, rating: i % 5 + 1 }] : []);
  }
  // TV and games
  const tv = item({ kind: 'tv', title: 'Slow Burn', year: 2020, next_air: '2026-12-26' }, { status: 'Watching', rating: 8 },
    [{ season: 1, started: '2026-01-01', finished: '2026-01-10', how: 'Plex', close: 'Binged', rating: 8.4 }, { status: 'Reading', season: 2, started: '2026-12-01' }]);
  put('log', { date: '2026-12-02', read: tv.r[1], amount: 1, unit: 'episodes', reached: 3, minutes: null, source: null, title: null });
  item({ kind: 'tv', title: 'Queue Show', where_to_find: 'Stan' }, { status: 'Watchlist', tier: 'Next 10' });
  const g = item({ kind: 'game', title: 'Gran Turismo 7', hours_main: 49 }, { status: 'Playing', rating: 90, hooked: true }, [{ status: 'Reading', started: '2026-11-11', hours: 41, platform: 'PS5' }], [{ format: 'Subscription', platform: 'PS5' }]);
  put('log', { date: '2026-11-11', read: g.r[0], amount: 0, unit: 'hours', reached: 41, minutes: null, source: null, title: null });
  item({ kind: 'game', title: 'The Midnight Walk' }, { status: 'Played', rating: 88, hooked: true }, [{ finished: '2026-12-18', platform: 'PS5', hours: 9 }]);
  // Albums
  const al = item({ kind: 'album', title: 'Frogstomp', creators: 'Silverchair', year: 1995, legacy_id: 1002 }, { status: 'Listened', rating: 8, favourite: true, favourite_on: '2026-01-05' }, [{ how: 'Streaming' }], [{ format: 'CD' }, { format: 'Vinyl', wanted: true }]);
  item({ kind: 'album', title: 'Rumours', creators: 'Fleetwood Mac' }, { status: 'Want', stage: 'Buy' });
  const band = put('people', { name: 'Silverchair', kind: 'band', origin: 'Newcastle', followed: true, want_live: false, notes: null });
  const dan = put('people', { name: 'Daniel Johns', kind: 'person', origin: null, followed: false, want_live: false, notes: null });
  put('credits', { work: al.w, person: band, role: 'Artist', sort_order: 1 });
  put('person_links', { person: band, other: dan, type: 'Member', note: 'Frontman' });
  // The other sections' own oddities: SPEC section 3
  if (over.more) {
    const st = put('people', { name: 'Zendaya', kind: 'person' });
    const fa = item({ kind: 'film', title: 'Arrakis Nights', year: 2021, creators: 'Ana Énard', genre: 'Drama', imdb: 'tt42', imdb_score: 7.1 }, { status: 'Watched', rating: 6, old_rating: 8 }, [{ rating: 8 }], [{}]);
    put('credits', { work: fa.w, person: st, role: 'Star', sort_order: 1 });
    item({ kind: 'tv', title: 'Done Show', year: 2019, genre: 'Comedy' }, { status: 'Finished' }, [{ season: 1, rating: 8, finished: '2024-02-01' }, { season: 2, rating: 9, finished: '2025-02-01' }], [{}]);
    item({ kind: 'tv', title: 'Fresh Show' }, { status: 'Watchlist', tier: 'Next 10', tier_order: 1 });
    item({ kind: 'album', title: 'Dune Score', creators: 'Hans Zimmer', genre: 'Soundtrack' }, { status: 'To listen' });
    item({ kind: 'game', title: 'Astro Bot', year: 2024, genre: 'Platformer', hours_main: 12 }, { status: 'Playlist', tier: 'Next 10' }, [], [{ platform: 'PS5' }]);
  }
  // Books Insights: two years of reading, copied from Our Library up to 21 Dec
  if (over.charts) {
    const names = ['Desert', 'Found family', 'Survival', 'Heist', 'Grief', 'Politics', 'Winter', 'Rare'].map(name => put('tags', { name })), day = n => new Date(Date.UTC(2025, 0, 1) + n * 864e5).toISOString().slice(0, 10);
    for (let i = 0; i < 70; i++) {
      const run = i % 5 === 0 ? ['Dungeon Crawler Carl', 'Matt Dinniman'] : i % 7 === 0 ? ['Discworld', 'Terry Pratchett'] : i % 11 === 0 ? ['The Expanse', 'James S. A. Corey'] : [null, i % 3 ? 'Writer ' + i : 'Ana Énard'], at = i * 10 + 5;
      const b = item({ kind: 'book', title: 'Chart book ' + i, creators: run[1], series: run[0], year: i === 3 ? 1818 : 2026 - (i * 7) % 60, pages: 250 + (i * 37) % 400, genre: i % 5 ? 'Crime' : 'Fantasy' }, { status: 'Finished', rating: i % 5 ? 2.5 + (i % 4) / 2 : 5 }, [{ started: day(at - 5), finished: day(at), rating: 3 }]);
      put('work_tags', { work: b.w, tag: names[i % 7] }); if (i < 4) put('work_tags', { work: b.w, tag: names[7] });
    }
    for (let i = 0; i < 720; i++) if (i % 9 || i > 700) put('log', { date: day(i), read: null, amount: 15 + (i * 29) % 90, unit: 'pages', reached: null, minutes: null, source: 'kobo', title: 'Chart book', logged_at: null, legacy_book_id: 1 });
    put('series', { series: 'Dungeon Crawler Carl', author: 'Matt Dinniman', released: 20, wiki: null });
    put('settings', { key: 'streakStartDate', value: '2024-12-01', note: null }); put('settings', { key: 'streakMinPages', value: '1', note: null }); put('settings', { key: 'yearBookGoal', value: '50', note: null });
  }
  // Films: enough to need three pages
  const f = item({ kind: 'film', title: 'Dune: Part Two', year: 2024, legacy_id: 4, creators: 'Denis Villeneuve', imdb: 'tt1' }, { status: 'Watched', rating: 10, old_rating: 9 }, [{ finished: '2024-03-20', how: 'Cinema', rating: 10 }, { finished: '2026-12-21', how: 'Plex', rating: 9.5 }], [{ format: '4K' }]);
  const dv = put('people', { name: 'Denis Villeneuve', kind: 'person', origin: null, followed: false, want_live: false, notes: null });
  put('credits', { work: f.w, person: dv, role: 'Director', sort_order: 1 });
  const soon = item({ kind: 'film', title: 'Boxing Day Film', release_date: '2026-12-26' }, { status: 'Watchlist', tier: 'Next 10', tier_order: 2, cant_find: true });
  put('release_dates', { work: soon.w, kind: 'Cinema', region: 'AU', date: '2026-12-26', year: null });
  item({ kind: 'film', title: 'Too Far Off', release_date: '2027-03-01' }, { status: 'Watchlist', tier: 'Next 10', tier_order: 1 });
  for (let i = 1; i <= 2300; i++) item({ kind: 'film', title: 'Sample film ' + i, year: 1950 + i % 70 }, { status: i % 3 ? 'Watched' : 'Watchlist', rating: i % 3 ? i % 10 + 1 : null }, i % 3 ? [{ rating: i % 10 + 1 }] : []);
  put('settings', { key: 'migrationLocked', value: 'true', note: null });
  put('settings', { key: 'lastDownload', value: '2026-09-20T02:00:00.000Z', note: null });
  put('tags', { name: 'Desert' }); put('work_tags', { work: f.w, tag: 1 });
  put('gig_acts', { gig: 1, person: band, headliner: true, setlist: [{ song: 'Tomorrow' }] });
  return db;
}

export function makeFake(opts = {}) {
  const w = { db: opts.db || sample(), calls: [], writes: [], n: 0, good: new Set(), rt: null, code: '123456', password: 'pw', email: 'me@example.test', exposed: true, short: null, offline: false, delay: 0 };
  const session = () => { w.n++; const at = `h.${b64({ email: w.email, n: w.n })}.s`; w.good = new Set([at]); w.rt = 'rt' + w.n; return { access_token: at, refresh_token: w.rt, expires_in: 3600 }; };
  w.session = session;
  const test = (v, cond) => {
    const i = cond.indexOf('.'), op = cond.slice(0, i), x = cond.slice(i + 1);
    if (cond === 'not.is.null') return v != null;
    if (v == null) return false;
    if (op === 'in') return (x.slice(1, -1).match(/"(?:[^"\\]|\\.)*"|[^,]+/g) || []).map(y => y[0] === '"' ? y.slice(1, -1).replace(/\\(.)/g, '$1') : y).includes(String(v));
    if (op === 'eq') return String(v) === x; if (op === 'gte') return String(v) >= x; if (op === 'lte') return String(v) <= x;
    throw new Error('filter not in the fake: ' + cond);
  };
  w.handle = async route => {
    const q = route.request(), u = new URL(q.url()), cors = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*, authorization, apikey, content-type, prefer, accept-profile, content-profile', 'access-control-allow-methods': '*', 'access-control-expose-headers': 'content-range' };
    const send = (status, body, headers = {}) => route.fulfill({ status, headers: { ...cors, 'content-type': 'application/json', ...headers }, body: body === undefined ? '' : JSON.stringify(body) });
    if (q.method() === 'OPTIONS') return send(204);
    if (w.offline) return route.abort();
    if (w.delay) await new Promise(r => setTimeout(r, w.delay));
    const body = q.postData() ? JSON.parse(q.postData()) : null, head = q.headers();
    w.calls.push(q.method() + ' ' + u.pathname + u.search);
    if (u.pathname === '/auth/v1/otp') { w.redirect = u.searchParams.get('redirect_to'); w.otp = body; return body.email === w.email ? send(200, {}) : send(422, { error_code: 'otp_disabled' }); }
    if (u.pathname === '/auth/v1/verify') return body.token === w.code && body.email === w.email ? send(200, session()) : send(403, { error_code: 'otp_expired' });
    if (u.pathname === '/auth/v1/logout') return send(204);
    if (u.pathname === '/auth/v1/token') {
      if (u.searchParams.get('grant_type') === 'password') return body.password === w.password && body.email === w.email ? send(200, session()) : send(400, { error_code: 'invalid_credentials' });
      return body.refresh_token === w.rt ? send(200, session()) : send(400, { error_code: 'refresh_token_not_found' });
    }
    if (!w.good.has((head.authorization || '').slice(7))) return send(401, { message: 'JWT expired' });
    if (u.pathname === '/functions/v1/lookup') {                 // the real function, with made-up answers from the sources
      if (w.noLookup) return send(404, { code: 'NOT_FOUND', message: 'Requested function was not found' });
      if (w.beforeLookup) await w.beforeLookup(body);
      const r = await handle(new Request('http://x/', { method: 'POST', headers: { authorization: head.authorization, apikey: head.apikey }, body: q.postData() }), k => (w.keys || KEYS)[k]);
      return route.fulfill({ status: r.status, headers: { ...cors, 'content-type': 'application/json' }, body: await r.text() });
    }
    if (!w.exposed) return send(406, { code: 'PGRST106', message: 'The schema must be one of the following: public' });
    if ((head['accept-profile'] || head['content-profile']) !== 'hub') throw new Error('not the hub schema');
    if (u.pathname === '/rest/v1/rpc/save') {
      if (w.noSave) return send(404, { code: 'PGRST202', message: 'Could not find the function hub.save(changes) in the schema cache' });
      w.writes.push({ save: body.changes });
      const [status, answer] = saveInto(w.db, body.changes, w);
      if (w.dropAnswer) { w.dropAnswer = false; return route.abort(); }      // saved, but the reply never arrives
      return send(status, answer);
    }
    if (u.pathname === '/rest/v1/rpc/fill_in' || u.pathname === '/rest/v1/rpc/refresh_status') {       // supabase/08-refresh.sql; what may change is tested in tests/sql
      if (w.noRefresh) return send(404, { code: 'PGRST202', message: 'Could not find the function in the schema cache' });
      if (u.pathname.endsWith('status')) return send(200, w.status || { total: 0, checked: 0, last: null, failed: 0, why: null, unsure: [], changes: [] });
      const x = w.db.works.find(y => y.row_id === body.p_work); let n = 0; w.writes.push({ fill: body });
      for (const [k, v] of Object.entries(body.p_details.work)) if (!x.locked.includes(k) && (x[k] == null || (body.p_replace && !['title', 'creators'].includes(k))) && x[k] !== v) { x[k] = v; n++; }
      return send(200, n);
    }
    if (/rpc\/(delete|restore)_title$/.test(u.pathname)) {       // supabase/09-delete.sql; the real thing is tested in tests/sql
      if (w.noDelete) return send(404, { code: 'PGRST202', message: 'Could not find the function in the schema cache' });
      w.writes.push({ [u.pathname.split('/').pop()]: body });
      if (body.p_work) { const x = w.db.works.find(y => y.row_id === body.p_work); if (!x) return send(400, { code: 'P0002', message: 'That title is no longer in the hub.' });
        const reads = w.db.reads.filter(r => w.db.entries.some(e => e.work === x.row_id && e.row_id === r.entry)).map(r => r.row_id), kept = structuredClone(w.db), row_id = 1 + (w.last = (w.last || 0) + 1);
        saveInto(w.db, [...w.db.log.filter(l => reads.includes(l.read)).map(l => ({ op: 'delete', table: 'log', id: l.row_id })), { op: 'delete', table: 'works', id: x.row_id }]);
        w.db.deleted.push({ row_id, kind: x.kind, title: x.title, year: x.year, deleted_at: '2026-12-23T00:00:00Z' }); (w.bin = w.bin || {})[row_id] = kept; return send(200, row_id); }
      const kept = w.bin && w.bin[body.p_id]; if (!kept) return send(400, { code: 'P0002', message: 'That title has already been put back.' });
      w.db = { ...kept, deleted: w.db.deleted.filter(d => d.row_id !== body.p_id) }; delete w.bin[body.p_id]; return send(200, { id: 1, kind: 'film' });
    }
    if (w.noDelete && u.pathname.endsWith('/deleted')) return send(404, { code: 'PGRST205', message: 'Could not find the table in the schema cache' });
    if (w.noRefresh && ['checks', 'changes'].includes(u.pathname.split('/').pop())) return send(404, { code: 'PGRST205', message: 'Could not find the table in the schema cache' });
    const table = u.pathname.split('/').pop(); let rows = w.db[table];
    if (!rows) return send(404, { message: 'no table ' + table });
    if (q.method() !== 'GET') {
      w.writes.push({ method: q.method(), url: u.pathname + u.search, body, prefer: head.prefer });
      const old = rows.find(r => r.key === body.key); if (old) old.value = body.value; else rows.push({ row_id: rows.length + 1, user_id: 'u1', note: null, ...body });
      return send(201);
    }
    if (w.noLists || w.noWatch) rows = rows.map(r => Object.fromEntries(Object.entries(r).filter(([k]) => !lacks(w, table, k))));
    { const gone = (u.searchParams.get('select') || '').split(',').find(k => lacks(w, table, k)); if (gone) return send(400, { code: '42703', message: `column ${table}.${gone} does not exist` }); }
    const P = u.searchParams;
    for (const [k, v] of P) if (!['select', 'order', 'limit', 'offset'].includes(k)) rows = rows.filter(r => test(r[k], v));
    for (const o of (P.get('order') || '').split(',').filter(Boolean).reverse()) { const [k, dir] = o.split('.'); rows = [...rows].sort((a, b) => (a[k] < b[k] ? -1 : a[k] > b[k] ? 1 : 0) * (dir === 'desc' ? -1 : 1)); }
    const total = rows.length, off = Number(P.get('offset') || 0); rows = rows.slice(off, off + Math.min(1000, Number(P.get('limit') || 1000)));
    if (w.short === table && off) rows = rows.slice(5);
    const sel = P.get('select'); if (sel && sel !== '*') rows = rows.map(r => Object.fromEntries(sel.split(',').map(c => { if (!(c in r)) throw new Error(`${table} has no ${c} in the fake`); return [c, r[c]]; })));
    return send(200, rows, { 'content-range': `${rows.length ? off + '-' + (off + rows.length - 1) : '*'}/${total}` });
  };
  return w;
}

/* The real columns, from the schema itself, so a made-up one fails here as it would there. */
const SQL = fs.readFileSync(new URL('../../supabase/01-schema.sql', import.meta.url), 'utf8');
const COLS = Object.fromEntries(TABLES.map(t => [t, new Set([...((new RegExp(`create table if not exists hub\\.${t} \\(([\\s\\S]*?)\\n\\);`).exec(SQL) || [])[1] || '').matchAll(/^  ([a-z_]+)\s+(?:bigint|uuid|integer|text|date|numeric|boolean|timestamp)/gm)].map(m => m[1]))]));
for (const f of ['11-lists', '12-watch']) for (const [, t, k] of fs.readFileSync(new URL(`../../supabase/${f}.sql`, import.meta.url), 'utf8').matchAll(/alter table hub\.(\w+)\s+add column if not exists (\w+)/g)) (COLS[t].added = COLS[t].added || new Map()).set(k, f), COLS[t].add(k);
const lacks = (w, t, k) => { const f = COLS[t]?.added?.get(k); return !!f && (w.noLists || (w.noWatch && f === '12-watch')); };      // before that file is run
/* hub.save (supabase/07-save.sql): all of it or none, and only if what was there is still there. */
function saveInto(db, changes, w = {}) {
  const next = {}, ids = [], rows = t => next[t] = next[t] || structuredClone(db[t]), same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
  const drop = (t, row) => { const all = rows(t); all.splice(all.indexOf(row), 1); for (const [sub, k] of CASCADE[t] || []) for (const x of rows(sub).filter(y => y[k] === row.row_id)) drop(sub, x); };
  if (changes.length > 50) return [400, { code: '22023', message: 'Nothing to save, or too much at once.' }];
  for (const c of changes) {
    const all = rows(c.table), set = { ...c.set }; for (const [k, n] of Object.entries(c.ref || {})) set[k] = ids[n];
    if (c.op === 'insert') { if ((c.table === 'works' && all.some(r => r.id === set.id)) || (c.table === 'goals' && all.some(r => ['kind', 'year', 'unit'].every(k => r[k] === set[k]))) || (c.table === 'lists' && all.some(r => r.name === set.name || (set.year && r.year === set.year)))) return [409, { code: '23505', message: 'duplicate key value violates unique constraint' }];
      for (const k of Object.keys(set)) if (!COLS[c.table].has(k) || lacks(w, c.table, k)) return [400, { code: '42703', message: `column "${k}" of ${c.table} does not exist` }];
      const id = Math.max(0, ...all.map(r => r.row_id)) + 1; all.push({ row_id: id, user_id: 'u1', ...blankRow[c.table], ...set }); ids.push(id); continue; }
    const row = all.find(r => r.row_id === c.id), clash = !row || Object.entries(c.was || {}).some(([k, v]) => !same(row[k], v));
    if (c.op === 'update' && Object.keys(c.set).some(k => !(k in c.was))) return [400, { code: '22023', message: 'An update has to say what was there.' }];
    if (clash) return [409, { code: 'PT409', message: 'That has changed since you opened it.' }];
    if (c.op === 'update') Object.assign(row, set); else drop(c.table, row);
    ids.push(c.id);
  }
  Object.assign(db, next); return [200, ids];
}
