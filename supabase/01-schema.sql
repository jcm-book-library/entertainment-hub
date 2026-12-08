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
-- id is the permanent number the app shows (new id = highest + 1, T4).
-- legacy_id is the lowest old books.books id that became this work (migration only).
create table if not exists hub.works (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  id          integer not null,
  kind        text not null default 'book' check (kind in ('book', 'film', 'tv', 'album', 'game')),
  title       text not null,
  creators    text,
  year        integer,
  type        text,             -- books: Book / Graphic novel / Comic
  form        text,             -- as typed in the old "type" column: Novel, Manga, Non-fiction ...
  pages       numeric,
  runtime     numeric,          -- minutes (films, albums)
  episodes    numeric,          -- TV
  series      text,
  series_num  numeric,
  publisher   text,
  genre       text,
  synopsis    text,
  cover       text,
  award       boolean not null default false,
  setting     text,
  isbn        text,
  ol_work     text,
  tmdb        text,
  igdb        text,
  mbid        text,
  calibre_id  integer,
  legacy_id   integer,
  updated_at  timestamptz not null default now(),
  unique (user_id, id)
);

-- ---------- entries: you and one work (status, plan, your rating and notes) ----------
create table if not exists hub.entries (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  work        bigint not null references hub.works on delete cascade,
  status      text not null default 'To read'
              check (status in ('Want', 'To read', 'Reading', 'Paused', 'Finished', 'DNF', 'Removed')),
  tier        text check (tier is null or tier in ('Next 10', 'This year', 'One day')),
  tier_order  numeric,
  stage       text check (stage is null or stage in ('Inbox', 'Download', 'Buy', 'Borrow')),   -- Want only
  rating      numeric,
  favourite   boolean not null default false,
  why         text,
  notes       text,
  hidden      boolean not null default false,
  added       date,
  updated_at  timestamptz not null default now(),
  unique (user_id, work)
);

-- ---------- reads: each time through (re-reads keep their own dates) ----------
create table if not exists hub.reads (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  entry       bigint not null references hub.entries on delete cascade,
  status      text not null default 'Reading' check (status in ('Reading', 'Paused', 'Finished', 'DNF')),
  started     date,
  finished    date,             -- for a DNF, the day it was dropped
  rating      numeric,
  current     numeric,          -- page, episode or hour reached
  legacy_id   integer,          -- the books.books id this read came from (migration only)
  updated_at  timestamptz not null default now()
);

-- ---------- log: day by day progress ----------
-- A deleted entry is kept with amount 0 and source 'deleted', as in Our Library.
create table if not exists hub.log (
  row_id         bigint generated always as identity primary key,
  user_id        uuid not null default auth.uid() references auth.users on delete cascade,
  date           date not null,
  read           bigint references hub.reads on delete set null,
  amount         numeric not null default 0,
  unit           text not null default 'pages' check (unit in ('pages', 'episodes', 'minutes')),
  reached        numeric,       -- page (or episode) reached after this entry
  minutes        numeric,       -- time spent, when logged as well as the amount
  logged_at      timestamp,     -- local time the entry was made
  source         text,
  title          text,          -- only when the entry has no read (an old entry with no book)
  legacy_book_id integer,       -- the books.books id it was logged against (migration only)
  updated_at     timestamptz not null default now()
);

-- ---------- copies: things you own ----------
create table if not exists hub.copies (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  entry       bigint not null references hub.entries on delete cascade,
  format      text,             -- Kobo, PDF, Physical, Blu-ray, Vinyl ...
  edition     text,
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
  notes       text,
  updated_at  timestamptz not null default now(),
  unique (user_id, series)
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

do $$
declare t text;
begin
  foreach t in array array['works','entries','reads','log','copies','tags','work_tags','links','lists',
                           'list_items','quotes','contents','rating_details','settings','series','legacy_books'] loop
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
revoke execute on function hub.touch() from public, anon, authenticated;
revoke execute on function hub.title_key(text), hub.author_key(text), hub.work_key(text, text) from public, anon;
grant execute on function hub.title_key(text), hub.author_key(text), hub.work_key(text, text) to authenticated;

-- Tell the Data API to pick up the new tables.
notify pgrst, 'reload schema';

-- Check: expect 16 rows, every one with rls_on true.
select c.relname as "table", c.relrowsecurity as rls_on
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'hub' and c.relkind = 'r'
order by 1;
