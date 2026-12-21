-- Entertainment Hub: copy Our Library (books.*) into the hub (hub.*) and reshape it.
-- Run after 01-schema.sql: SQL Editor > New query > paste all of this > Run.
--
-- READ THIS FIRST
--   * It only READS the books schema. Our Library keeps working exactly as it does today.
--   * It REPLACES the owner's hub data each time it runs: everything in hub.* for the owner is
--     deleted and copied afresh from books.*. That is what makes it safe to re-run until the
--     switch-over (SPEC section 9). Anything typed into the hub app is lost on a re-run.
--   * When you start using the hub for real, lock it so a stray re-run can't wipe it:
--       insert into hub.settings (user_id, key, value)
--       select user_id, 'migrationLocked', 'true' from shared.owners
--       on conflict (user_id, key) do update set value = 'true';
--   * It clears the WHOLE hub, not just books. So run it first, before the films, TV, music
--     and games are brought in from the archive sheets, and lock it (below) before they are.
--   * It copies the owner's rows only (the account in shared.owners, set by
--     control-room/supabase/owner-only.sql). Family members are not copied yet.
--   * It runs as one transaction: if anything fails, nothing in the hub changes.
--
-- WHAT YOU SEE: a check summary (also in 03-check.sql). Compare the "Our Library" column with
-- the app today; OK shows ✓ where the two must match, ⚠ where they don't, and "info" where
-- a difference is expected (the last column says why).
--
-- HOW BOOKS ARE RESHAPED (SPEC section 5)
--   * Rows with the same title and first author (Our Library's re-read rule) become ONE work
--     and ONE entry, with one read per row that was started.
--   * Status per row: TBR -> To read; Re-read with a finish date -> a finished read; Re-read
--     started but not finished -> Reading; Re-read not started -> a planned re-read (To read).
--   * The entry's status is the most active of its rows: Reading, Paused, To read, Finished, DNF.
--     Removed only when every row is Removed.
--   * A TBR or Removed row that has reading logged against it still gets a read (Paused, or
--     Finished if it has a finish date), so no logged pages lose their book.
--   * tier: Up next / Soon / Someday -> Next 10 / This year / One day (To read entries only).
--   * theme1-3 -> tags. copies "Kobo | Physical" -> one copies row each. loaned / loanee -> the
--     Physical copy (a Physical copy is added if a lent book listed none). awards -> trophy.
--   * Wishlist -> works with status Want and a stage; its other fields go into notes. Rows
--     already in the library are skipped. Wishlist archive rows that aren't in the library
--     come across as Removed (recoverable), with a note saying where they came from.
--   * Reading lists match works by title and first author; a book on a list that isn't in the
--     library becomes a work with no entry. Contents: only the newest saved set per book.

-- ---------- helpers (migration only) ----------

-- The status a single books.books row stands for.
create or replace function hub.mig_eff(status text, started date, finished date) returns text
language sql immutable set search_path = '' as $$
  select case btrim(coalesce(status, ''))
    when 'Reading'  then 'Reading'
    when 'Paused'   then 'Paused'
    when 'Finished' then 'Finished'
    when 'DNF'      then 'DNF'
    when 'Removed'  then 'Removed'
    when 'TBR'      then 'To read'
    when 'Re-read'  then case when finished is not null then 'Finished'
                              when started  is not null then 'Reading'
                              else 'To read' end
    else 'Unknown' end
$$;

-- Book / Graphic novel / Comic, from Our Library's format words (wishKind).
create or replace function hub.mig_kind(v text) returns text
language sql immutable set search_path = '' as $$
  select case lower(btrim(coalesce(v, '')))
    when 'book' then 'Book'
    when 'graphic novel' then 'Graphic novel' when 'manga' then 'Graphic novel'
    when 'comic' then 'Comic' when 'issues' then 'Comic' when 'deluxe' then 'Comic'
    when 'omnibus' then 'Comic' when 'compendium' then 'Comic' when 'box set' then 'Comic'
    when 'limited edition' then 'Comic'
  end
$$;

create or replace function hub.mig_tier(v text) returns text
language sql immutable set search_path = '' as $$
  select case lower(btrim(coalesce(v, '')))
    when 'up next' then 'Next 10' when 'next 10' then 'Next 10'
    when 'soon' then 'This year' when 'this year' then 'This year'
    when 'someday' then 'One day' when 'one day' then 'One day'
  end
$$;

create or replace function hub.mig_award(v text) returns boolean
language sql immutable set search_path = '' as $$
  select lower(btrim(coalesce(v, ''))) not in ('', 'no', 'none', '-', 'n', 'false')
$$;

create or replace function hub.mig_owner() returns uuid
language plpgsql stable set search_path = '' as $$
declare n int; u uuid;
begin
  if to_regclass('shared.owners') is null then
    raise exception 'shared.owners is missing. Run control-room/supabase/owner-only.sql first. Nothing was changed.';
  end if;
  execute 'select count(*), min(user_id::text)::uuid from shared.owners' into n, u;
  if n <> 1 then
    raise exception 'Expected exactly one account in shared.owners, found %. Nothing was changed.', n;
  end if;
  return u;
end $$;

-- ---------- the migration ----------
do $$
declare
  uid uuid := hub.mig_owner();
  nxt int;
begin
  if exists (select 1 from hub.settings where user_id = uid and key = 'migrationLocked' and lower(value) = 'true') then
    raise exception 'The hub is locked (setting migrationLocked = true), so it was not replaced. Nothing was changed.';
  end if;

  -- 1. Clear the owner's hub data.
  delete from hub.log            where user_id = uid;
  delete from hub.rating_details where user_id = uid;
  delete from hub.quotes         where user_id = uid;
  delete from hub.contents       where user_id = uid;
  delete from hub.list_items     where user_id = uid;
  delete from hub.lists          where user_id = uid;
  delete from hub.copies         where user_id = uid;
  delete from hub.work_tags      where user_id = uid;
  delete from hub.tags           where user_id = uid;
  delete from hub.links          where user_id = uid;
  delete from hub.legacy_books   where user_id = uid;
  delete from hub.reads          where user_id = uid;
  delete from hub.entries        where user_id = uid;
  delete from hub.works          where user_id = uid;
  delete from hub.settings       where user_id = uid;
  delete from hub.series         where user_id = uid;
  delete from hub.characters     where user_id = uid;
  delete from hub.goals          where user_id = uid;
  delete from hub.gigs           where user_id = uid;   -- gig_acts go with them
  delete from hub.people         where user_id = uid;   -- credits and person_links go with them
  delete from hub.sets           where user_id = uid;

  -- 2. Stage the owner's book rows with their status and work key.
  drop table if exists pg_temp.m_rows, pg_temp.m_groups, pg_temp.m_work, pg_temp.m_wish, pg_temp.m_arch, pg_temp.m_list;
  create temp table m_rows on commit drop as
  select b.id, b.title, b.author, b.status,
         hub.mig_eff(b.status, b.start_date, b.finish_date) as eff,
         b.rating, b.favourite, b.cover, b.current_page, b.pages, b.start_date, b.finish_date,
         b.series, b.series_num, b.type, b.format, b.publisher, b.genre, b.theme1, b.theme2, b.theme3,
         b.year, b.awards, b.tier, b.up_next_order, b.why, b.added, b.copies, b.isbn,
         b.loaned, b.loanee, b.synopsis, b.notes,
         coalesce((to_jsonb(b) ->> 'hidden')::boolean, false) as hidden,
         case when hub.title_key(b.title) = '' then 'id:' || b.id else hub.work_key(b.title, b.author) end as gkey,
         exists (select 1 from books.reading_log l
                 where l.user_id = uid and l.book_id = b.id and l.pages > 0
                   and coalesce(l.source, '') <> 'deleted') as has_log,
         true as live
  from books.books b where b.user_id = uid;

  create temp table m_groups on commit drop as
  select gkey, min(id) as legacy_id, bool_and(eff = 'Removed') as all_removed,
         (row_number() over (order by min(id)))::int as work_id
  from m_rows group by gkey;

  -- A Removed row only counts when every row of its book is Removed.
  update m_rows r set live = (r.eff <> 'Removed' or g.all_removed) from m_groups g where g.gkey = r.gkey;

  -- 3. Works: each field from the newest row that has it (live rows first).
  insert into hub.works (user_id, id, kind, title, creators, year, type, form, pages, series, series_num,
                         publisher, genre, synopsis, cover, award, isbn, legacy_id)
  select uid, g.work_id, 'book',
    coalesce((array_agg(btrim(r.title) order by not r.live, r.id desc) filter (where btrim(r.title) <> ''))[1], '(no title)'),
    (array_agg(btrim(r.author)    order by not r.live, r.id desc) filter (where btrim(r.author) <> ''))[1],
    (array_agg(r.year             order by not r.live, r.id desc) filter (where r.year is not null))[1],
    coalesce(hub.mig_kind((array_agg(r.format order by not r.live, r.id desc) filter (where btrim(r.format) <> ''))[1]),
             hub.mig_kind((array_agg(r.type   order by not r.live, r.id desc) filter (where btrim(r.type) <> ''))[1]),
             'Book'),
    (array_agg(btrim(r.type)      order by not r.live, r.id desc) filter (where btrim(r.type) <> ''))[1],
    (array_agg(r.pages            order by not r.live, r.id desc) filter (where r.pages is not null))[1],
    (array_agg(btrim(r.series)    order by not r.live, r.id desc) filter (where btrim(r.series) <> ''))[1],
    (array_agg(r.series_num       order by not r.live, r.id desc) filter (where r.series_num is not null))[1],
    (array_agg(btrim(r.publisher) order by not r.live, r.id desc) filter (where btrim(r.publisher) <> ''))[1],
    (array_agg(btrim(r.genre)     order by not r.live, r.id desc) filter (where btrim(r.genre) <> ''))[1],
    (array_agg(r.synopsis         order by not r.live, r.id desc) filter (where btrim(r.synopsis) <> ''))[1],
    (array_agg(btrim(r.cover)     order by not r.live, r.id desc) filter (where btrim(r.cover) <> ''))[1],
    bool_or(hub.mig_award(r.awards)),
    (array_agg(btrim(r.isbn)      order by not r.live, r.id desc) filter (where btrim(r.isbn) <> ''))[1],
    g.legacy_id
  from m_rows r join m_groups g using (gkey)
  group by g.gkey, g.work_id, g.legacy_id
  order by g.work_id;

  -- Key -> work, for everything that matches by title and first author from here on.
  create temp table m_work on commit drop as
  select g.gkey, w.row_id as work
  from m_groups g join hub.works w on w.user_id = uid and w.id = g.work_id;

  -- 4. Entries: one per work.
  insert into hub.entries (user_id, work, status, tier, tier_order, rating, favourite, why, notes, hidden, added)
  select uid, m.work, s.status,
    case when s.status = 'To read' then hub.mig_tier(
      (array_agg(r.tier order by r.id desc) filter (where r.live and r.eff = 'To read' and hub.mig_tier(r.tier) is not null))[1]) end,
    case when s.status = 'To read' then
      (array_agg(r.up_next_order order by r.id desc) filter (where r.live and r.eff = 'To read' and hub.mig_tier(r.tier) is not null))[1] end,
    coalesce((array_agg(r.rating order by r.finish_date desc nulls last, r.id desc) filter (where r.live and r.eff = 'Finished' and r.rating > 0))[1],
             (array_agg(r.rating order by r.id desc) filter (where r.live and r.rating > 0))[1]),
    coalesce(bool_or(r.favourite) filter (where r.live), false),
    (array_agg(btrim(r.why) order by not r.live, r.id desc) filter (where btrim(r.why) <> ''))[1],
    string_agg(distinct btrim(r.notes), E'\n\n') filter (where btrim(r.notes) <> ''),
    bool_or(r.hidden),
    min(r.added)
  from m_rows r join m_work m using (gkey)
  join (
    select gkey, case
      when bool_and(eff = 'Removed') then 'Removed'
      when bool_or(eff = 'Reading')  filter (where live) then 'Reading'
      when bool_or(eff = 'Paused')   filter (where live) then 'Paused'
      when bool_or(eff in ('To read', 'Unknown')) filter (where live) then 'To read'
      when bool_or(eff = 'Finished') filter (where live) then 'Finished'
      when bool_or(eff = 'DNF')      filter (where live) then 'DNF'
      else 'To read' end as status
    from m_rows group by gkey
  ) s using (gkey)
  group by m.work, s.status;

  -- 5. Reads: one per row that was started (see the header for the rule).
  insert into hub.reads (user_id, entry, status, started, finished, rating, current, legacy_id)
  select uid, e.row_id, x.rs, x.start_date, x.finish_date, x.rating, x.current_page, x.id
  from (
    select r.*, case
      when r.live and r.eff in ('Reading', 'Paused', 'Finished', 'DNF') then r.eff
      when r.has_log or (r.eff = 'Removed' and r.live and (r.start_date is not null or r.finish_date is not null))
        then case when r.finish_date is not null then 'Finished' else 'Paused' end
    end as rs
    from m_rows r
  ) x
  join m_work m using (gkey)
  join hub.entries e on e.user_id = uid and e.work = m.work
  where x.rs is not null
  order by x.id;

  insert into hub.legacy_books (user_id, legacy_id, work, read)
  select uid, r.id, m.work, rd.row_id
  from m_rows r join m_work m using (gkey)
  left join hub.reads rd on rd.user_id = uid and rd.legacy_id = r.id;

  -- 6. Copies, one per format per work, then loans.
  insert into hub.copies (user_id, entry, format)
  select uid, e.row_id, c.fmt
  from (
    select r.gkey, (array_agg(btrim(f) order by r.id desc))[1] as fmt
    from m_rows r, regexp_split_to_table(coalesce(r.copies, ''), '\s*[|,;]\s*') f
    where r.live and btrim(f) <> ''
    group by r.gkey, lower(btrim(f))
  ) c
  join m_work m using (gkey) join hub.entries e on e.user_id = uid and e.work = m.work
  order by e.row_id, c.fmt;

  drop table if exists pg_temp.m_loan;
  create temp table m_loan on commit drop as
  select distinct on (r.gkey) e.row_id as entry,
         nullif(btrim(r.loanee), '') as lent_to,
         case when btrim(r.loaned) ~ '^\d{4}-\d{2}-\d{2}' then left(btrim(r.loaned), 10)::date end as lent_on
  from m_rows r join m_work m using (gkey) join hub.entries e on e.user_id = uid and e.work = m.work
  where r.live and (btrim(r.loanee) <> '' or lower(btrim(coalesce(r.loaned, ''))) not in ('', 'no', 'false', 'n'))
  order by r.gkey, r.id desc;

  insert into hub.copies (user_id, entry, format)
  select uid, l.entry, 'Physical' from m_loan l
  where not exists (select 1 from hub.copies c where c.entry = l.entry);

  update hub.copies c set lent = true, lent_to = l.lent_to, lent_on = l.lent_on
  from m_loan l
  where c.row_id = (select c2.row_id from hub.copies c2 where c2.entry = l.entry
                    order by lower(c2.format) = 'physical' desc, c2.row_id limit 1);

  -- 7. Tags from theme1-3 (one tag per spelling, ignoring case).
  insert into hub.tags (user_id, name)
  select uid, (array_agg(btrim(t) order by r.id))[1]
  from m_rows r, unnest(array[r.theme1, r.theme2, r.theme3]) t
  where r.live and btrim(t) <> ''
  group by lower(btrim(t))
  order by 2;

  insert into hub.work_tags (user_id, work, tag)
  select distinct uid, m.work, tg.row_id
  from m_rows r join m_work m using (gkey), unnest(array[r.theme1, r.theme2, r.theme3]) t
  join hub.tags tg on tg.user_id = uid and lower(tg.name) = lower(btrim(t))
  where r.live and btrim(t) <> '';

  -- 8. Reading log: every entry, kept in order. Deleted entries stay deleted.
  insert into hub.log (user_id, date, read, amount, unit, reached, minutes, logged_at, source, title, legacy_book_id)
  select uid, l.date, lb.read, l.pages, 'pages', l.page_reached, l.minutes,
         case when l.logged_at ~ '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$' then l.logged_at::timestamp end,
         l.source, case when lb.read is null then l.title end, l.book_id
  from books.reading_log l
  left join hub.legacy_books lb on lb.user_id = uid and lb.legacy_id = l.book_id
  where l.user_id = uid
  order by l.row_id;

  -- 9. Rating breakdowns: to the read they rate.
  insert into hub.rating_details (user_id, read, work, title, date, category, gut, criteria, standout, fatal_flaw, suggested, final)
  select uid, lb.read, lb.work, case when lb.work is null then rt.title end,
         rt.date, rt.category, rt.gut, rt.criteria, rt.standout, rt.fatal_flaw, rt.suggested, rt.final
  from books.ratings rt
  left join hub.legacy_books lb on lb.user_id = uid and lb.legacy_id = rt.book_id
  where rt.user_id = uid
  order by rt.row_id;

  -- 10. Contents: the newest saved set for each work.
  insert into hub.contents (user_id, work, story, start_page, saved_at)
  select uid, c.work, c.story, c.start_page, c.saved_at
  from (
    select c.*, lb.work,
           max(c.saved_at) over (partition by c.book_id) as book_newest
    from books.contents c join hub.legacy_books lb on lb.user_id = uid and lb.legacy_id = c.book_id
    where c.user_id = uid
  ) c
  join (
    select distinct on (lb.work) lb.work, c.book_id
    from books.contents c join hub.legacy_books lb on lb.user_id = uid and lb.legacy_id = c.book_id
    where c.user_id = uid
    order by lb.work, c.saved_at desc nulls last, c.book_id desc
  ) best on best.work = c.work and best.book_id = c.book_id
  where c.saved_at is not distinct from c.book_newest
  order by c.row_id;

  -- 11. Settings and tracked series, as they are.
  insert into hub.settings (user_id, key, value, note)
  select uid, s.key, s.value, s.note from books.settings s where s.user_id = uid order by s.row_id;

  insert into hub.series (user_id, series, author, publisher, kind, status, released, sold_as, link, notes)
  select uid, s.series, s.author, s.publisher, s.kind, s.status, s.released, s.sold_as, s.link, s.notes
  from books.series_tracker s where s.user_id = uid order by s.row_id;

  -- 12. Wishlist -> Want. Skipped when the book is already in the library.
  create temp table m_wish on commit drop as
  select w.*,
         case when hub.title_key(w.title) = '' then 'wl:' || w.id else hub.work_key(w.title, w.author) end as gkey
  from books.wishlist w where w.user_id = uid;
  alter table m_wish add column in_library boolean;
  update m_wish w set in_library =
    exists (select 1 from m_rows r where r.id = w.book_id) or exists (select 1 from m_work m where m.gkey = w.gkey);

  select coalesce(max(id), 0) into nxt from hub.works where user_id = uid;
  insert into hub.works (user_id, id, kind, title, creators, type, form, series, series_num, publisher)
  select uid, nxt + (row_number() over (order by min(w.id)))::int, 'book',
    coalesce((array_agg(btrim(w.title) order by w.id) filter (where btrim(w.title) <> ''))[1], '(no title)'),
    (array_agg(btrim(w.author)    order by w.id) filter (where btrim(w.author) <> ''))[1],
    coalesce(hub.mig_kind((array_agg(w.format order by w.id) filter (where btrim(w.format) <> ''))[1]),
             hub.mig_kind((array_agg(w.type   order by w.id) filter (where btrim(w.type) <> ''))[1]), 'Book'),
    (array_agg(btrim(w.type)      order by w.id) filter (where btrim(w.type) <> ''))[1],
    (array_agg(btrim(w.series)    order by w.id) filter (where btrim(w.series) <> ''))[1],
    (array_agg(btrim(w.number)::numeric order by w.id) filter (where btrim(w.number) ~ '^\d+(\.\d+)?$'))[1],
    (array_agg(btrim(w.publisher) order by w.id) filter (where btrim(w.publisher) <> ''))[1]
  from m_wish w where not w.in_library
  group by w.gkey;

  insert into m_work (gkey, work)
  select w.gkey, hw.row_id
  from (select gkey, min(id) as first_id from m_wish where not in_library group by gkey) w
  join (select gkey, (row_number() over (order by min(id)))::int + nxt as id from m_wish where not in_library group by gkey) n using (gkey)
  join hub.works hw on hw.user_id = uid and hw.id = n.id;

  insert into hub.entries (user_id, work, status, stage, added, notes)
  select uid, m.work, 'Want',
    (array_agg(case
       when w.stage in ('Inbox', 'Download', 'Buy', 'Borrow') then w.stage
       when w.stage = 'To download' then 'Download'
       when w.stage = 'To buy' then 'Buy'
       when w.stage = 'To borrow' then 'Borrow'
       when w.stage in ('Waiting', 'Got it') then case w.want_as
         when 'Kobo' then 'Download' when 'PDF' then 'Download' when 'Physical' then 'Buy' when 'Library' then 'Borrow'
         else 'Inbox' end
       else 'Inbox' end order by w.id))[1],
    min(w.added),
    string_agg(concat_ws(E'\n',
      nullif(btrim(w.notes), ''),
      'Availability: ' || case when w.stage = 'Waiting' then 'Coming soon'
                               when w.checked = 'Unavailable' then 'Not available'
                               else nullif(btrim(w.checked), '') end
                       || coalesce(' (checked ' || w.checked_on || ')', ''),
      'Release: '  || nullif(btrim(w.release), ''),
      'Get it as: '|| nullif(btrim(w.want_as), ''),
      'Price: '    || nullif(btrim(w.price), ''),
      'Link: '     || nullif(btrim(w.link), ''),
      'Seen in: '  || nullif(btrim(w.seen_in), ''),
      'Interest: ' || nullif(btrim(w.interest), ''),
      'Waiting: '  || nullif(btrim(w.waiting), ''),
      case when w.gift then 'Gift idea' end,
      'Wishlist ' || w.id), E'\n\n' order by w.id)
  from m_wish w join m_work m using (gkey)
  where not w.in_library
  group by m.work;

  -- 13. Wishlist archive: only rows that never reached the library, as Removed.
  create temp table m_arch on commit drop as
  select a.*,
         case when hub.title_key(a.title) = '' then 'wa:' || a.id else hub.work_key(a.title, a.author) end as gkey
  from books.wishlist_archive a where a.user_id = uid;
  alter table m_arch add column in_library boolean;
  update m_arch a set in_library =
    exists (select 1 from m_rows r where r.id = a.book_id) or exists (select 1 from m_work m where m.gkey = a.gkey);

  select coalesce(max(id), 0) into nxt from hub.works where user_id = uid;
  insert into hub.works (user_id, id, kind, title, creators, type, form, series, pages)
  select uid, nxt + (row_number() over (order by min(a.id)))::int, 'book',
    coalesce((array_agg(btrim(a.title) order by a.id) filter (where btrim(a.title) <> ''))[1], '(no title)'),
    (array_agg(btrim(a.author) order by a.id) filter (where btrim(a.author) <> ''))[1],
    coalesce(hub.mig_kind((array_agg(a.format order by a.id) filter (where btrim(a.format) <> ''))[1]),
             hub.mig_kind((array_agg(a.type   order by a.id) filter (where btrim(a.type) <> ''))[1]), 'Book'),
    (array_agg(btrim(a.type)   order by a.id) filter (where btrim(a.type) <> ''))[1],
    (array_agg(btrim(a.series) order by a.id) filter (where btrim(a.series) <> ''))[1],
    (array_agg(a.pages         order by a.id) filter (where a.pages is not null))[1]
  from m_arch a where not a.in_library
  group by a.gkey;

  insert into m_work (gkey, work)
  select n.gkey, hw.row_id
  from (select gkey, (row_number() over (order by min(id)))::int + nxt as id from m_arch where not in_library group by gkey) n
  join hub.works hw on hw.user_id = uid and hw.id = n.id;

  insert into hub.entries (user_id, work, status, notes)
  select uid, m.work, 'Removed',
    'From the wishlist archive.' || E'\n' || string_agg(concat_ws(E'\n',
      nullif(btrim(a.notes), ''),
      'Status: '       || nullif(btrim(a.status), ''),
      'Available: '    || nullif(btrim(a.available), ''),
      'ETA: '          || nullif(btrim(a.eta), ''),
      'Cost: '         || nullif(btrim(a.cost), ''),
      'Source: '       || nullif(btrim(a.source), ''),
      'Reading list: ' || nullif(btrim(a.reading_list), ''),
      'Link: '         || nullif(btrim(a.link), ''),
      'Archive ' || a.id), E'\n\n' order by a.id)
  from m_arch a join m_work m using (gkey)
  where not a.in_library
  group by m.work;

  -- 14. Reading lists. A book not in the library becomes a work with no entry.
  create temp table m_list on commit drop as
  select l.*, coalesce(nullif(btrim(l.list), ''), '(no list)') as list_name,
         case when hub.title_key(l.title) = '' then 'rl:' || l.id else hub.work_key(l.title, l.author) end as gkey
  from books.reading_lists l where l.user_id = uid;

  select coalesce(max(id), 0) into nxt from hub.works where user_id = uid;
  insert into hub.works (user_id, id, kind, title, creators, type)
  select uid, nxt + (row_number() over (order by min(l.id)))::int, 'book',
    coalesce((array_agg(btrim(l.title) order by l.id) filter (where btrim(l.title) <> ''))[1], '(no title)'),
    (array_agg(btrim(l.author) order by l.id) filter (where btrim(l.author) <> ''))[1],
    'Book'
  from m_list l where not exists (select 1 from m_work m where m.gkey = l.gkey)
  group by l.gkey;

  insert into m_work (gkey, work)
  select n.gkey, hw.row_id
  from (select gkey, (row_number() over (order by min(id)))::int + nxt as id
        from m_list l where not exists (select 1 from m_work m where m.gkey = l.gkey) group by gkey) n
  join hub.works hw on hw.user_id = uid and hw.id = n.id;

  insert into hub.lists (user_id, name)
  select distinct uid, list_name from m_list order by 2;

  insert into hub.list_items (user_id, list, work, sort_order, status, notes, legacy_id)
  select uid, hl.row_id, m.work, l.sort_order, l.status, l.notes, l.id
  from m_list l
  join hub.lists hl on hl.user_id = uid and hl.name = l.list_name
  join m_work m using (gkey)
  order by l.row_id;

  -- 15. Quotes: by book id, else by title and author.
  insert into hub.quotes (user_id, work, quote, from_title, character, author, page, added)
  select uid, coalesce(lb.work, m.work), q.quote, q.from_title, q.character, q.author, q.page, q.added
  from books.quotes q
  left join hub.legacy_books lb on lb.user_id = uid and lb.legacy_id = q.book_id
  left join m_work m on lb.work is null and hub.title_key(q.from_title) <> ''
                    and m.gkey = hub.work_key(q.from_title, q.author)
  where q.user_id = uid
  order by q.row_id;

  raise notice 'Hub migrated for one account. Read the check summary below.';
end $$;

-- ---------- the check summary ----------
create or replace function hub.mig_summary()
returns table ("#" int, "What" text, "Our Library" numeric, "Hub" numeric, "OK" text, "Why they can differ" text)
language plpgsql volatile set search_path = '' as $$
declare
  uid uuid := hub.mig_owner();
  yr int := extract(year from (now() at time zone 'Australia/Melbourne'))::int;
  i int := 0;
  rr_fin numeric; rr_now numeric; rr_plan numeric;
begin
  create temp table if not exists s_rows (id int, eff text, live boolean, gkey text, has_log boolean,
    favourite boolean, awards text, copies text, loaned text, loanee text, theme1 text, theme2 text, theme3 text,
    finish_date date, status text) on commit drop;
  truncate s_rows;
  insert into s_rows
  select b.id, hub.mig_eff(b.status, b.start_date, b.finish_date),
         true,
         case when hub.title_key(b.title) = '' then 'id:' || b.id else hub.work_key(b.title, b.author) end,
         exists (select 1 from books.reading_log l where l.user_id = uid and l.book_id = b.id and l.pages > 0
                 and coalesce(l.source, '') <> 'deleted'),
         b.favourite, b.awards, b.copies, b.loaned, b.loanee, b.theme1, b.theme2, b.theme3, b.finish_date, b.status
  from books.books b where b.user_id = uid;
  update s_rows r set live = (r.eff <> 'Removed' or not exists
    (select 1 from s_rows o where o.gkey = r.gkey and o.eff <> 'Removed'));

  i := i + 1; "#" := i; "What" := 'Book rows';
  select count(*) into "Our Library" from s_rows;
  select count(*) into "Hub" from hub.legacy_books where user_id = uid;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match: every Our Library row is accounted for.';
  return next;

  i := i + 1; "#" := i; "What" := 'Books (works made from those rows)';
  select count(distinct gkey) into "Our Library" from s_rows;
  select count(*) into "Hub" from hub.works where user_id = uid and legacy_id is not null;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match. Fewer than rows: re-reads (same title and first author) are one book now.';
  return next;

  i := i + 1; "#" := i; "What" := 'Books read more than once';
  select count(*) into "Our Library" from (select gkey from s_rows where live and eff = 'Finished' group by gkey having count(*) > 1) x;
  select count(*) into "Hub" from (select e.row_id from hub.entries e join hub.reads r on r.entry = e.row_id
    where e.user_id = uid and e.status <> 'Removed' and r.status = 'Finished' group by e.row_id having count(*) > 1) x;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match. These show the 2× marker.';
  return next;

  i := i + 1; "#" := i; "What" := 'Reading now';
  select count(*) into "Our Library" from s_rows where live and eff = 'Reading';
  select count(*) into "Hub" from hub.reads r join hub.entries e on e.row_id = r.entry
    where r.user_id = uid and e.status <> 'Removed' and r.status = 'Reading';
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match. Our Library counts status Reading plus Re-reads started and not finished.';
  return next;

  i := i + 1; "#" := i; "What" := 'Paused';
  select count(*) into "Our Library" from s_rows where live and eff = 'Paused';
  select count(*) into "Hub" from hub.reads r join hub.entries e on e.row_id = r.entry
    where r.user_id = uid and e.status <> 'Removed' and r.status = 'Paused';
  "OK" := case when "Our Library" = "Hub" then '✓' else 'info' end;
  "Why they can differ" := 'Hub can be higher: a TBR book with pages logged against it becomes a paused read.';
  return next;

  i := i + 1; "#" := i; "What" := 'Finished reads (all time)';
  select count(*) into "Our Library" from s_rows where live and eff = 'Finished';
  select count(*) into "Hub" from hub.reads r join hub.entries e on e.row_id = r.entry
    where r.user_id = uid and e.status <> 'Removed' and r.status = 'Finished';
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match. Our Library counts Finished plus Re-reads with a finish date.';
  return next;

  i := i + 1; "#" := i; "What" := 'Finished in ' || yr;
  select count(*) into "Our Library" from s_rows where live and eff = 'Finished' and extract(year from finish_date) = yr;
  select count(*) into "Hub" from hub.reads r join hub.entries e on e.row_id = r.entry
    where r.user_id = uid and e.status <> 'Removed' and r.status = 'Finished' and extract(year from r.finished) = yr;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match the year count in Our Library.';
  return next;

  i := i + 1; "#" := i; "What" := 'DNF';
  select count(*) into "Our Library" from s_rows where live and eff = 'DNF';
  select count(*) into "Hub" from hub.reads r join hub.entries e on e.row_id = r.entry
    where r.user_id = uid and e.status <> 'Removed' and r.status = 'DNF';
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match.';
  return next;

  i := i + 1; "#" := i; "What" := 'To read (TBR rows → To read books)';
  select count(*) into "Our Library" from s_rows where status = 'TBR';
  select count(*) into "Hub" from hub.entries where user_id = uid and status = 'To read';
  "OK" := 'info';
  "Why they can differ" := 'Hub adds planned re-reads (Re-read, not started); two TBR copies of one book are one entry; a TBR book you are also reading counts as Reading.';
  return next;

  select count(*) filter (where eff = 'Finished'), count(*) filter (where eff = 'Reading'), count(*) filter (where eff = 'To read')
    into rr_fin, rr_now, rr_plan from s_rows where status = 'Re-read';
  i := i + 1; "#" := i; "What" := 'Re-read rows';
  "Our Library" := rr_fin + rr_now + rr_plan; "Hub" := null; "OK" := 'info';
  "Why they can differ" := format('%s with a finish date became finished reads, %s started became Reading, %s not started became planned re-reads (To read).', rr_fin, rr_now, rr_plan);
  return next;

  i := i + 1; "#" := i; "What" := 'Removed';
  select count(*) into "Our Library" from s_rows where status = 'Removed';
  select count(*) into "Hub" from hub.entries where user_id = uid and status = 'Removed' and coalesce(notes, '') not like 'From the wishlist archive.%';
  "OK" := 'info';
  "Why they can differ" := 'Hub counts books, not rows; a Removed duplicate of a book you still have is folded into that book.';
  return next;

  i := i + 1; "#" := i; "What" := 'Rows with a status the migration did not know';
  select count(*) into "Our Library" from s_rows where eff = 'Unknown';
  "Hub" := null;
  "OK" := case when "Our Library" = 0 then '✓' else '⚠' end;
  "Why they can differ" := 'Should be 0. Any here were treated as To read.';
  return next;

  i := i + 1; "#" := i; "What" := 'Favourites';
  select count(distinct gkey) into "Our Library" from s_rows where live and favourite;
  select count(*) into "Hub" from hub.entries where user_id = uid and favourite and status <> 'Want';
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match (counted per book).';
  return next;

  i := i + 1; "#" := i; "What" := 'Award winners (trophy)';
  select count(distinct gkey) into "Our Library" from s_rows where hub.mig_award(awards);
  select count(*) into "Hub" from hub.works where user_id = uid and award;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match (counted per book).';
  return next;

  i := i + 1; "#" := i; "What" := 'Pages logged (all time)';
  select coalesce(sum(pages), 0) into "Our Library" from books.reading_log where user_id = uid and coalesce(source, '') <> 'deleted';
  select coalesce(sum(amount), 0) into "Hub" from hub.log where user_id = uid and coalesce(source, '') <> 'deleted';
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match.';
  return next;

  i := i + 1; "#" := i; "What" := 'Pages logged in ' || yr;
  select coalesce(sum(pages), 0) into "Our Library" from books.reading_log
    where user_id = uid and coalesce(source, '') <> 'deleted' and extract(year from date) = yr;
  select coalesce(sum(amount), 0) into "Hub" from hub.log
    where user_id = uid and coalesce(source, '') <> 'deleted' and extract(year from date) = yr;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match.';
  return next;

  i := i + 1; "#" := i; "What" := 'Log entries (deleted ones included)';
  select count(*) into "Our Library" from books.reading_log where user_id = uid;
  select count(*) into "Hub" from hub.log where user_id = uid;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match.';
  return next;

  i := i + 1; "#" := i; "What" := 'Log entries with no book';
  select count(*) into "Our Library" from books.reading_log l where l.user_id = uid and coalesce(l.source, '') <> 'deleted'
    and not exists (select 1 from books.books b where b.user_id = uid and b.id = l.book_id);
  select count(*) into "Hub" from hub.log where user_id = uid and read is null and coalesce(source, '') <> 'deleted';
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match. These keep their pages and title but belong to no book.';
  return next;

  i := i + 1; "#" := i; "What" := 'Themes → tags';
  select count(distinct lower(btrim(t))) into "Our Library" from s_rows r, unnest(array[r.theme1, r.theme2, r.theme3]) t
    where r.live and btrim(t) <> '';
  select count(*) into "Hub" from hub.tags where user_id = uid;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match. Spellings that differ only in capitals are one tag.';
  return next;

  i := i + 1; "#" := i; "What" := 'Books with each tag';
  select count(distinct (gkey, lower(btrim(t)))) into "Our Library" from s_rows r, unnest(array[r.theme1, r.theme2, r.theme3]) t
    where r.live and btrim(t) <> '';
  select count(*) into "Hub" from hub.work_tags where user_id = uid;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match.';
  return next;

  i := i + 1; "#" := i; "What" := 'Copies (format per book)';
  select count(distinct (gkey, lower(btrim(f)))) into "Our Library"
    from s_rows r, regexp_split_to_table(coalesce(r.copies, ''), '\s*[|,;]\s*') f where r.live and btrim(f) <> '';
  select count(*) into "Hub" from hub.copies where user_id = uid;
  "OK" := case when "Our Library" = "Hub" then '✓' else 'info' end;
  "Why they can differ" := 'Hub is higher by any Physical copy added for a lent book that listed no copies.';
  return next;

  i := i + 1; "#" := i; "What" := 'On loan';
  select count(distinct gkey) into "Our Library" from s_rows
    where live and (btrim(loanee) <> '' or lower(btrim(coalesce(loaned, ''))) not in ('', 'no', 'false', 'n'));
  select count(*) into "Hub" from hub.copies where user_id = uid and lent;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match (counted per book).';
  return next;

  i := i + 1; "#" := i; "What" := 'Wishlist items';
  select count(*) into "Our Library" from books.wishlist where user_id = uid;
  select count(*) into "Hub" from hub.entries where user_id = uid and status = 'Want';
  "OK" := 'info';
  "Why they can differ" := 'Hub is lower by the items already in your library (next row) and by duplicates of one book.';
  return next;

  i := i + 1; "#" := i; "What" := 'Wishlist items already in the library (skipped)';
  select count(*) into "Our Library" from books.wishlist w where w.user_id = uid
    and (exists (select 1 from s_rows r where r.id = w.book_id)
         or (hub.title_key(w.title) <> '' and exists (select 1 from s_rows r where r.gkey = hub.work_key(w.title, w.author))));
  "Hub" := null; "OK" := 'info';
  "Why they can differ" := 'Their details stay in Our Library; the book itself is already in the hub.';
  return next;

  i := i + 1; "#" := i; "What" := 'Wishlist archive rows';
  select count(*) into "Our Library" from books.wishlist_archive where user_id = uid;
  select count(*) into "Hub" from hub.entries where user_id = uid and notes like 'From the wishlist archive.%';
  "OK" := 'info';
  "Why they can differ" := 'Hub holds only those that never reached the library, as Removed (recoverable).';
  return next;

  i := i + 1; "#" := i; "What" := 'Reading lists';
  select count(distinct coalesce(nullif(btrim(list), ''), '(no list)')) into "Our Library" from books.reading_lists where user_id = uid;
  select count(*) into "Hub" from hub.lists where user_id = uid;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match.';
  return next;

  i := i + 1; "#" := i; "What" := 'Reading list entries';
  select count(*) into "Our Library" from books.reading_lists where user_id = uid;
  select count(*) into "Hub" from hub.list_items where user_id = uid;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match.';
  return next;

  i := i + 1; "#" := i; "What" := 'Books only on a reading list (no entry yet)';
  "Our Library" := null;
  select count(*) into "Hub" from hub.works w where w.user_id = uid
    and not exists (select 1 from hub.entries e where e.work = w.row_id);
  "OK" := 'info';
  "Why they can differ" := 'New in the hub: works you have not added to your library.';
  return next;

  i := i + 1; "#" := i; "What" := 'Quotes';
  select count(*) into "Our Library" from books.quotes where user_id = uid;
  select count(*) into "Hub" from hub.quotes where user_id = uid;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match.';
  return next;

  i := i + 1; "#" := i; "What" := 'Quotes not linked to a book';
  select count(*) into "Our Library" from books.quotes q where q.user_id = uid
    and not exists (select 1 from books.books b where b.user_id = uid and b.id = q.book_id);
  select count(*) into "Hub" from hub.quotes where user_id = uid and work is null;
  "OK" := 'info';
  "Why they can differ" := 'Hub can be lower: quotes with no book id are matched by title and author.';
  return next;

  i := i + 1; "#" := i; "What" := 'Rating breakdowns';
  select count(*) into "Our Library" from books.ratings where user_id = uid;
  select count(*) into "Hub" from hub.rating_details where user_id = uid;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match.';
  return next;

  i := i + 1; "#" := i; "What" := 'Anthology contents (current stories)';
  select count(*) into "Our Library" from (
    select c.* from books.contents c
    where c.user_id = uid and exists (select 1 from books.books b where b.user_id = uid and b.id = c.book_id)
      and c.saved_at is not distinct from (select max(c2.saved_at) from books.contents c2 where c2.user_id = uid and c2.book_id = c.book_id)) x;
  select count(*) into "Hub" from hub.contents where user_id = uid;
  "OK" := case when "Our Library" = "Hub" then '✓' else 'info' end;
  "Why they can differ" := 'Older saved versions are left behind. Hub is lower if two reads of one book both had contents (the newest wins).';
  return next;

  i := i + 1; "#" := i; "What" := 'Settings';
  select count(*) into "Our Library" from books.settings where user_id = uid;
  select count(*) into "Hub" from hub.settings where user_id = uid;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match.';
  return next;

  i := i + 1; "#" := i; "What" := 'Tracked series';
  select count(*) into "Our Library" from books.series_tracker where user_id = uid;
  select count(*) into "Hub" from hub.series where user_id = uid;
  "OK" := case when "Our Library" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match.';
  return next;
end $$;

-- The migration helpers are for the SQL Editor only.
revoke execute on function hub.mig_eff(text, date, date), hub.mig_kind(text), hub.mig_tier(text),
  hub.mig_award(text), hub.mig_owner(), hub.mig_summary() from public, anon, authenticated;

notify pgrst, 'reload schema';

select * from hub.mig_summary();
