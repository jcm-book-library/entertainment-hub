#!/usr/bin/env python3
"""Writes made-up archive workbooks and an IMDb export for tests/sql/migrate.sh.
Same columns as the real archive sheets; awkward cases on purpose."""
import csv, datetime as dt, os, sys

import openpyxl

out = sys.argv[1]
D = dt.datetime


def book(name, tabs):
    wb = openpyxl.Workbook()
    wb.remove(wb.active)
    about = wb.create_sheet('About')
    about.append([name])
    for tab, head, rows in tabs:
        ws = wb.create_sheet(tab)
        ws.append(head)
        for r in rows:
            ws.append(r)
    wb.save(os.path.join(out, name + '.xlsx'))


F = ['Old id(s)', 'Title', 'Year', 'Status', 'Tier', 'Tier order', 'Rating', 'Old rating', 'Last watched',
     'How watched', 'Favourite on', 'Director', 'Stars', 'Cinematographer', 'Genre', 'Release state',
     'Release (as typed)', "Can't find it", 'Owned', 'Want to buy', 'Why', 'Notes']
def film(oid, title, year, status, rating=None, **kw):
    r = dict.fromkeys(F)
    r.update({'Old id(s)': oid, 'Title': title, 'Year': year, 'Status': status, 'Rating': rating})
    r.update({k.replace('_', ' '): v for k, v in kw.items()})
    return [r[h] for h in F]

book('Films', [
    ('Films', F, [
        film('1', 'Arrival', 2016, 'Watched', 8, Director='Denis Villeneuve', Stars='Amy Adams, Jeremy Renner'),
        film('2', 'Babel', None, 'Watchlist', None, Tier='Next 10', **{'Tier order': 4}, Notes='Wants a rewatch'),
        film('3', 'Babel', 2006, 'Watched', 7, Director='Alejandro G. Iñárritu'),
        film('4', 'Dune: Part 2', 2024, 'Watched', 10, Director='Denis Villeneuve', **{'Favourite on': D(2024, 3, 21)}),
        film('5', 'Recent Film', 2025, 'Watched', 6, **{'Last watched': D(2026, 2, 1), 'How watched': 'Plex'}),
        film('6', 'Old Clunker', 1999, 'Watched', 3),
        film('7', 'Gem', 1990, 'Watched', 8),
        film('8', 'Coming Thing', 2027, 'Watchlist', **{'Release state': 'Coming soon', 'Release (as typed)': 'Nov',
                                                       "Can't find it": 'Yes', 'Want to buy': 'Yes'}),
    ]),
    ('Viewings', ['Old id', 'Title', 'Year', 'Watched on', 'How watched', 'Rating'], [
        ['1', 'Arrival', 2016, None, None, 8],
        ['3', 'Babel', 2006, None, None, 7],
        ['4', 'Dune: Part 2', 2024, D(2024, 3, 20), 'Cinema', 10],
        ['5', 'Recent Film', 2025, D(2026, 2, 1), 'Plex', 6],
        ['6', 'Old Clunker', 1999, None, None, 3],
        ['7', 'Gem', 1990, None, None, 8],
    ]),
])

T = ['Old id', 'Title', 'Year', 'Status', 'Tier', 'Rating', 'Season on', 'Started', 'Finished', 'How watched',
     'Favourite on', 'Genre', 'Stars', 'Based on', 'Source title', 'Release state', 'Release (as typed)', 'Owned',
     'Want to buy', 'Why', 'Notes']
def show(oid, title, year, status, **kw):
    r = dict.fromkeys(T)
    r.update({'Old id': oid, 'Title': title, 'Year': year, 'Status': status})
    r.update(kw)
    return [r[h] for h in T]

book('TV', [
    ('TV', T, [
        show(1, 'Slow Burn', 2020, 'Watching', Rating=8, **{'Season on': 2, 'Based on': 'Book', 'Source title': 'Slow Burn'}, Stars='Gary Oldman'),
        show(2, 'Old Show', 2005, 'Finished', Rating=9, Owned='Yes'),
        show(3, 'Later Show', 2026, 'Watchlist', Tier='This year', **{'Want to buy': 'Yes'}),
    ]),
    ('Seasons watched', ['Old id', 'Title', 'Season', 'Started', 'Finished', 'How watched', 'Close'], [
        [1, 'Slow Burn', 1, D(2026, 1, 1), D(2026, 1, 10), 'Plex', None],
    ]),
    ('Episode log', ['Date', 'Old id', 'Title', 'Season', 'Episode'], [
        [D(2026, 2, 1), 1, 'Slow Burn', 2, 1],
        [D(2026, 2, 2), 1, 'Slow Burn', 2, 2],
    ]),
])

G = ['Old id', 'Title', 'Year', 'Status', 'Tier', 'Tier order', 'Score', 'Old rating', 'Hooked', 'From memory', 'Console',
     'Started', 'Finished', 'Hours', 'Genre', 'Release state', 'Owned', 'Want to buy', 'Subscription', 'Why', 'Notes']
def game(oid, title, status, **kw):
    r = dict.fromkeys(G)
    r.update({'Old id': oid, 'Title': title, 'Status': status})
    r.update(kw)
    return [r[h] for h in G]

book('Games', [
    ('Games', G, [
        game(1, 'Gran Turismo 7', 'Playing', Score=90, Console='PS5', Started=D(2026, 11, 11), Hours=504),
        game(2, 'Old Game', 'Played', Score=70, **{'From memory': 'Yes', 'Owned': 'Yes'}, Console='PS2', Finished=2020),
        game(3, 'Wish Game', 'Playlist', Console='PS5', Subscription='Yes', **{'Want to buy': 'Yes', 'Release state': 'Coming soon'}),
    ]),
    ('Hours log', ['Date', 'Old id', 'Title', 'Running total (hours)', 'Note'], [
        [D(2026, 11, 11), 1, 'Gran Turismo 7', 504, None],
    ]),
])

A = ['Old id', 'Title', 'Artist', 'Year', 'Release date', 'Status', 'Rating', 'Genre', 'Owned', 'Want on vinyl',
     'Want stage', 'Buy link', 'Shop', 'Listened on', 'Favourite on', 'Added', 'Release state', 'Why', 'Notes']
def album(oid, title, artist, status, **kw):
    r = dict.fromkeys(A)
    r.update({'Old id': oid, 'Title': title, 'Artist': artist, 'Status': status})
    r.update(kw)
    return [r[h] for h in A]

book('Music', [
    ('Albums', A, [
        album(1001, 'Rumours', 'Fleetwood Mac', 'Want', Year=1977, **{'Want on vinyl': 'Yes', 'Want stage': 'Buy',
              'Buy link': 'https://example.org/rumours', 'Shop': 'JB Hi-Fi'}),
        album(1002, 'Frogstomp', 'Silverchair', 'Listened', Year=1995, Rating=8, Owned='Vinyl',
              **{'Want on vinyl': 'Yes', 'Listened on': 'Streaming', 'Favourite on': D(2026, 1, 5)}),
    ]),
    ('Artists', ['Old id', 'Name', 'Favourite on'], [[2001, 'Fleetwood Mac', None], [2002, 'Silverchair', D(2026, 1, 1)]]),
    ('Members', ['Artist', 'Other', 'Type', 'Note'], [['Silverchair', 'Daniel Johns', 'Member', 'Frontman']]),
])

H = ['Const', 'Your Rating', 'Date Rated', 'Title', 'Original Title', 'URL', 'Title Type', 'IMDb Rating',
     'Runtime (mins)', 'Year', 'Genres', 'Num Votes', 'Release Date', 'Directors']
with open(os.path.join(out, 'ratings.csv'), 'w', newline='', encoding='utf-8') as f:
    w = csv.writer(f)
    w.writerow(H)
    for c, mine, when, title, kind, score, mins, year in [
        ('tt0000001', 8, '2017-01-01', 'Arrival', 'Movie', 7.9, 116, 2016),
        ('tt0000002', 7, '2018-01-01', 'Babel', 'Movie', 7.4, 143, 2006),
        ('tt0000003', 10, '2024-03-20', 'Dune: Part Two', 'Movie', 8.5, 166, 2024),
        ('tt0000004', 8, '2015-01-01', 'Gem', 'Movie', 2.0, 90, 1990),
        ('tt0000005', 9, '2016-01-01', 'Old Show', 'TV Series', 8.8, 50, 2005),
        ('tt0000006', 8, '2010-01-01', 'Missing Special', 'TV Special', 7.0, 60, 2010),
    ]:
        w.writerow([c, mine, when, title, title, '', kind, score, mins, year, '', 100, '', ''])
