-- Entertainment Hub: the hub schema (tables, access, Row Level Security and live sync).
-- Run in Supabase: SQL Editor > New query > paste all of this > Run.
-- Safe to run again: it only creates what is missing and resets the access rules.
-- It does not read or change anything in the books schema (Our Library).
--
-- Same pattern as books: every row carries user_id (filled in from whoever is signed in),
-- RLS lets a signed-in user see and change only their own rows, and signed-out visitors
-- (the "anon" role) get nothing. Plan: docs/SPEC.md section 3.
--
-- After running it, once:
--   * Integrations > Data API > Settings > Exposed schemas: add "hub".
--   * Add "hub" to v_schemas in control-room/supabase/owner-only.sql and run that file again.

create schema if not exists hub;

-- ---------- works: one row per title (book, film, TV show, album or game) ----------
-- Facts about the title, mostly filled in from the sources (Open Library, TMDB, IGDB,
-- MusicBrainz, Discogs). A detail changed by hand is listed in "locked", and the weekly
-- refresh never overwrites it.
-- id is the permanent number the app shows (new id = highest + 1, T4).
-- legacy_id is where the work came from: the lowest old books.books id for books, or the
-- sheet's id column for films, TV, albums and games (import only; unique per kind).
create table if not exists hub.works (
  row_id         bigint generated always as identity primary key,
  user_id        uuid not null default auth.uid() references auth.users on delete cascade,
  id             integer not null,
  kind           text not null default 'book' check (kind in ('book', 'film', 'tv', 'album', 'game')),
  title          text not null,
  creators       text,             -- display line: author, director, artist or studio (people are in credits)
  year           integer,
  release_date   date,
  release_state  text check (release_state is null or release_state in
                   ('In development', 'Announced', 'Coming soon', 'Out', 'Cancelled')),
  where_to_find  text,             -- where it lives: the network or streamer (TV, films), filled in, never typed
  type           text,             -- books: Book / Graphic novel / Comic
  form           text,             -- as typed in the old "type" column: Novel, Manga, Non-fiction ...
  pages          numeric,
  runtime        numeric,          -- minutes (films, albums; TV: a usual episode)
  episodes       numeric,          -- TV: all seasons (each season is in hub.seasons)
  show_state     text check (show_state is null or show_state in ('Returning', 'Ended', 'Cancelled')),
  next_air       date,             -- TV: next episode or season
  series         text,
  series_num     numeric,
  publisher      text,             -- books: publisher; games: publisher
  studio         text,             -- TV and films: studio; games: developer
  label          text,             -- albums
  genre          text,
  synopsis       text,
  cover          text,
  based_on       text,             -- Book, Comic, Game, True story ...
  source_title   text,             -- the title it is based on
  budget         numeric,          -- films, US dollars
  award          boolean not null default false,   -- books: the trophy marker (films: hub.awards)
  imdb_score     numeric,          -- out of 10
  critic_score   numeric,          -- games, out of 100
  hours_main     numeric,          -- games: hours to beat, main story
  hours_complete numeric,          -- games: hours to beat, completionist
  hours_count    integer,          -- games: how many players the hours are based on
  vinyl_exists   boolean,          -- albums: a vinyl edition is listed
  isbn           text,
  ol_work        text,
  tmdb           text,
  imdb           text,
  igdb           text,
  mbid           text,
  discogs        text,
  calibre_id     integer,
  locked         text[] not null default '{}',     -- details changed by hand (column names)
  legacy_id      integer,
  updated_at     timestamptz not null default now(),
  unique (user_id, id)
);

-- ---------- entries: you and one work (status, plan, your rating and notes) ----------
-- Statuses per kind (checked by hub.check_status below):
--   book   Want · To read · Reading · Paused · Finished · DNF · Removed
--   film   Watchlist · Watched · DNF · Removed
--   tv     Watchlist · Watching · Paused · Finished · DNF · Removed
--   album  Want · To listen · Listened · Removed   (owned = a copy)
--   game   Playlist · Playing · Played · DNF · Removed   (Played = finished)
-- Where a title is in its life (coming soon, out, where to find it) is the work's
-- release_state, not a status.
create table if not exists hub.entries (
  row_id         bigint generated always as identity primary key,
  user_id        uuid not null default auth.uid() references auth.users on delete cascade,
  work           bigint not null references hub.works on delete cascade,
  status         text not null default 'To read',
  tier           text check (tier is null or tier in ('Next 10', 'This year', 'One day')),
  tier_order     numeric,
  stage          text check (stage is null or stage in ('Inbox', 'Download', 'Buy', 'Borrow')),   -- Want only
  rating         numeric,          -- on the kind's own scale: book /5, film /10, tv /10, album /10, game /100
  hooked         boolean,          -- games: kept me playing past 3-4 hours (blank = not said)
  from_memory    boolean not null default false,   -- rated from memory, no dates
  old_rating     numeric,          -- films and TV: the rating before the audit
  rated_on       date,             -- films and TV: when the old rating was given (IMDb export)
  cant_find      boolean not null default false,   -- not on Plex, streaming or disc
  favourite      boolean not null default false,
  favourite_on   date,
  why            text,
  recommended_by text,             -- a person (Life Hub link later)
  buy_link       text,
  buy_shop       text,
  notes          text,
  hidden         boolean not null default false,
  added          date,
  updated_at     timestamptz not null default now(),
  unique (user_id, work)
);

-- ---------- reads: each time through ----------
-- A read (books), a viewing (films), a season watched (TV) or a playthrough (games).
-- status is the same four words for every kind: Reading means in progress.
create table if not exists hub.reads (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  entry       bigint not null references hub.entries on delete cascade,
  status      text not null default 'Reading' check (status in ('Reading', 'Paused', 'Finished', 'DNF')),
  started     date,
  finished    date,             -- for a DNF, the day it was dropped; films: the watch date
  rating      numeric,          -- TV: the season's rating
  current     numeric,          -- books: page reached
  season      integer,          -- TV: which season
  close       text check (close is null or close in ('DNF', 'Binged', 'Steady')),   -- TV: how the season ended
  how         text,             -- films and TV: Plex, Streaming, Cinema, Plane, Disc
  platform    text,             -- games: the console
  completionist boolean not null default false,   -- games
  hours       numeric,          -- games: the console's running total
  legacy_id   integer,          -- the books.books id this read came from (migration only)
  updated_at  timestamptz not null default now()
);

-- ---------- log: day by day progress ----------
-- Books: pages. TV: the old episode log (from Oct 2026, history only). Games: the console's
-- running total of hours (amount = hours since the last entry, reached = the total).
-- A deleted entry is kept with amount 0 and source 'deleted', as in Our Library.
create table if not exists hub.log (
  row_id         bigint generated always as identity primary key,
  user_id        uuid not null default auth.uid() references auth.users on delete cascade,
  date           date not null,
  read           bigint references hub.reads on delete set null,
  amount         numeric not null default 0,
  unit           text not null default 'pages' check (unit in ('pages', 'episodes', 'minutes', 'hours')),
  reached        numeric,       -- page, episode or running total of hours after this entry
  minutes        numeric,       -- time spent, when logged as well as the amount
  logged_at      timestamp,     -- local time the entry was made
  source         text,
  title          text,          -- only when the entry has no read (an old entry with no book)
  legacy_book_id integer,       -- the books.books id it was logged against (migration only)
  updated_at     timestamptz not null default now()
);

-- ---------- copies: things you own (or want, as an upgrade) ----------
-- One box set covers several titles: each title's copy names the set (hub.sets).
create table if not exists hub.sets (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  name        text not null,
  format      text,
  barcode     text,
  notes       text,
  updated_at  timestamptz not null default now()
);

create table if not exists hub.copies (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  entry       bigint not null references hub.entries on delete cascade,
  format      text,             -- Kobo, PDF, Physical, DVD, Blu-ray, 4K, Vinyl, CD, Digital ...
  edition     text,
  platform    text,             -- games: the console
  seasons     text,             -- TV: which seasons it holds ("2", "1-3", "Complete")
  set_id      bigint references hub.sets on delete set null,
  barcode     text,
  pressing    text,             -- vinyl and CDs
  catalogue   text,
  discogs     text,             -- the exact release
  value       numeric,          -- Discogs median, AUD
  value_on    date,
  wanted      boolean not null default false,   -- an upgrade I want (a 4K of a film I own)
  to_sell     boolean not null default false,
  bundle      text,
  lent        boolean not null default false,
  lent_to     text,
  lent_on     date,
  updated_at  timestamptz not null default now()
);

-- ---------- tags: your shared theme list, any number per work ----------
create table if not exists hub.tags (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  name        text not null check (btrim(name) <> ''),
  updated_at  timestamptz not null default now()
);
create unique index if not exists tags_name_key on hub.tags (user_id, lower(name));

create table if not exists hub.work_tags (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  work        bigint not null references hub.works on delete cascade,
  tag         bigint not null references hub.tags on delete cascade,
  updated_at  timestamptz not null default now(),
  unique (work, tag)
);

-- ---------- links: work to work ----------
create table if not exists hub.links (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  work        bigint not null references hub.works on delete cascade,
  other       bigint not null references hub.works on delete cascade,
  type        text not null check (type in ('series', 'adaptation', 'soundtrack', 'related')),
  updated_at  timestamptz not null default now(),
  check (work <> other),
  unique (work, other, type)
);

-- ---------- reading lists ----------
create table if not exists hub.lists (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  name        text not null,
  updated_at  timestamptz not null default now(),
  unique (user_id, name)
);

create table if not exists hub.list_items (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  list        bigint not null references hub.lists on delete cascade,
  work        bigint not null references hub.works on delete cascade,
  sort_order  numeric,
  status      text check (status is null or status in ('To read', 'Reading', 'Read')),   -- blank = To read
  notes       text,
  legacy_id   text,             -- RL0001 ... (migration only)
  updated_at  timestamptz not null default now()
);

-- ---------- quotes, anthology contents, rating breakdowns, settings, tracked series ----------
-- "from" and "by" are reserved words, as in books.
create table if not exists hub.quotes (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  work        bigint references hub.works on delete set null,
  quote       text,
  from_title  text,
  character   text,
  author      text,
  page        numeric,
  added       date,
  updated_at  timestamptz not null default now()
);

create table if not exists hub.contents (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  work        bigint not null references hub.works on delete cascade,
  story       text,
  start_page  numeric,
  saved_at    text,             -- 'yyyy-mm-dd hh:mm:ss', as in books
  updated_at  timestamptz not null default now()
);

create table if not exists hub.rating_details (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  read        bigint references hub.reads on delete cascade,
  work        bigint references hub.works on delete cascade,
  title       text,             -- only when it matches no work
  date        date,
  category    text,
  gut         numeric,
  criteria    text,
  standout    text,
  fatal_flaw  text,
  suggested   numeric,
  final       numeric,
  updated_at  timestamptz not null default now()
);

create table if not exists hub.settings (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  key         text not null,
  value       text,
  note        text,
  updated_at  timestamptz not null default now(),
  unique (user_id, key)
);

-- Series you follow (Library > Series), as books.series_tracker.
create table if not exists hub.series (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  series      text not null,
  author      text,
  publisher   text,
  kind        text,
  status      text,
  released    numeric,
  sold_as     text,
  link        text,
  wiki        text,             -- a character wiki or synopsis page I choose
  notes       text,
  updated_at  timestamptz not null default now(),
  unique (user_id, series)
);

-- ---------- people: authors, cast and crew, artists and bands ----------
create table if not exists hub.people (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  name        text not null,
  kind        text not null default 'person' check (kind in ('person', 'band')),
  country     text,             -- authors: where they're from (Books Insights)
  origin      text,             -- bands: where they formed
  tmdb        text,
  mbid        text,
  setlistfm   text,
  followed    boolean not null default false,   -- watch for new releases
  want_live   boolean not null default false,   -- want to see live
  want_why    text,
  notes       text,
  updated_at  timestamptz not null default now()
);
create index if not exists people_name_idx on hub.people (user_id, lower(name));

-- Who did what on a work: Author, Director, Star, Cinematographer, Composer, Creator, Artist ...
create table if not exists hub.credits (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  work        bigint not null references hub.works on delete cascade,
  person      bigint not null references hub.people on delete cascade,
  role        text not null,
  sort_order  numeric,
  updated_at  timestamptz not null default now(),
  unique (work, person, role)
);

-- Band members and the like.
create table if not exists hub.person_links (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  person      bigint not null references hub.people on delete cascade,
  other       bigint not null references hub.people on delete cascade,
  type        text not null default 'Member',
  note        text,
  updated_at  timestamptz not null default now(),
  check (person <> other),
  unique (person, other, type)
);

-- ---------- TV seasons (filled in from TMDB) ----------
create table if not exists hub.seasons (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  work        bigint not null references hub.works on delete cascade,
  number      integer not null,
  episodes    integer,
  runtime     numeric,          -- minutes, a usual episode
  premiere    date,
  finale      date,
  online      numeric,          -- the online rating, out of 10
  updated_at  timestamptz not null default now(),
  unique (work, number)
);

-- ---------- release dates: Australian cinema / digital / disc, games per platform ----------
-- year alone when only the year is known ("2028").
create table if not exists hub.release_dates (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  work        bigint not null references hub.works on delete cascade,
  kind        text not null,    -- Cinema, Digital, Disc, Vinyl, or a platform (PS5, Switch ...)
  region      text not null default 'AU',
  date        date,
  year        integer,
  updated_at  timestamptz not null default now(),
  unique (work, kind, region)
);

-- ---------- awards (films: Oscars and the like) ----------
create table if not exists hub.awards (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  work        bigint not null references hub.works on delete cascade,
  award       text not null,    -- Oscars, BAFTA ...
  category    text,
  year        integer,
  won         boolean not null default false,
  person      bigint references hub.people on delete set null,
  updated_at  timestamptz not null default now()
);

-- ---------- album tracks (filled in from MusicBrainz; setlists lead back to albums) ----------
create table if not exists hub.tracks (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  work        bigint not null references hub.works on delete cascade,
  disc        integer not null default 1,
  position    integer not null,
  title       text not null,
  minutes     numeric,
  updated_at  timestamptz not null default now(),
  unique (work, disc, position)
);

-- ---------- gigs: the night itself ----------
create table if not exists hub.gigs (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  date        date not null,
  end_date    date,             -- multi-day festivals
  name        text,             -- festival or tour name
  venue       text,
  city        text,
  setlistfm   text,
  playlist    text,             -- link to the Spotify playlist
  notes       text,
  updated_at  timestamptz not null default now()
);

-- The bill: each act, its order and set time, and the setlist from setlist.fm.
create table if not exists hub.gig_acts (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  gig         bigint not null references hub.gigs on delete cascade,
  person      bigint not null references hub.people on delete cascade,
  headliner   boolean not null default false,
  sort_order  numeric,
  set_time    text,
  tour        text,
  setlist     jsonb,            -- songs in order, as setlist.fm gives them
  updated_at  timestamptz not null default now(),
  unique (gig, person)
);

-- ---------- characters (books, kept per series so they carry from book to book) ----------
create table if not exists hub.characters (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  series      text not null,    -- the series name, as on works.series
  name        text not null,
  who         text,
  related_to  bigint references hub.characters on delete set null,
  relation    text,             -- "brother of"
  faction     text,
  first_book  numeric,          -- series number of the book they first appear in
  fate        text,             -- Alive, Died in book N, Died?
  notes       text,
  updated_at  timestamptz not null default now()
);

-- ---------- goals: per section per year ----------
create table if not exists hub.goals (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  kind        text not null check (kind in ('book', 'film', 'tv', 'album', 'game')),
  year        integer not null,
  target      numeric not null,
  unit        text not null,    -- books, pages, films, hours, episodes, albums, games
  updated_at  timestamptz not null default now(),
  unique (user_id, kind, year, unit)
);

-- Which old books.books row went where (migration bookkeeping; dropped after the switch).
create table if not exists hub.legacy_books (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  legacy_id   integer not null,
  work        bigint not null references hub.works on delete cascade,
  read        bigint references hub.reads on delete set null,
  updated_at  timestamptz not null default now(),
  unique (user_id, legacy_id)
);

-- Lookups the app and the migration use.
create index if not exists entries_work_idx    on hub.entries (work);
create index if not exists reads_entry_idx     on hub.reads (entry);
create index if not exists log_read_idx        on hub.log (read);
create index if not exists log_date_idx        on hub.log (user_id, date);
create index if not exists copies_entry_idx    on hub.copies (entry);
create index if not exists list_items_list_idx on hub.list_items (list);
create index if not exists credits_work_idx    on hub.credits (work);
create index if not exists credits_person_idx  on hub.credits (person);
create index if not exists seasons_work_idx    on hub.seasons (work);
create index if not exists gig_acts_gig_idx    on hub.gig_acts (gig);
create index if not exists gig_acts_person_idx on hub.gig_acts (person);
create index if not exists works_kind_idx      on hub.works (user_id, kind);

-- ---------- matching keys (the same rules as Our Library's readKey) ----------
-- title_key: lower case, no accents or punctuation, no leading The / A / An.
create or replace function hub.title_key(t text) returns text
language sql immutable parallel safe set search_path = '' as $$
  select regexp_replace(
           btrim(regexp_replace(regexp_replace(lower(regexp_replace(normalize(coalesce(t, ''), NFKD),
                 '[̀-ͯ]', '', 'g')), '[^a-z0-9 ]', ' ', 'g'), '\s+', ' ', 'g')),
           '^(the|a|an) ', '')
$$;

-- author_key: the first author in a cell, "Last, First" turned round, no accents, case, dots or
-- spaces differences, runs of initials joined ("J. R. R. Tolkien" and "Tolkien, J.R.R." both
-- give "jrr tolkien"). Mirrors authorSplit / authorKeyOf / authorFirstKey in Our Library.
create or replace function hub.author_key(cell text) returns text
language plpgsql immutable parallel safe set search_path = '' as $$
declare
  s text; seg text; parts text[]; aw text[]; bw text[]; nm text; w text[]; x text;
  out text[] := '{}'; lastinit boolean := false; n int;
begin
  s := btrim(regexp_replace(coalesce(cell, ''), '\s+', ' ', 'g'));
  if s = '' then return ''; end if;
  foreach seg in array regexp_split_to_array(s, '\s*[;/&]\s*|\s+and\s+', 'i') loop
    select coalesce(array_agg(btrim(p) order by i), '{}') into parts
      from unnest(string_to_array(seg, ',')) with ordinality as u(p, i) where btrim(p) <> '';
    continue when cardinality(parts) = 0;
    nm := parts[1];
    if cardinality(parts) = 2 then
      aw := string_to_array(parts[1], ' '); bw := string_to_array(parts[2], ' ');
      if replace(parts[2], '.', '') ~* '^(jr|sr|ii|iii|iv)$' then
        nm := parts[1] || ' ' || parts[2];                                    -- "King, Jr."
      elsif cardinality(aw) <= 3 and cardinality(bw) <= 3
        and (cardinality(aw) = 1
             or (select bool_and(y ~ '^[A-Za-z]\.?$') from unnest(bw) y)
             or aw[1] ~* '^(de|del|della|di|da|du|dos|la|le|van|von|der|den|ter|ten|el|al|bin|ibn|st)$') then
        nm := parts[2] || ' ' || parts[1];                                    -- "Last, First"
      end if;
    end if;
    exit;
  end loop;
  if nm is null then return ''; end if;
  nm := lower(regexp_replace(normalize(nm, NFKD), '[̀-ͯ]', '', 'g'));
  nm := regexp_replace(nm, '\([^)]*\)', ' ', 'g');
  nm := regexp_replace(nm, '[''’`]', '', 'g');
  nm := regexp_replace(nm, '[^a-z0-9 ]', ' ', 'g');
  select coalesce(array_agg(y order by i), '{}') into w
    from unnest(regexp_split_to_array(btrim(nm), '\s+')) with ordinality as u(y, i) where y <> '';
  n := cardinality(w);
  while n > 1 and w[n] ~ '^(jr|sr|ii|iii|iv)$' loop w := w[1:n - 1]; n := n - 1; end loop;
  foreach x in array w loop
    if length(x) = 1 and lastinit then out[cardinality(out)] := out[cardinality(out)] || x;
    else out := out || x; lastinit := length(x) = 1;
    end if;
  end loop;
  return array_to_string(out, ' ');
end $$;

-- The key that decides "same book": title key | first author key.
create or replace function hub.work_key(title text, author text) returns text
language sql immutable parallel safe set search_path = '' as $$
  select hub.title_key(title) || '|' || hub.author_key(author)
$$;

-- ---------- updated_at, RLS, live sync ----------
create or replace function hub.touch() returns trigger
language plpgsql set search_path = '' as $$
begin new.updated_at := now(); return new; end $$;

-- Each kind has its own statuses (see entries above). Checked here because the kind is on the work.
create or replace function hub.status_ok(k text, st text) returns boolean
language sql immutable parallel safe set search_path = '' as $$
  select st = any (case k
    when 'book'  then array['Want', 'To read', 'Reading', 'Paused', 'Finished', 'DNF', 'Removed']
    when 'film'  then array['Watchlist', 'Watched', 'DNF', 'Removed']
    when 'tv'    then array['Watchlist', 'Watching', 'Paused', 'Finished', 'DNF', 'Removed']
    when 'album' then array['Want', 'To listen', 'Listened', 'Removed']
    when 'game'  then array['Playlist', 'Playing', 'Played', 'DNF', 'Removed']
    else array[]::text[] end)
$$;

create or replace function hub.check_status() returns trigger
language plpgsql set search_path = '' as $$
declare k text;
begin
  select w.kind into k from hub.works w where w.row_id = new.work;
  if not hub.status_ok(k, new.status) then
    raise exception 'Status "%" is not one of the % statuses.', new.status, k using errcode = '23514';
  end if;
  return new;
end $$;

drop trigger if exists check_status on hub.entries;
create trigger check_status before insert or update of status, work on hub.entries
  for each row execute function hub.check_status();

do $$
declare t text;
begin
  foreach t in array array['works','entries','reads','log','copies','tags','work_tags','links','lists',
                           'list_items','quotes','contents','rating_details','settings','series','legacy_books',
                           'sets','people','credits','person_links','seasons','release_dates','awards',
                           'tracks','gigs','gig_acts','characters','goals'] loop
    execute format('alter table hub.%I enable row level security', t);
    execute format('create index if not exists %I on hub.%I (user_id)', t || '_user_idx', t);
    execute format('drop trigger if exists touch on hub.%I', t);
    execute format('create trigger touch before update on hub.%I for each row execute function hub.touch()', t);
    execute format('drop policy if exists "own rows" on hub.%I', t);
    execute format('create policy "own rows" on hub.%I for all to authenticated
                    using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()))', t);
    if t <> 'legacy_books' and not exists (select 1 from pg_publication_tables
                   where pubname = 'supabase_realtime' and schemaname = 'hub' and tablename = t) then
      execute format('alter publication supabase_realtime add table hub.%I', t);
    end if;
  end loop;
end $$;

-- Access: signed-in users only (RLS above narrows that to their own rows).
revoke all on schema hub from anon, public;
revoke all on all tables in schema hub from anon, public;
grant usage on schema hub to authenticated;
grant select, insert, update, delete on all tables in schema hub to authenticated;
grant usage, select on all sequences in schema hub to authenticated;
revoke execute on function hub.touch(), hub.check_status() from public, anon, authenticated;
revoke execute on function hub.status_ok(text, text) from public, anon;
grant execute on function hub.status_ok(text, text) to authenticated;
revoke execute on function hub.title_key(text), hub.author_key(text), hub.work_key(text, text) from public, anon;
grant execute on function hub.title_key(text), hub.author_key(text), hub.work_key(text, text) to authenticated;

-- Tell the Data API to pick up the new tables.
notify pgrst, 'reload schema';

-- Check: expect 28 rows (30 once 08-refresh.sql has run), every one with rls_on true.
select c.relname as "table", c.relrowsecurity as rls_on
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'hub' and c.relkind = 'r'
order by 1;
