#!/usr/bin/env python3
"""Build the data file for supabase/04-import.sql from the four archive sheets.

Reads the Films, TV, Games and Music archive workbooks (downloaded as .xlsx) and the IMDb
ratings export (.csv), and writes SQL files (import-data-1-of-N.sql ...) that call
hub.import_archive() with everything as JSON, in parts small enough to paste. The output holds
personal data: keep it off the repo and paste each part, in order, into the Supabase SQL
Editor once 04-import.sql has been run.

  python3 tools/import/build_import.py --films "Films archive.xlsx" --tv "TV archive.xlsx" \
      --games "Games archive.xlsx" --music "Music archive.xlsx" --imdb ratings.csv \
      --out import-data.sql      # writes import-data-1-of-N.sql, import-data-2-of-N.sql ...

Needs openpyxl. Prints a short report (matches to the IMDb export, what was left out).
"""
import argparse, collections, csv, datetime, difflib, json, re, sys, unicodedata

import openpyxl

FILM_TYPES = {'Movie', 'TV Movie', 'Video', 'TV Special', 'Short', 'TV Short'}
TV_TYPES = {'TV Series', 'TV Mini Series'}


# ---------- reading ----------
def sheet(path, tab):
    ws = openpyxl.load_workbook(path, read_only=True, data_only=True)[tab]
    rows = list(ws.iter_rows(values_only=True))
    head = [h for h in rows[0]]
    out = []
    for r in rows[1:]:
        d = dict(zip(head, r))
        if any(v not in (None, '') for v in d.values()):
            out.append({k: (v.strip() if isinstance(v, str) else v) or (0 if v == 0 else None)
                        for k, v in d.items()})
    return out


def day(v):
    """A real date as yyyy-mm-dd, or None (a bare year or month name is not a date)."""
    if isinstance(v, datetime.datetime):
        return v.date().isoformat()
    if isinstance(v, datetime.date):
        return v.isoformat()
    if isinstance(v, str) and re.fullmatch(r'\d{4}-\d{2}-\d{2}', v):
        return v
    return None


def num(v):
    if v is None or v == '':
        return None
    try:
        f = float(v)
    except (TypeError, ValueError):
        return None
    return int(f) if f == int(f) else f


def yes(v):
    return isinstance(v, str) and v.strip().lower() in ('yes', 'y', 'true')


def first_int(v):
    m = re.search(r'\d+', str(v or ''))
    return int(m.group()) if m else None


def old_ids(v):
    return [s for s in re.findall(r'\d+', str(v or ''))]


def names(v):
    return [n.strip() for n in re.split(r',|;|\|', str(v or '')) if n.strip()]


def notes_join(*parts):
    s = '\n'.join(p for p in parts if p)
    return s or None


def norm(t):
    t = unicodedata.normalize('NFKD', str(t)).encode('ascii', 'ignore').decode().lower()
    t = t.replace('&', ' and ')
    t = re.sub(r"['`’]", '', t)
    t = re.sub(r'[^a-z0-9]+', ' ', t).strip()
    return re.sub(r'^(the|a|an) ', '', t)


# ---------- IMDb export ----------
class Imdb:
    def __init__(self, path):
        self.rows = list(csv.DictReader(open(path, encoding='utf-8-sig')))
        self.taken = set()

    def match(self, rows, types, title='Title', year='Year'):
        """Exact title (or original title) and year (±1). Ambiguous or shared ids are left out."""
        by = collections.defaultdict(list)
        for x in self.rows:
            if x['Title Type'] in types:
                for t in {norm(x['Title']), norm(x['Original Title'])}:
                    by[t].append(x)
        found = {}
        for i, r in enumerate(rows):
            c = by.get(norm(r[title]), [])
            y = num(r.get(year))
            if y and c:
                c = [x for x in c if x['Year'] == str(y)] or \
                    [x for x in c if x['Year'] and abs(int(x['Year']) - y) <= 1]
            c = list({x['Const']: x for x in c}.values())
            if len(c) == 1:
                found[i] = c[0]
        count = collections.Counter(x['Const'] for x in found.values())
        self.shared = collections.defaultdict(list)   # IMDb id -> archive rows that both match it
        for i, x in found.items():
            if count[x['Const']] > 1:
                self.shared[x['Const']].append(i)
        self.taken |= set(self.shared)
        found = {i: x for i, x in found.items() if count[x['Const']] == 1}
        # Second pass: the same title up to 3 years apart, else close titles (or one inside the other)
        # within a year; both sides unique.
        used = {y['Const'] for y in found.values()} | set(self.shared)
        left = [x for x in self.rows if x['Title Type'] in types and x['Const'] not in used]
        in_shared = {i for v in self.shared.values() for i in v}
        guess = {}
        for i, r in enumerate(rows):
            y = num(r.get(year))
            if i in found or i in in_shared or not y:
                continue
            a = norm(r[title])
            c = [x for x in left if x['Year'] and abs(int(x['Year']) - y) <= 3 and norm(x['Title']) == a] or \
                [x for x in left if x['Year'] and abs(int(x['Year']) - y) <= 1 and
                 (difflib.SequenceMatcher(None, a, norm(x['Title'])).ratio() >= 0.8 or
                  (len(a) >= 4 and (a in norm(x['Title']) or norm(x['Title']) in a)))]
            if len(c) == 1:
                guess[i] = c[0]
        count = collections.Counter(x['Const'] for x in guess.values())
        self.close = [(rows[i][title], x['Title'], x['Year']) for i, x in guess.items() if count[x['Const']] == 1]
        found.update({i: x for i, x in guess.items() if count[x['Const']] == 1})
        self.taken |= {x['Const'] for x in found.values()}
        self.by_const = {x['Const']: x for x in self.rows}
        return found

    def unmatched(self, types):
        return [x for x in self.rows if x['Title Type'] in types and x['Const'] not in self.taken]


def from_imdb(x):
    if not x:
        return {}, {}
    work = {'imdb': x['Const'], 'imdb_score': num(x['IMDb Rating'])}
    if x.get('Runtime (mins)'):
        work['runtime'] = num(x['Runtime (mins)'])
    entry = {'rated_on': x['Date Rated'] or None}
    return work, entry


# ---------- people ----------
class People:
    def __init__(self):
        self.all = {}

    def key(self, name, kind='person'):
        k = kind + ':' + name.lower()
        if k not in self.all:
            self.all[k] = {'key': k, 'name': name, 'kind': kind}
        return k


def credit_list(people, pairs):
    out, seen = [], set()
    for role, lst in pairs:
        for i, n in enumerate(lst, 1):
            k = people.key(n)
            if (k, role) not in seen:
                seen.add((k, role))
                out.append({'person': k, 'role': role, 'sort_order': i})
    return out


def clean(d):
    """Drop blanks: None, '', [] and False (0 is kept)."""
    return {k: v for k, v in d.items() if not (v is None or v is False or v == '' or v == [])}


# ---------- films ----------
def merge_films(group):
    """Two archive rows of one film (an old rated row and a newer rewatch row) become one.
    The newest watch wins the rating; the other rating becomes the old rating."""
    def when(r):
        return (day(r['Last watched']) or '', r['Status'] == 'Watched', r['Rating'] is not None)
    group = sorted(group, key=when, reverse=True)
    out = dict(group[0])
    for r in group[1:]:
        for k, v in r.items():
            if out.get(k) is None and v is not None and k not in ('Old rating',):
                out[k] = v
    rated = [r['Rating'] for r in group if r['Rating'] is not None]
    out['Rating'] = rated[0] if rated else None
    older = [x for x in rated[1:] if x != out['Rating']] + [r['Old rating'] for r in group if r['Old rating'] is not None]
    out['Old rating'] = older[0] if older else None
    out['Old id(s)'] = ', '.join(str(r['Old id(s)']) for r in group)
    notes = [r['Notes'] for r in group if r['Notes']]
    if any(r['Status'] == 'Watched' for r in group):
        if any(r['Status'] == 'Watchlist' for r in group):
            notes.append('Rewatch planned')
        out['Status'] = 'Watched'
    out['Notes'] = '\n'.join(dict.fromkeys(notes)) or None
    return out


def films(path, imdb, people, report):
    rows = sheet(path, 'Films')
    views = collections.defaultdict(list)
    for v in sheet(path, 'Viewings'):
        views[str(first_int(v['Old id']))].append(v)
    m = imdb.match(rows, FILM_TYPES)
    n_rows = len(rows)
    for const, idx in imdb.shared.items():
        merged = merge_films([rows[i] for i in idx])
        x = imdb.by_const[const]
        merged['Year'] = num(x['Year']) or merged['Year']   # the two rows can disagree; IMDb settles it
        rows.append(merged)
        m[len(rows) - 1] = x
        report.append(f"  merged {len(idx)} rows of {merged['Title']} ({merged['Year']}) into one")
        for i in idx:
            rows[i] = None
    keep = [i for i, r in enumerate(rows) if r is not None]
    m = {keep.index(i): x for i, x in m.items() if i in keep}
    rows = [rows[i] for i in keep]
    report.insert(len(report) - len(imdb.shared), f'Films: {n_rows} rows, {len(rows)} films, {len(m)} matched to the IMDb export ({len(imdb.close)} by a close title)')
    report += [f'  close: {a} -> {b} ({y})' for a, b, y in imdb.close]
    items = []
    for i, r in enumerate(rows):
        iw, ie = from_imdb(m.get(i))
        status = r['Status']
        work = clean({
            'kind': 'film', 'title': str(r['Title']), 'year': num(r['Year']),
            'creators': r['Director'], 'genre': r['Genre'],
            'release_state': r['Release state'],
            'legacy_id': first_int(r['Old id(s)']), **iw})
        entry = clean({
            'status': status, 'tier': r['Tier'], 'tier_order': num(r['Tier order']),
            'rating': num(r['Rating']), 'old_rating': num(r['Old rating']),
            'cant_find': yes(r["Can't find it"]),
            'favourite': bool(day(r['Favourite on'])), 'favourite_on': day(r['Favourite on']),
            'why': r['Why'],
            'notes': notes_join(r['Notes'],
                                f"Release (as typed): {r['Release (as typed)']}" if r['Release (as typed)'] and not day(r['Release (as typed)']) else None),
            **ie})
        if day(r['Release (as typed)']):
            work['release_date'] = day(r['Release (as typed)'])
        reads = []
        for oid in old_ids(r['Old id(s)']):
            for v in views.get(oid, []):
                reads.append(clean({'status': 'Finished', 'finished': day(v['Watched on']),
                                    'how': v['How watched'], 'rating': num(v['Rating'])}))
        if status == 'Watched' and not reads:
            reads.append(clean({'status': 'Finished', 'finished': day(r['Last watched']),
                                'how': r['How watched'], 'rating': num(r['Rating'])}))
        elif status == 'DNF':
            reads.append(clean({'status': 'DNF', 'how': r['How watched']}))
        copies = []
        if yes(r['Owned']):
            copies.append({})
        if yes(r['Want to buy']):
            copies.append({'wanted': True})
        items.append({'work': work, 'entry': entry, 'reads': reads, 'copies': copies,
                      'credits': credit_list(people, [('Director', names(r['Director'])),
                                                      ('Star', names(r['Stars'])),
                                                      ('Cinematographer', names(r['Cinematographer']))])})
    # Films rated on IMDb that the archive never had: Watched, with the IMDb rating and date.
    extra = sorted(imdb.unmatched(FILM_TYPES), key=lambda x: (x['Date Rated'], x['Title']))
    for x in extra:
        iw, ie = from_imdb(x)
        items.append({'work': clean({'kind': 'film', 'title': x['Title'], 'year': num(x['Year']),
                                     'creators': x['Directors'] or None, 'release_state': 'Out', **iw}),
                      'entry': clean({'status': 'Watched', 'rating': num(x['Your Rating']),
                                      'notes': 'Added from the IMDb ratings export (not in the archive).', **ie}),
                      'reads': [{'status': 'Finished', 'rating': num(x['Your Rating'])}],
                      'copies': [], 'credits': credit_list(people, [('Director', names(x['Directors']))])})
    imdb.taken |= {x['Const'] for x in extra}
    report.append(f'Added from the IMDb export (rated there, not in the archive): {len(extra)}')
    report += [f"  {x['Title']} ({x['Year']}) rated {x['Your Rating']} on {x['Date Rated']}" for x in extra]
    return items


# ---------- TV ----------
def tv(path, imdb, people, report):
    rows = sheet(path, 'TV')
    seasons = collections.defaultdict(list)
    for s in sheet(path, 'Seasons watched'):
        seasons[str(first_int(s['Old id']))].append(s)
    eplog = collections.defaultdict(list)
    for e in sheet(path, 'Episode log'):
        eplog[str(first_int(e['Old id']))].append(e)
    m = imdb.match(rows, TV_TYPES)
    report.append(f'TV: {len(rows)}, {len(m)} matched to the IMDb export ({len(imdb.close)} by a close title)')
    report += [f'  close: {a} -> {b} ({y})' for a, b, y in imdb.close]
    report += [f'  left unmatched, two shows share one IMDb title: ' + ', '.join(str(rows[i]['Title']) for i in idx)
               for idx in imdb.shared.values()]
    items = []
    run_status = {'Watching': 'Reading', 'Paused': 'Paused', 'DNF': 'DNF', 'Finished': 'Finished'}
    for i, r in enumerate(rows):
        iw, ie = from_imdb(m.get(i))
        iw.pop('runtime', None)
        oid = str(first_int(r['Old id']))
        status = r['Status']
        rt = r['Release (as typed)']
        work = clean({
            'kind': 'tv', 'title': str(r['Title']), 'year': num(r['Year']), 'genre': r['Genre'],
            'based_on': r['Based on'], 'source_title': r['Source title'],
            'release_state': r['Release state'], 'release_date': day(rt),
            'legacy_id': first_int(r['Old id']), **iw})
        entry = clean({
            'status': status, 'tier': r['Tier'], 'rating': num(r['Rating']),
            'favourite': bool(day(r['Favourite on'])), 'favourite_on': day(r['Favourite on']),
            'why': r['Why'],
            'notes': notes_join(r['Notes'], f'Release (as typed): {rt}' if rt is not None and not day(rt) else None),
            **ie})
        reads = []
        open_status = run_status.get(status) if status in ('Watching', 'Paused', 'DNF') else None
        for s in sorted(seasons.get(oid, []), key=lambda s: num(s['Season']) or 0):
            done = day(s['Finished'])
            reads.append(clean({'season': num(s['Season']), 'started': day(s['Started']),
                                'finished': done, 'how': s['How watched'], 'close': s['Close'],
                                'status': 'Finished' if done or not open_status else open_status}))
        if open_status and not any(x['status'] != 'Finished' for x in reads):
            reads.append(clean({'status': open_status, 'season': num(r['Season on']),
                                'started': day(r['Started']), 'how': r['How watched']}))
        elif status == 'Finished' and not reads:
            reads.append(clean({'status': 'Finished', 'started': day(r['Started']),
                                'finished': day(r['Finished']), 'how': r['How watched']}))
        for e in sorted(eplog.get(oid, []), key=lambda e: (day(e['Date']) or '', num(e['Episode']) or 0)):
            sn = num(e['Season'])
            target = next((x for x in reads if x.get('season') == sn), None)
            if target is None:
                target = clean({'status': open_status or 'Finished', 'season': sn})
                reads.append(target)
            target.setdefault('log', []).append(clean({'date': day(e['Date']), 'amount': 1, 'unit': 'episodes',
                                                        'reached': num(e['Episode'])}))
        copies = []
        if yes(r['Owned']):
            copies.append({})
        if yes(r['Want to buy']):
            copies.append({'wanted': True})
        items.append({'work': work, 'entry': entry, 'reads': reads, 'copies': copies,
                      'credits': credit_list(people, [('Star', names(r['Stars']))])})
    return items


# ---------- games ----------
def games(path, people, report):
    rows = sheet(path, 'Games')
    hours = collections.defaultdict(list)
    for h in sheet(path, 'Hours log'):
        hours[str(first_int(h['Old id']))].append(h)
    report.append(f'Games: {len(rows)}')
    run_status = {'Playing': 'Reading', 'Played': 'Finished', 'DNF': 'DNF'}
    items = []
    for r in rows:
        oid = str(first_int(r['Old id']))
        status = r['Status']
        fin = r['Finished']
        year_only = num(fin) if not day(fin) and num(fin) else None
        work = clean({'kind': 'game', 'title': str(r['Title']), 'year': num(r['Year']), 'genre': r['Genre'],
                      'release_state': r['Release state'], 'legacy_id': first_int(r['Old id'])})
        entry = clean({'status': status, 'tier': r['Tier'], 'tier_order': num(r['Tier order']),
                       'rating': num(r['Score']), 'hooked': True if yes(r['Hooked']) else None,
                       'from_memory': yes(r['From memory']), 'why': r['Why'],
                       'notes': notes_join(r['Notes'], f'Finished in {year_only}' if year_only else None)})
        reads = []
        if status in run_status:
            rd = clean({'status': run_status[status], 'started': day(r['Started']), 'finished': day(fin),
                        'platform': r['Console'], 'hours': num(r['Hours'])})
            for h in hours.get(oid, []):
                rd.setdefault('log', []).append(clean({'date': day(h['Date']), 'amount': 0,
                                                       'unit': 'hours', 'reached': num(h['Running total (hours)'])}))
            reads.append(rd)
        copies = []
        if yes(r['Owned']):
            copies.append(clean({'platform': r['Console']}))
        if yes(r['Subscription']):
            copies.append(clean({'platform': r['Console'], 'format': 'Subscription'}))
        if yes(r['Want to buy']):
            copies.append(clean({'platform': r['Console'], 'wanted': True}))
        items.append({'work': work, 'entry': entry, 'reads': reads, 'copies': copies, 'credits': []})
    return items


# ---------- music ----------
def music(path, people, links, report):
    rows = sheet(path, 'Albums')
    artists = {}
    for a in sheet(path, 'Artists'):
        k = people.key(str(a['Name']), 'band')
        if day(a['Favourite on']):
            people.all[k]['notes'] = f"Favourite since {day(a['Favourite on'])}"
        artists[str(a['Name']).lower()] = k
    for mb in sheet(path, 'Members'):
        band = artists.get(str(mb['Artist']).lower()) or people.key(str(mb['Artist']), 'band')
        links.append(clean({'person': band, 'other': people.key(str(mb['Other'])),
                            'type': mb['Type'] or 'Member', 'note': mb['Note']}))
    report.append(f'Albums: {len(rows)}')
    items = []
    for r in rows:
        artist = str(r['Artist'] or '')
        work = clean({'kind': 'album', 'title': str(r['Title']), 'creators': artist or None,
                      'year': num(r['Year']), 'release_date': day(r['Release date']), 'genre': r['Genre'],
                      'release_state': r['Release state'], 'legacy_id': first_int(r['Old id'])})
        entry = clean({'status': r['Status'], 'rating': num(r['Rating']),
                       'stage': r['Want stage'] if r['Status'] == 'Want' else None,
                       'buy_link': r['Buy link'], 'buy_shop': r['Shop'],
                       'favourite': bool(day(r['Favourite on'])), 'favourite_on': day(r['Favourite on']),
                       'added': day(r['Added']), 'why': r['Why'], 'notes': r['Notes']})
        reads = []
        if r['Status'] == 'Listened':
            reads.append(clean({'status': 'Finished', 'how': r['Listened on']}))
        copies = []
        if r['Owned']:
            copies.append({'format': str(r['Owned'])})
        if yes(r['Want on vinyl']) and str(r['Owned'] or '').lower() != 'vinyl':
            copies.append({'format': 'Vinyl', 'wanted': True})
        credits = []
        if artist:
            k = artists.get(artist.lower()) or people.key(artist, 'band')
            artists[artist.lower()] = k
            credits.append({'person': k, 'role': 'Artist', 'sort_order': 1})
        items.append({'work': work, 'entry': entry, 'reads': reads, 'copies': copies, 'credits': credits})
    return items


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    for a in ('films', 'tv', 'games', 'music', 'imdb', 'out'):
        ap.add_argument('--' + a, required=True)
    ap.add_argument('--part-kb', type=int, default=250, help='rough size of each part (default 250 KB)')
    a = ap.parse_args()
    imdb = Imdb(a.imdb)
    people, links, report = People(), [], []
    items = films(a.films, imdb, people, report) + tv(a.tv, imdb, people, report) + \
        games(a.games, people, report) + music(a.music, people, links, report)
    write_parts(a.out, items, people.all, links, a.part_kb)
    print('\n'.join(report))


def write_parts(out, items, people, links, part_kb):
    """Split into parts of about part_kb each, in order. People are numbered within a part;
    band-member links go in the last part."""
    run = datetime.datetime.now().strftime('%Y%m%d%H%M%S')
    size = lambda x: len(json.dumps(x, ensure_ascii=False, separators=(',', ':')).encode())
    chunks, cur, cur_size = [], [], 0
    for it in items:
        n = size(it)
        if cur and cur_size + n > part_kb * 1024:
            chunks.append(cur)
            cur, cur_size = [], 0
        cur.append(it)
        cur_size += n
    chunks.append(cur)
    base = out[:-4] if out.endswith('.sql') else out
    files = []
    for k, chunk in enumerate(chunks, 1):
        order = {}
        def idx(key):
            if key not in order:
                order[key] = len(order)
            return order[key]
        part_items = [{**it, 'credits': [{**c, 'person': idx(c['person'])} for c in it['credits']]} for it in chunk]
        part_links = []
        if k == len(chunks):
            part_links = [{**l, 'person': idx(l['person']), 'other': idx(l['other'])} for l in links]
            for key in people:   # anyone on no title yet (an artist with no album) still comes across
                idx(key)
        part_people = [{kk: v for kk, v in people[key].items() if kk != 'key'} for key in order]
        data = {'version': 1, 'run': run, 'part': k, 'parts': len(chunks),
                'people': part_people, 'person_links': part_links, 'items': part_items}
        body = json.dumps(data, ensure_ascii=False, separators=(',', ':'))
        if '$import$' in body:
            sys.exit('The data contains the text $import$; cannot quote it.')
        name = f'{base}-{k}-of-{len(chunks)}.sql'
        with open(name, 'w', encoding='utf-8') as f:
            f.write(f'-- Entertainment Hub archive import, part {k} of {len(chunks)}. Personal data: never commit or share.\n')
            f.write('-- Run supabase/04-import.sql first, then each part in order: paste all of this > Run.\n')
            f.write('select * from hub.import_archive($import$' + body + '$import$::jsonb);\n')
        files.append((name, len(part_items), len(body.encode()) // 1024))
    for name, n, kb in files:
        print(f'Wrote {name}: {n} titles, {kb} KB')


if __name__ == '__main__':
    main()
