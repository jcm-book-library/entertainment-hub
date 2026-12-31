// @ts-nocheck
// lookup: the hub's one way of asking the outside world about a title (SPEC section 7). A Supabase Edge Function.
// Setting it up, click by click: docs/SETUP-LOOKUP.md. Paste this whole file into the Supabase function editor.
//
//   { kind: 'film', q: 'dune 2021' }  ->  { results: [{ id, title, creators, year, cover, note }] }
//   { kind: 'film', id: '438631' }    ->  { work: {columns of hub.works}, covers: [], credits: [], seasons: [], release_dates: [], tracks: [], missed: [] }
//
//   { kind: 'film', watch: '438631' } ->  { on: ['Stan', 'Prime (Paid)'], link }: where it is in Australia now (JustWatch's list, by way of TMDB)
//
//   { refresh: true }, from the database's own clock (supabase/08-refresh.sql): checks a batch of titles and hands the details back.
//
// It has no key to the hub. The app saves what it's given; the refresh hands details to the database, which decides
// what may change. Keys for the sources live in the function's secrets:
//   TMDB_TOKEN (films, TV) · TWITCH_CLIENT_ID and TWITCH_CLIENT_SECRET (games) · GOOGLE_BOOKS_KEY (optional, more on books)
// It answers only someone whose own hub has data in it, so nobody else can use up the keys.

const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const json = (status, body) => new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });
class Say extends Error { status; code; constructor(status, code, message) { super(message); this.status = status; this.code = code; } }

const DAY = /^\d{4}-\d{2}-\d{2}$/;
const day = s => { const d = String(s || '').slice(0, 10); return DAY.test(d) ? d : null; };
const yearOf = s => { const m = /^(\d{4})/.exec(String(s || '')); return m && Number(m[1]) > 1000 ? Number(m[1]) : null; };
const text = s => { const t = String(s ?? '').trim(); return t || null; };
const uniq = list => [...new Set(list.filter(Boolean))];
const today = () => new Date().toISOString().slice(0, 10);
const wait = ms => new Promise(r => setTimeout(r, ms));
const tidy = o => Object.fromEntries(Object.entries(o).filter(([, v]) => v !== null && v !== undefined && v !== ''));
const answer = (work, more = {}) => ({ work: tidy(work), covers: [], credits: [], seasons: [], release_dates: [], tracks: [], missed: [], ...more });
/* "dune 2021" can be a title and a year, or a title that ends in a number. */
const splitYear = q => { const m = /^(.+?)[\s,]+\(?(\d{4})\)?$/.exec(q); return m && Number(m[2]) >= 1880 && Number(m[2]) <= new Date().getFullYear() + 5 ? { q: m[1], year: Number(m[2]) } : null; };

/* One request to a source. Its own words and its keys never reach the app. */
async function ask(name, url, init: any = {}, tries = 1) {
  let r;
  try { r = await fetch(url, { ...init, signal: AbortSignal.timeout(9000) }); }
  catch (_) { if (tries > 0) return ask(name, url, init, tries - 1); throw new Say(502, 'source', `${name} didn't answer. Try again shortly.`); }
  if ((r.status === 429 || r.status === 503) && tries > 0) { await r.body?.cancel(); await wait(1300); return ask(name, url, init, tries - 1); }
  if (r.status === 404) { await r.body?.cancel(); throw new Say(404, 'gone', `${name} no longer has that one. Pick another match.`); }
  if (r.status === 401 || r.status === 403) { await r.body?.cancel(); throw new Say(502, 'key', `${name} refused the key. Check it in Supabase, under Edge Functions, Secrets.`); }
  if (!r.ok) { console.error(name, r.status, (await r.text().catch(() => '')).slice(0, 300)); throw new Say(502, 'source', `${name} had a problem (${r.status}). Try again shortly.`); }
  return r.json();
}
const key = (env, name, source) => { const v = text(env(name)); if (!v) throw new Say(503, 'nokey', `${source} needs its key: add ${name} in Supabase, under Edge Functions, Secrets.`); return v; };

/* ---------- films and TV: TMDB ---------- */
const TMDB = 'https://api.themoviedb.org/3';
const poster = (p, size) => p ? `https://image.tmdb.org/t/p/${size}${p}` : null;
function tmdb(env, path, params = {}) {
  const k = key(env, 'TMDB_TOKEN', 'TMDB'), q = new URLSearchParams({ language: 'en-AU', ...params }), short = /^[0-9a-f]{32}$/i.test(k);   // the short API key works as well as the long token
  if (short) q.set('api_key', k);
  return ask('TMDB', `${TMDB}/${path}?${q}`, short ? {} : { headers: { Authorization: 'Bearer ' + k } });
}
/* TMDB files stand-up and one-off specials as films. In TV they're looked for there too, and their ids start with "m:". */
async function tmdbRows(env, type, q) {
  const film = type === 'movie', id = /\btt\d{5,}\b/.exec(q); let rows;
  if (id) rows = (await tmdb(env, 'find/' + id[0], { external_source: 'imdb_id' }))[film ? 'movie_results' : 'tv_results'] || [];
  else {
    const y = splitYear(q), find = (query, more = {}) => tmdb(env, 'search/' + type, { query, include_adult: 'false', ...more }).then(b => b.results || []);
    const [whole, dated] = await Promise.all([find(q), y ? find(y.q, { [film ? 'year' : 'first_air_date_year']: String(y.year) }) : []]);
    rows = [...whole, ...dated];
  }
  const seen = new Set();
  return rows.filter(r => !seen.has(r.id) && seen.add(r.id)).slice(0, 12).map(r => ({ id: String(r.id), title: r.title || r.name, creators: null, year: yearOf(r.release_date || r.first_air_date), cover: poster(r.poster_path, 'w185'),
    note: text(r.original_title || r.original_name) !== text(r.title || r.name) ? text(r.original_title || r.original_name) : null }));
}
const specials = (env, q) => tmdbRows(env, 'movie', q).then(rows => rows.map(r => ({ ...r, id: 'm:' + r.id })));
async function showSearch(env, q) {
  const [shows, films] = await Promise.all([tmdbRows(env, 'tv', q), specials(env, q)]), names = [clean(q), clean(splitYear(q)?.q)], same = r => names.includes(clean(r.title));
  const all = [...shows, ...films.slice(0, 6).map(r => ({ ...r, note: ['Special or film', r.note].filter(Boolean).join(', ') }))];
  return [...all.filter(same), ...all.filter(r => !same(r))].slice(0, 16);                                    // the same name first, shows before films
}
async function tmdbSpecial(env, id) {
  const { work: w, credits } = await tmdbFilm(env, id), { budget, ...rest } = w, over = w.release_state === 'Out' || w.release_state === 'Cancelled';
  return answer({ ...rest, tmdb: 'm:' + w.tmdb, show_state: w.release_state === 'Cancelled' ? 'Cancelled' : over ? 'Ended' : null }, { credits });    // nothing more to come, so the weekly check leaves it be
}
async function tmdbFilm(env, id) {
  const d = await tmdb(env, 'movie/' + id, { append_to_response: 'credits,release_dates' }), au = ((d.release_dates?.results || []).find(x => x.iso_3166_1 === 'AU') || {}).release_dates || [];
  const first = types => au.filter(x => types.includes(x.type)).map(x => day(x.release_date)).filter(Boolean).sort()[0];
  const dates = [['Cinema', first([2, 3])], ['Digital', first([4])], ['Disc', first([5])]].filter(x => x[1]).map(([kind, date]) => ({ kind, date }));
  const out = first([2, 3]) || first([4, 5, 6]) || day(d.release_date), crew = d.credits?.crew || [], job = (...jobs) => uniq(crew.filter(c => jobs.includes(c.job)).map(c => c.name)), directors = job('Director');
  const credits = [['Director', directors], ['Star', uniq((d.credits?.cast || []).slice(0, 6).map(c => c.name))], ['Cinematographer', job('Director of Photography')], ['Composer', job('Original Music Composer')]].flatMap(([role, names]) => names.slice(0, 6).map(name => ({ role, name })));
  return answer({ title: d.title, creators: directors.join(', '), year: yearOf(d.release_date) || yearOf(out), release_date: out, runtime: d.runtime || null, budget: d.budget || null, genre: (d.genres || []).slice(0, 3).map(g => g.name).join(', '), synopsis: text(d.overview),
    studio: d.production_companies?.[0]?.name, tmdb: String(d.id), imdb: /^tt\d+$/.test(d.imdb_id || '') ? d.imdb_id : null, cover: poster(d.poster_path, 'w342'),
    release_state: d.status === 'Canceled' ? 'Cancelled' : out && out <= today() ? 'Out' : out ? 'Coming soon' : /Production/.test(d.status || '') ? 'In development' : 'Announced' }, { credits, release_dates: dates });
}
async function tmdbShow(env, id) {
  if (id.startsWith('m:')) return tmdbSpecial(env, id.slice(2));
  const d = await tmdb(env, 'tv/' + id, { append_to_response: 'credits,external_ids' }), start = day(d.first_air_date), makers = uniq((d.created_by || []).map(c => c.name)), next = day(d.next_episode_to_air?.air_date);
  return answer({ title: d.name, creators: makers.join(', '), year: yearOf(start), release_date: start, runtime: d.episode_run_time?.[0] || d.last_episode_to_air?.runtime || null, episodes: d.number_of_episodes || null, genre: (d.genres || []).slice(0, 3).map(g => g.name).join(', '), synopsis: text(d.overview),
    where_to_find: d.networks?.[0]?.name, studio: d.production_companies?.[0]?.name, tmdb: String(d.id), imdb: /^tt\d+$/.test(d.external_ids?.imdb_id || '') ? d.external_ids.imdb_id : null, cover: poster(d.poster_path, 'w342'), next_air: next && next >= today() ? next : null,
    show_state: ({ 'Returning Series': 'Returning', Ended: 'Ended', Canceled: 'Cancelled' })[d.status], release_state: start && start <= today() ? 'Out' : start ? 'Coming soon' : /Production/.test(d.status || '') ? 'In development' : 'Announced' },
  { credits: [...makers.map(name => ({ role: 'Creator', name })), ...uniq((d.credits?.cast || []).slice(0, 6).map(c => c.name)).map(name => ({ role: 'Star', name }))],
    seasons: (d.seasons || []).filter(s => s.season_number > 0).map(s => tidy({ number: s.season_number, episodes: s.episode_count || null, premiere: day(s.air_date), online: s.vote_average || null })) });
}

/* Where it can be watched in Australia now, in the hub's own words. Rent or buy says so; the free-to-air apps are FTA.
   Left out: channels sold inside another service, and Plex's public films, which aren't the ones on my own Plex. */
const SERVICE = [[/^netflix/i, 'Netflix'], [/^(hbo )?max\b/i, 'HBO Max'], [/^stan\b/i, 'Stan'], [/^apple tv/i, 'Apple TV'], [/^disney/i, 'Disney+'], [/^amazon/i, 'Prime'], [/^binge/i, 'BINGE'], [/^paramount/i, 'Paramount+'], [/^abc iview/i, 'ABC iView'],
  [/^sbs/i, 'SBS On Demand'], [/^tubi/i, 'Tubi'], [/^(7 ?plus|9 ?now|ten\b|10\b)/i, 'FTA'], [/^youtube/i, 'YouTube'], [/^google play/i, 'Google Play']], STORES = ['Apple TV', 'Prime', 'YouTube', 'Google Play'];
async function onNow(env, kind, id) {
  const film = kind === 'film' || id.startsWith('m:'), d = await tmdb(env, `${film ? 'movie' : 'tv'}/${id.replace('m:', '')}/watch/providers`), au = d.results?.AU || {};
  const names = (...lists) => lists.flatMap(l => au[l] || []).map(x => text(x.provider_name)).filter(n => n && !/channel$|^plex|youtube premium/i.test(n)).map(n => (SERVICE.find(([re]) => re.test(n)) || [0, n])[1]);
  const free = uniq(names('flatrate', 'free', 'ads')), paid = uniq(names('rent', 'buy')).filter(n => STORES.includes(n) && !free.includes(n)).map(n => n === 'Apple TV' || n === 'Prime' ? n + ' (Paid)' : n);
  return { on: [...free, ...paid], link: /^https:\/\/www\.themoviedb\.org\//.test(au.link || '') ? au.link : null };
}

/* ---------- games: IGDB, signed in through Twitch ---------- */
let twitch = { token: '', until: 0 };
async function igdb(env, path, query, again = true) {
  const id = key(env, 'TWITCH_CLIENT_ID', 'IGDB'), secret = key(env, 'TWITCH_CLIENT_SECRET', 'IGDB');
  if (twitch.until < Date.now()) {
    const t = await ask('Twitch', 'https://id.twitch.tv/oauth2/token', { method: 'POST', body: new URLSearchParams({ client_id: id, client_secret: secret, grant_type: 'client_credentials' }) }).catch(e => { throw e.message.includes('(400)') ? new Say(502, 'key', 'Twitch refused the key. Check TWITCH_CLIENT_ID and TWITCH_CLIENT_SECRET in Supabase, under Edge Functions, Secrets.') : e; });
    twitch = { token: t.access_token, until: Date.now() + Math.max(60, (t.expires_in || 3600) - 300) * 1000 };
  }
  try { return await ask('IGDB', 'https://api.igdb.com/v4/' + path, { method: 'POST', headers: { 'Client-ID': id, Authorization: 'Bearer ' + twitch.token, Accept: 'application/json' }, body: query }); }
  catch (e) { if (e.code === 'key' && again) { twitch = { token: '', until: 0 }; return igdb(env, path, query, false); } throw e; }   // the token ran out early
}
const box = (c, size) => c?.image_id ? `https://images.igdb.com/igdb/image/upload/${size}/${c.image_id}.jpg` : null;
const CONSOLE = { 'PlayStation 5': 'PS5', 'PlayStation 4': 'PS4', 'Nintendo Switch': 'Switch', 'Nintendo Switch 2': 'Switch 2', 'PC (Microsoft Windows)': 'PC' };
const fromStamp = s => s ? new Date(s * 1000).toISOString().slice(0, 10) : null;
async function igdbSearch(env, q) {
  const y = splitYear(q), find = s => igdb(env, 'games', `search "${s.replace(/["\\;]/g, ' ')}"; fields name,first_release_date,cover.image_id,platforms.name; where version_parent = null; limit 20;`);
  let rows = await find(q); if (y) rows = [...rows, ...(await find(y.q)).filter(g => yearOf(fromStamp(g.first_release_date)) === y.year)];
  const seen = new Set();
  return rows.filter(g => !seen.has(g.id) && seen.add(g.id)).slice(0, 12).map(g => ({ id: String(g.id), title: g.name, creators: null, year: yearOf(fromStamp(g.first_release_date)), cover: box(g.cover, 't_cover_small'), note: uniq((g.platforms || []).map(p => CONSOLE[p.name] || p.name)).slice(0, 4).join(', ') || null }));
}
async function igdbGame(env, id) {
  const missed = [];
  const [rows, beat] = await Promise.all([
    igdb(env, 'games', `fields name,summary,first_release_date,aggregated_rating,cover.image_id,genres.name,game_status.status,involved_companies.developer,involved_companies.publisher,involved_companies.company.name,release_dates.date,release_dates.y,release_dates.human,release_dates.platform.name,release_dates.release_region.region; where id = ${id};`),
    igdb(env, 'game_time_to_beats', `fields hastily,normally,completely,count; where game_id = ${id};`).catch(() => { missed.push('hours to beat'); return []; })]);
  const g = rows[0]; if (!g) throw new Say(404, 'gone', 'IGDB no longer has that one. Pick another match.');
  const who = k => uniq((g.involved_companies || []).filter(c => c[k]).map(c => c.company?.name)).slice(0, 2).join(', '), hrs = s => s ? Math.max(1, Math.round(s / 3600)) : null, t = beat[0] || {};
  /* A date is only a day when IGDB says so ("Nov 19, 2026"). "2026" and "Q4 2026" arrive as 31 December, which is a guess. */
  const place = x => ({ australia: 0, worldwide: 1, new_zealand: 2, europe: 3, north_america: 4 })[x.release_region?.region] ?? 5, best = new Map();
  for (const x of [...(g.release_dates || [])].sort((a, b) => place(a) - place(b))) {
    const kind = CONSOLE[x.platform?.name] || x.platform?.name, exact = /\d{1,2},? \d{4}$/.test(x.human || '') && /^[A-Z][a-z]+ \d/.test(x.human) ? fromStamp(x.date) : null;
    if (kind && (exact || x.y) && !best.has(kind)) best.set(kind, exact ? { kind, date: exact } : { kind, year: x.y });
  }
  const dates = [...best.values()], out = dates.map(x => x.date).filter(Boolean).sort()[0] || null, yr = yearOf(out) || Math.min(...dates.map(x => x.year).filter(Boolean), Infinity);
  return answer({ title: g.name, studio: who('developer'), publisher: who('publisher'), year: Number.isFinite(yr) ? yr : yearOf(fromStamp(g.first_release_date)), release_date: out, genre: (g.genres || []).slice(0, 3).map(x => x.name).join(', '), synopsis: text(g.summary), cover: box(g.cover, 't_cover_big'), igdb: String(g.id),
    critic_score: g.aggregated_rating ? Math.round(g.aggregated_rating) : null, hours_main: hrs(t.hastily || t.normally), hours_complete: hrs(t.completely), hours_count: t.count || null,
    release_state: /cancel/i.test(g.game_status?.status || '') ? 'Cancelled' : out ? (out <= today() ? 'Out' : 'Coming soon') : g.first_release_date && fromStamp(g.first_release_date) <= today() ? 'Out' : 'Announced' }, { release_dates: dates, missed });
}

/* ---------- music: MusicBrainz and the Cover Art Archive. One request a second, and a name to say who's asking. ---------- */
const agent = env => ({ headers: { Accept: 'application/json', 'User-Agent': `hub-lookup/1.0 (${text(env('LOOKUP_CONTACT')) || 'personal, one user'})` } });
const artist = list => (list || []).map(a => a.name + (a.joinphrase || '')).join('').trim() || null;
const front = (id, size) => `https://coverartarchive.org/release-group/${id}/front-${size}`;
async function albumSearch(env, q) {
  const b = await ask('MusicBrainz', 'https://musicbrainz.org/ws/2/release-group?' + new URLSearchParams({ query: q, dismax: 'true', fmt: 'json', limit: '25' }), agent(env), 2);
  const rank = g => g['primary-type'] === 'Album' ? 0 : g['primary-type'] === 'EP' ? 1 : 2;                  // albums before singles, each in the order given
  return (b['release-groups'] || []).map((g, i) => ({ g, i })).sort((a, c) => rank(a.g) - rank(c.g) || a.i - c.i).slice(0, 12).map(({ g }) => ({ id: g.id, title: g.title, creators: artist(g['artist-credit']), year: yearOf(g['first-release-date']), cover: front(g.id, 250),
    note: [g['primary-type'] !== 'Album' && g['primary-type'], ...(g['secondary-types'] || []), g.disambiguation].filter(Boolean).join(', ') || null }));
}
/* An album's opening lines on Wikipedia. MusicBrainz knows its Wikidata page, and that knows the article, so it's never guessed from a name. */
async function blurb(env, g) {
  const q = /\/(Q\d+)$/.exec((g.relations || []).find(r => r.type === 'wikidata')?.url?.resource || '')?.[1]; if (!q) return null;
  const d = await ask('Wikidata', 'https://www.wikidata.org/w/api.php?' + new URLSearchParams({ action: 'wbgetentities', ids: q, props: 'sitelinks', sitefilter: 'enwiki', format: 'json' }), agent(env)), page = d.entities?.[q]?.sitelinks?.enwiki?.title;
  if (!page) return null;
  const s = await ask('Wikipedia', 'https://en.wikipedia.org/api/rest_v1/page/summary/' + encodeURIComponent(page.replace(/ /g, '_')), agent(env)), t = s.type === 'standard' ? text(s.extract) : null;
  return t && t.length > 700 ? t.slice(0, Math.max(t.lastIndexOf('. ', 700) + 1, 0) || 700).trim() : t;
}
async function album(env, id) {
  const get = path => ask('MusicBrainz', 'https://musicbrainz.org/ws/2/' + path + '&fmt=json', agent(env), 2), missed = [];
  const g = await get(`release-group/${id}?inc=artist-credits+releases+media+genres+url-rels`), about = blurb(env, g).catch(() => { missed.push('the blurb'); return null; }), art = fetch(front(id, 500), { method: 'HEAD', redirect: 'manual', signal: AbortSignal.timeout(6000) }).then(r => r.status < 400 ? front(id, 500) : null).catch(() => null);
  const first = String(g['first-release-date'] || ''), releases = g.releases || [], formats = r => (r.media || []).map(m => m.format || '').join(' ');
  /* The tracks come from the first proper release, not a deluxe or a bootleg. */
  const pick = [...releases].sort((a, b) => Number(b.status === 'Official') - Number(a.status === 'Official') || String(a.date || '9999').localeCompare(String(b.date || '9999')))[0];
  let tracks = [], label = null;
  if (pick) {
    await wait(1100);
    try {
      const r = await get(`release/${pick.id}?inc=recordings+labels`); label = (r['label-info'] || []).map(x => x.label?.name).filter(Boolean)[0];
      tracks = (r.media || []).flatMap((m, i) => (m.tracks || []).map((t, n) => tidy({ disc: m.position || i + 1, position: t.position || n + 1, title: t.title, minutes: t.length ? Math.round(t.length / 600) / 100 : null })));
    } catch (_) { missed.push('the track list'); }
  }
  const cover = await art, synopsis = await about, date = day(first), types = g['secondary-types'] || [], genres = [...(g.genres || [])].sort((a, b) => (b.count || 0) - (a.count || 0)).slice(0, 2).map(x => x.name[0].toUpperCase() + x.name.slice(1)), mins = tracks.every(t => t.minutes) ? tracks.reduce((a, t) => a + t.minutes, 0) : 0;
  return answer({ title: g.title, creators: artist(g['artist-credit']), year: yearOf(first), release_date: date, genre: uniq([types.includes('Soundtrack') && 'Soundtrack', ...genres]).join(', '), label, synopsis, runtime: mins ? Math.round(mins) : null, vinyl_exists: releases.some(r => /vinyl/i.test(formats(r))) || null, mbid: g.id, cover,
    release_state: first ? (first <= today() ? 'Out' : 'Coming soon') : null }, { tracks, missed, credits: uniq((g['artist-credit'] || []).map(a => a.name)).map(name => ({ role: 'Artist', name, band: true })) });
}

/* ---------- books: Open Library, with Google Books filling gaps when it has a key ---------- */
const OL = 'https://openlibrary.org';
const isbnOf = q => { const x = q.replace(/[\s-]/g, '').toUpperCase(); return /^(\d{13}|\d{9}[\dX])$/.test(x) ? x : null; };
const googled = (env, q) => text(env('GOOGLE_BOOKS_KEY')) ? ask('Google Books', 'https://www.googleapis.com/books/v1/volumes?' + new URLSearchParams({ q, maxResults: '8', printType: 'books', key: text(env('GOOGLE_BOOKS_KEY')) }), {}, 0).then(b => b.items || []) : Promise.resolve([]);
const thumb = v => { const u = v.imageLinks?.thumbnail || v.imageLinks?.smallThumbnail; return u ? u.replace(/^http:/, 'https:').replace(/&edge=curl/, '') : null; };
const plain = s => text(String(s || '').replace(/<[^>]*>/g, ' ').replace(/[ \t]+/g, ' '));
const olFields = 'key,title,author_name,first_publish_year,cover_i,number_of_pages_median';
async function bookSearch(env, q) {
  const isbn = isbnOf(q); let rows = [], err = null;
  try { rows = (await ask('Open Library', `${OL}/search.json?` + new URLSearchParams({ q: isbn ? 'isbn:' + isbn : q, fields: olFields, limit: '12' }), agent(env))).docs || []; } catch (e) { err = e; }
  const found = rows.map(d => ({ id: String(d.key).split('/').pop(), title: d.title, creators: (d.author_name || []).slice(0, 3).join(', ') || null, year: d.first_publish_year || null, cover: d.cover_i ? 'ol:' + d.cover_i : null, note: d.number_of_pages_median ? `${d.number_of_pages_median} pages` : null }));
  if (found.length < 4) for (const { id, volumeInfo: v } of await googled(env, isbn ? 'isbn:' + isbn : q).catch(() => [])) if (v?.title) found.push({ id: 'g:' + id, title: v.title, creators: (v.authors || []).join(', ') || null, year: yearOf(v.publishedDate), cover: thumb(v), note: 'Google Books' });
  if (!found.length && err) throw err;
  return found.slice(0, 12);
}
const isbn13 = v => (v.industryIdentifiers || []).find(x => x.type === 'ISBN_13')?.identifier || null;
async function book(env, id) {
  if (id.startsWith('g:')) {
    const v = (await ask('Google Books', `https://www.googleapis.com/books/v1/volumes/${encodeURIComponent(id.slice(2))}?key=${encodeURIComponent(key(env, 'GOOGLE_BOOKS_KEY', 'Google Books'))}`)).volumeInfo || {}, people = v.authors || [];
    return answer({ title: v.title, creators: people.join(', '), year: yearOf(v.publishedDate), pages: v.pageCount || null, publisher: v.publisher, isbn: isbn13(v), synopsis: plain(v.description), cover: thumb(v), type: 'Book' }, { covers: [thumb(v)].filter(Boolean), credits: uniq(people).map(name => ({ role: 'Author', name })) });
  }
  const missed = [], say = what => () => { missed.push(what); return null; };
  const [s, w, ed] = await Promise.all([ask('Open Library', `${OL}/search.json?` + new URLSearchParams({ q: 'key:/works/' + id, fields: olFields, limit: '1' }), agent(env)),
    ask('Open Library', `${OL}/works/${id}.json`, agent(env)).catch(say('the synopsis')), ask('Open Library', `${OL}/works/${id}/editions.json?limit=100`, agent(env)).catch(say('the series and publisher'))]);
  const d = (s.docs || [])[0]; if (!d && !w) throw new Say(404, 'gone', 'Open Library no longer has that one. Pick another match.');
  const title = d?.title || w.title, people = (d?.author_name || []).slice(0, 5), all = ed?.entries || [], english = all.filter(e => (e.languages || []).some(l => l.key === '/languages/eng')), some = english.length ? english : all;
  const good = some.find(e => e.isbn_13?.length && e.publishers?.length && e.number_of_pages) || some.find(e => e.isbn_13?.length) || some[0] || {};
  /* "Dungeon Crawler Carl #5", "Dungeon Crawler Carl (5)", "Dungeon Crawler Carl ; bk. 5" */
  let series = null, series_num = null;
  for (const x of some.flatMap(e => e.series || [])) { const m = /^(.*?)[\s,;:(\[-]*(?:#|\bbook\b|\bbk\.?|\bvol(?:ume)?\.?|\bno\.?)?\s*(\d+(?:\.\d+)?)\s*[)\]]?\.?$/i.exec(String(x).trim()); if (m && text(m[1])) { series = m[1].trim(); series_num = Number(m[2]); break; } series = series || text(String(x).replace(/[\s;,(]+$/, '')); }
  const covers = uniq([d?.cover_i, ...(w?.covers || []), ...some.flatMap(e => e.covers || [])].filter(n => n > 0)).slice(0, 6).map(n => 'ol:' + n);
  let synopsis = plain(typeof w?.description === 'object' ? w.description?.value : w?.description), pages = d?.number_of_pages_median || good.number_of_pages || null, publisher = good.publishers?.[0] || null, isbn = good.isbn_13?.[0] || null;
  if (!synopsis || !pages || !covers.length) {                                                                  // gaps only; no key, no help, no fuss
    const v = (await googled(env, `intitle:"${title}"` + (people[0] ? ` inauthor:"${people[0]}"` : '')).catch(() => []))[0]?.volumeInfo;
    if (v) { synopsis = synopsis || plain(v.description); pages = pages || v.pageCount || null; publisher = publisher || v.publisher || null; isbn = isbn || isbn13(v); if (thumb(v)) covers.push(thumb(v)); }
  }
  return answer({ title, creators: people.join(', '), year: d?.first_publish_year || yearOf(w?.first_publish_date), pages, series, series_num, publisher, isbn, synopsis, cover: covers[0], ol_work: id, type: 'Book' }, { covers, missed, credits: uniq(people).map(name => ({ role: 'Author', name })) });
}

/* ---------- the front door ---------- */
const SOURCE = {
  book: { search: bookSearch, get: book, id: /^(OL\d+W|g:[\w-]{5,40})$/ },
  film: { search: (env, q) => tmdbRows(env, 'movie', q), get: tmdbFilm, id: /^\d{1,10}$/ },
  tv: { search: showSearch, get: tmdbShow, id: /^(m:)?\d{1,10}$/ },
  game: { search: igdbSearch, get: igdbGame, id: /^\d{1,10}$/ },
  album: { search: albumSearch, get: album, id: /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/ }
};
/* Whoever is asking has to be signed in, with a hub of their own. The database decides, using their own sign-in. */
const known = new Map();
async function mine(req, env) {
  const auth = req.headers.get('authorization') || '', apikey = req.headers.get('apikey') || env('SUPABASE_ANON_KEY') || '';
  if (!/^Bearer [\w-]+\.[\w-]+\.[\w-]+$/i.test(auth)) throw new Say(401, 'signin', 'Sign in first.');
  if ((known.get(auth) || 0) > Date.now()) return;
  let r;
  try { r = await fetch(`${env('SUPABASE_URL')}/rest/v1/settings?select=row_id&key=eq.migrationLocked&limit=1`, { headers: { apikey, Authorization: auth, 'Accept-Profile': 'hub' }, signal: AbortSignal.timeout(8000) }); }
  catch (_) { throw new Say(502, 'source', 'Couldn\'t check the sign-in. Try again shortly.'); }
  if (r.status === 401) throw new Say(401, 'signin', 'Sign in first.');
  if (!r.ok) throw new Say(r.status === 403 ? 403 : 502, r.status === 403 ? 'notyours' : 'source', r.status === 403 ? 'This is private.' : 'Couldn\'t check the sign-in. Try again shortly.');
  const rows = await r.json(); if (!Array.isArray(rows) || !rows.length) throw new Say(403, 'notyours', 'This is private.');
  if (known.size > 50) known.clear();
  known.set(auth, Date.now() + 5 * 60e3);
}
/* ---------- the weekly refresh ----------
   The database's clock calls with a random key only the database knows. That key opens two doors there: what's due, and here's what I found. */
const clean = s => String(s || '').normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/['’`]/g, '').replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
/* Which match is certainly this title? The same name, and about the same year. Anything less is left for a person to pick. */
function sure(w, rows) {
  const name = clean(w.title), seen = new Set(), near = rows.filter(r => !seen.has(r.id) && seen.add(r.id) && (clean(r.title) === name || (w.kind !== 'game' && w.kind !== 'album' && clean(r.note) === name)) && (!w.year || (r.year && Math.abs(r.year - w.year) <= 1)));
  const exact = w.year ? near.filter(r => r.year === w.year) : [];
  return exact.length === 1 ? exact[0].id : !exact.length && near.length === 1 ? near[0].id : null;
}
function sureAlbum(w, rows) {
  const name = clean(w.title), who = clean(w.creators), mine = rows.filter(r => { const a = clean(r.creators); return clean(r.title) === name && who && a && (a.includes(who) || who.includes(a)); });
  const plainOnes = mine.filter(r => !r.note), some = plainOnes.length ? plainOnes : mine, exact = some.filter(r => w.year && r.year === w.year);   // a plain album before its live version or single
  return some.length === 1 ? some[0].id : exact.length === 1 ? exact[0].id : null;
}
async function match(env, w) {
  const s = SOURCE[w.kind], own = w[{ film: 'tmdb', tv: 'tmdb', game: 'igdb', album: 'mbid' }[w.kind]];
  if (own && s.id.test(own)) return own;
  if (w.kind === 'album') { const rows = await s.search(env, [w.title, w.creators].filter(Boolean).join(' ')); return sureAlbum(w, rows); }
  if ((w.kind === 'film' || w.kind === 'tv') && /^tt\d{5,}$/.test(w.imdb || '')) { const [hit] = await s.search(env, w.imdb); if (hit) return hit.id; }
  /* A show is looked for among shows first. Only with a year to go by is it looked for among films. */
  const by = async search => (w.year && sure(w, await search(env, `${w.title} ${w.year}`))) || sure(w, await search(env, w.title));
  if (w.kind !== 'tv') return by(s.search);
  return await by((e, q) => tmdbRows(e, 'tv', q)) || (w.year ? by(specials) : null);
}
async function refresh(req, env) {
  const p_key = req.headers.get('x-refresh-key') || '', apikey = req.headers.get('apikey') || env('SUPABASE_ANON_KEY') || '';
  const door = async (name, body) => {
    const r = await fetch(`${env('SUPABASE_URL')}/rest/v1/rpc/${name}`, { method: 'POST', headers: { apikey, 'Content-Type': 'application/json', 'Content-Profile': 'public' }, body: JSON.stringify({ p_key, ...body }), signal: AbortSignal.timeout(15000) });
    if (r.status === 401 || r.status === 403) { await r.body?.cancel(); throw new Say(403, 'notyours', 'This is private.'); }
    if (!r.ok) { console.error(name, r.status, (await r.text().catch(() => '')).slice(0, 300)); throw new Say(502, 'source', 'The hub\'s database had a problem.'); }
    return r.json();
  };
  const until = Date.now() + 55e3, count = { ok: 0, unsure: 0, error: 0, gone: 0 };
  const one = async w => {
    let result = 'ok', note = null, details = null;
    try { const id = await match(env, w); if (id) details = await SOURCE[w.kind].get(env, id); else { result = 'unsure'; note = 'No certain match'; } }
    catch (e) { result = e.code === 'gone' ? 'unsure' : 'error'; note = e instanceof Say ? e.message : 'Something went wrong in lookup.'; if (!(e instanceof Say)) console.error(e); }
    const said = await door('hub_refresh_save', { p_work: w.work, p_result: result, p_note: note, p_details: details }); count[said] = (count[said] || 0) + 1;
  };
  const queue = async (list, pause = 0) => { for (const w of list) { if (pause) await wait(pause); await one(w); } };
  /* Films and shows three at a time; IGDB and MusicBrainz ask to be taken slowly. */
  for (let round = 0; round < 4 && Date.now() < until; round++) {
    const due = await door('hub_refresh_due', { p_n: 10 }); if (!due.length) break;
    const screen = due.filter(w => w.kind === 'film' || w.kind === 'tv');
    await Promise.all([0, 1, 2].map(i => queue(screen.filter((_, n) => n % 3 === i))).concat(queue(due.filter(w => w.kind === 'game'), 300), queue(due.filter(w => w.kind === 'album'), 1100)));
  }
  return json(200, count);
}
export async function handle(req, env) {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
  try {
    if (req.method !== 'POST') throw new Say(405, 'bad', 'Ask with POST.');
    if (req.headers.get('x-refresh-key')) return await refresh(req, env);
    await mine(req, env);
    const b = await req.json().catch(() => null), s = b && Object.hasOwn(SOURCE, b.kind) ? SOURCE[b.kind] : null;
    if (!s) throw new Say(400, 'bad', 'Which section?');
    if (b.id != null) { if (!s.id.test(String(b.id))) throw new Say(400, 'bad', 'That isn\'t one of the matches.'); return json(200, await s.get(env, String(b.id))); }
    if (b.watch != null) { if (!['film', 'tv'].includes(b.kind) || !s.id.test(String(b.watch))) throw new Say(400, 'bad', 'That isn\'t one of the matches.'); return json(200, await onNow(env, b.kind, String(b.watch))); }
    const q = String(b.q || '').replace(/\s+/g, ' ').trim().slice(0, 200); if (q.length < 2) throw new Say(400, 'bad', 'Type a bit more.');
    return json(200, { results: await s.search(env, q) });
  } catch (e) {
    if (e instanceof Say) return json(e.status, { code: e.code, error: e.message });
    console.error(e); return json(500, { code: 'bug', error: 'Something went wrong in lookup.' });
  }
}
const deno = (globalThis as any).Deno; if (deno) deno.serve(req => handle(req, name => deno.env.get(name)));
