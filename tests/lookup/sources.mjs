// Made-up answers in the shape each source really uses, so lookup can be tested without the internet or any keys.
export const KEYS = { SUPABASE_URL: 'https://db.test', TMDB_TOKEN: 'long.tmdb.token', TWITCH_CLIENT_ID: 'cid', TWITCH_CLIENT_SECRET: 'sec' };
const crew = (job, name) => ({ job, name }), RG = '11111111-2222-3333-4444-555555555555', RG2 = '11111111-2222-3333-4444-666666666666';
const stamp = d => Date.parse(d + 'T00:00:00Z') / 1000;
export const seen = []; export const say = { fail: null, owner: true };
const film = { id: 700, title: 'Signal Bay', original_title: 'Signal Bay', release_date: '2024-05-01', overview: 'A lighthouse keeper hears a voice.', runtime: 111, budget: 5000000, status: 'Released', imdb_id: 'tt7000001', poster_path: '/sb.jpg', genres: [{ name: 'Drama' }, { name: 'Mystery' }], production_companies: [{ name: 'Tin Shed' }],
  credits: { cast: [{ name: 'Zendaya' }, { name: 'Ana "Ace" O\'Neil' }, { name: 'Bo, Jr.' }], crew: [crew('Director', 'Ana Énard'), crew('Director of Photography', 'Lee Lens'), crew('Original Music Composer', 'Hans Zimmer'), crew('Gaffer', 'Nobody')] },
  release_dates: { results: [{ iso_3166_1: 'US', release_dates: [{ type: 3, release_date: '2024-05-01T00:00:00.000Z' }] }, { iso_3166_1: 'AU', release_dates: [{ type: 1, release_date: '2024-04-01T00:00:00.000Z' }, { type: 3, release_date: '2024-06-06T00:00:00.000Z' }, { type: 5, release_date: '2024-10-01T00:00:00.000Z' }] }] } };
const show = { id: 800, name: 'Night Ferry', first_air_date: '2022-02-02', overview: 'Crossings.', status: 'Returning Series', episode_run_time: [], last_episode_to_air: { runtime: 48 }, next_episode_to_air: { air_date: '2099-01-10' }, number_of_episodes: 16, poster_path: null, genres: [{ name: 'Drama' }], networks: [{ name: 'Stan' }], production_companies: [], created_by: [{ name: 'Kim Maker' }], external_ids: { imdb_id: 'tt8000001' }, credits: { cast: [{ name: 'Kim Maker' }, { name: 'Sol Star' }] },
  seasons: [{ season_number: 0, episode_count: 3, air_date: null }, ...Array.from({ length: 60 }, (_, i) => ({ season_number: i + 1, episode_count: 8, air_date: '2022-02-02', vote_average: 7.9 }))] };
const game = { id: 900, name: 'Lantern Deep', summary: 'Down you go.', first_release_date: stamp('2025-03-04'), aggregated_rating: 84.6, cover: { image_id: 'co1' }, genres: [{ name: 'Adventure' }], involved_companies: [{ developer: true, publisher: false, company: { name: 'Small Lamp' } }, { developer: false, publisher: true, company: { name: 'Big Lamp' } }],
  release_dates: [{ date: stamp('2025-03-04'), y: 2025, human: 'Mar 04, 2025', platform: { name: 'PlayStation 5' }, release_region: { region: 'europe' } }, { date: stamp('2025-03-05'), y: 2025, human: 'Mar 05, 2025', platform: { name: 'PlayStation 5' }, release_region: { region: 'australia' } }, { date: stamp('2027-12-31'), y: 2027, human: 'Q4 2027', platform: { name: 'Nintendo Switch 2' } }] };
const later = { id: 901, name: 'Some Day Game', first_release_date: stamp('2098-12-31'), release_dates: [{ date: stamp('2098-12-31'), y: 2098, human: '2098', platform: { name: 'PlayStation 5' } }] };
const J = b => [200, b];
function answer(u, init) {
  const p = u.searchParams, at = u.host + u.pathname;
  if (u.host === 'db.test' && u.pathname.includes('/rpc/')) { const b = JSON.parse(init.body); if (b.p_key !== 'k'.repeat(64)) return [401, {}];
    if (u.pathname.endsWith('due')) return J(say.due.splice(0, b.p_n)); say.saved.push(b); return J(b.p_result); }
  if (u.host === 'db.test') return say.owner ? J([{ row_id: 1 }]) : J([]);
  if (at.startsWith('api.themoviedb.org/3/')) {
    if ((init.headers || {}).Authorization !== 'Bearer long.tmdb.token' && p.get('api_key') !== 'a'.repeat(32)) return [401, {}];
    const path = u.pathname.slice(2), q = (p.get('query') || '').toLowerCase();
    if (path === '/search/movie') return J({ results: q === 'signal bay' ? [film, { id: 701, title: 'Signal Bay', release_date: '1961-01-01', original_title: 'La Baie', poster_path: null }].filter(f => !p.get('year') || f.release_date.startsWith(p.get('year'))) : q === 'la baie' ? [{ id: 701, title: 'Signal Bay', release_date: '1961-01-01', original_title: 'La Baie' }] : q === 'ana live: loud' ? [{ id: 710, title: 'Ana Live: Loud', release_date: '2016-07-01', poster_path: '/al.jpg' }] : q === 'night ferry' ? [{ id: 711, title: 'Night Ferry', release_date: '2022-01-01' }] : q === 'arrakis nights' ? [{ id: 702, title: 'Arrakis Nights', release_date: '2021-10-10' }] : [] });
    if (path === '/find/tt7000001') return J({ movie_results: [film], tv_results: [] });
    if (path === '/search/tv') return J({ results: q === 'night ferry' ? [show] : [] });
    if (path === '/movie/700/watch/providers') { const n = (...a) => a.map(provider_name => ({ provider_name })); return J({ results: { US: { flatrate: n('Hulu') }, AU: { link: 'https://www.themoviedb.org/movie/700-signal-bay/watch?locale=AU', flatrate: n('Stan', 'Netflix', 'Netflix Standard with Ads', 'Paramount+ Amazon Channel', 'Amazon Prime Video', 'Shudder'), free: n('Plex', 'SBS On Demand', '9Now'), rent: n('Apple TV', 'Amazon Video', 'Google Play Movies', 'Fetch TV'), buy: n('Apple TV', 'YouTube') } } }); }
    if (path === '/tv/800/watch/providers') return J({ results: {} });
    if (path === '/movie/710') return J({ id: 710, title: 'Ana Live: Loud', release_date: '2016-07-01', status: 'Released', runtime: 62, budget: 9, imdb_id: 'tt710', poster_path: '/al.jpg', credits: { cast: [{ name: 'Ana Énard' }], crew: [crew('Director', 'Lee Lens')] } });
    if (path === '/movie/700') return J(film); if (path === '/tv/800') return J(show);
    if (path === '/movie/702') return J({ id: 702, title: 'Arrakis Nights', release_date: '2021-10-10', status: 'Released', imdb_id: 'tt42', credits: { cast: [], crew: [] } });
    if (path === '/movie/701') return J({ id: 701, title: 'Signal Bay', release_date: '1961-01-01', status: 'Released' });
    return [404, {}];
  }
  if (at === 'id.twitch.tv/oauth2/token') return init.body.get('client_secret') === 'sec' ? J({ access_token: 'tw', expires_in: 5000000 }) : [400, {}];
  if (u.host === 'api.igdb.com') { const b = init.body; if (init.headers['Client-ID'] !== 'cid' || init.headers.Authorization !== 'Bearer tw') return [401, {}];
    if (/time_to_beats/.test(u.pathname)) return J(/= 900;/.test(b) ? [{ hastily: 36000, normally: 50000, completely: 90000, count: 12 }] : []);
    if (/search "lantern deep"/i.test(b)) return J([{ ...game, platforms: [{ name: 'PlayStation 5' }] }, later]); if (/search/.test(b)) return J([]);
    return J(/id = 900;/.test(b) ? [game] : /id = 901;/.test(b) ? [later] : []); }
  if (u.host === 'coverartarchive.org') return [u.pathname.includes(RG) ? 307 : 404, null];
  if (u.host === 'musicbrainz.org') { const ac = [{ name: 'Silverchair', joinphrase: ' & ' }, { name: 'The Tide', joinphrase: '' }];
    if (u.pathname === '/ws/2/release-group') return J({ 'release-groups': /salt/i.test(p.get('query')) ? [{ id: RG2, title: 'Salt Songs', 'primary-type': 'Single', 'artist-credit': ac }, { id: RG, title: 'Salt Songs', 'primary-type': 'Album', 'secondary-types': ['Soundtrack'], 'first-release-date': '1999-03-08', 'artist-credit': ac }] : [] });
    if (u.pathname.endsWith('release-group/' + RG)) return J({ id: RG, title: 'Salt Songs', 'primary-type': 'Album', 'secondary-types': ['Soundtrack'], 'first-release-date': '1999-03-08', 'artist-credit': ac, relations: [{ type: 'wikidata', url: { resource: 'https://www.wikidata.org/wiki/Q77' } }], genres: [{ name: 'rock', count: 1 }, { name: 'grunge', count: 9 }], releases: [{ id: 'boot', status: 'Bootleg', date: '1998', media: [{ format: 'CD' }] }, { id: 'lux', status: 'Official', date: '2009', media: [{ format: '12" Vinyl' }] }, { id: 'one', status: 'Official', date: '1999-03-08', media: [{ format: 'CD' }] }] });
    if (u.pathname.endsWith('release/one')) return J({ 'label-info': [{ label: { name: 'Murmur' } }], media: [{ position: 1, tracks: [{ position: 1, title: 'Tide', length: 180000 }, { position: 2, title: 'Foam', length: 240500 }] }] });
    return [404, {}]; }
  if (u.host === 'www.wikidata.org') return p.get('ids') === 'Q77' && !say.noWiki ? J({ entities: { Q77: { sitelinks: { enwiki: { title: 'Salt Songs (album)' } } } } }) : [500, {}];
  if (u.host === 'en.wikipedia.org') return u.pathname.endsWith('/Salt_Songs_(album)') ? J({ type: 'standard', extract: 'Salt Songs is the second album by Silverchair. ' + 'It was made by the sea. '.repeat(40) }) : [404, {}];
  if (u.host === 'openlibrary.org') { const doc = { key: '/works/OL77W', title: 'The Paper Reef', author_name: ['Matt Dinniman'], first_publish_year: 2023, cover_i: 55, number_of_pages_median: 412 }, q = p.get('q') || '';
    if (u.pathname === '/search.json') return J({ docs: /paper reef|OL77W|isbn:9780000000001/i.test(q) ? [doc] : [] });
    if (u.pathname === '/works/OL77W.json') return J({ title: 'The Paper Reef', description: { value: 'Coral, but paper.' }, covers: [55, -1, 56] });
    if (u.pathname === '/works/OL77W/editions.json') return J({ entries: [{ languages: [{ key: '/languages/fre' }], series: ['Le Récif #9'], isbn_13: ['fr'] }, { languages: [{ key: '/languages/eng' }], series: ['Dungeon Crawler Carl ; bk. 8'], isbn_13: ['9780000000001'], publishers: ['Ace'], number_of_pages: 400, covers: [57] }] });
    return [404, {}]; }
  if (u.host === 'www.googleapis.com') { const v = { title: 'Rare Pamphlet', authors: ['A. Nonymous'], publishedDate: '1988-01', pageCount: 40, description: '<p>Rare <b>indeed</b>.</p>', publisher: 'Self', imageLinks: { thumbnail: 'http://books.google.com/x?id=1&edge=curl' }, industryIdentifiers: [{ type: 'ISBN_13', identifier: '9781111111111' }] };
    return p.get('key') !== 'gb' ? [429, {}] : u.pathname.endsWith('/abcde1') ? J({ id: 'abcde1', volumeInfo: v }) : J({ items: [{ id: 'abcde1', volumeInfo: v }] }); }
  throw new Error('nobody answers ' + u.href);
}
/* Stands in for fetch. say.fail = (url) => status makes a source misbehave. */
globalThis.fetch = async (url, init = {}) => {
  const u = new URL(url); seen.push(u); const bad = say.fail && say.fail(u); if (bad === 'down') throw new TypeError('fetch failed');
  const [status, body] = bad ? [bad, {}] : answer(u, init); return new Response(body === null ? null : JSON.stringify(body), { status });
};
