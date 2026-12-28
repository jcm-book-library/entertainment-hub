-- 10-switch.sql: bring the hub up to date with Our Library, then make the hub the place reading is logged.
-- Paste into the Supabase SQL Editor and Run. By itself this file changes NOTHING in the hub: it adds one function and shows
-- a preview. The switch is one more line, run on its own when the preview looks right (docs/SETUP-SWITCH.md):
--     select * from hub.catch_up(true);
--
-- It only READS the books schema. Our Library's own data is never changed.
--
-- WHAT IT BRINGS (everything since the migration on 21 Dec; `base` is that moment)
--   * The reading log, afresh and whole. Pages tried out in the hub on books that Our Library has are cleared first, so nothing counts twice.
--   * Books added to Our Library since, and the wishlist's comings and goings.
--   * For a book changed in Our Library since, being read there, or tried out here: its status, page, dates, rating, plan and favourite
--     as Our Library has them. Any other book keeps what the hub says.
--   * Details (pages, series, cover ...): blanks are filled; where only Our Library changed them, its version. Hub edits stay.
--   * Quotes, rating breakdowns, contents, tracked series, reading lists (now matched by book id first), the streak settings.
--   * Books deleted from the hub stay deleted, and their pages stay out.
-- WHAT THE SWITCH DOES AS WELL
--   * Puts a copy of the hub's books as they were in hub_private.before_switch.
--   * Points shared.activity (what The Brain reads) at the hub's log.
--   * Sets hub.settings 'switched' to today. The app reads it, and this function refuses to run again after it.

create schema if not exists hub_private;
revoke all on schema hub_private from public, anon, authenticated;

create or replace function hub.catch_up(apply boolean default false)
returns table ("What" text, "How many" text, "Which" text)
language plpgsql set search_path = '' as $$
declare
  uid uuid := hub.mig_owner();
  base timestamptz; nxt int; today date := (now() at time zone 'Australia/Melbourne')::date; report jsonb := '[]'; was text; n numeric; m numeric; names text;
begin
  select value into was from hub.settings where user_id = uid and key = 'switched';
  if was is not null then raise exception 'The switch was already made on %, so nothing was changed. If something was logged in Our Library since, ask Claude to bring it across.', was; end if;
  select min(updated_at) into base from hub.legacy_books where user_id = uid;
  if base is null then raise exception 'The hub has no books from Our Library yet. Nothing was changed.'; end if;

  -- Everything happens inside this block. A preview raises HB001 at the end, which undoes all of it and keeps only the report.
  begin
    -- 0. As it was.
    if apply then
      create table if not exists hub_private.before_switch (at timestamptz not null default now(), kept jsonb not null);
      alter table hub_private.before_switch enable row level security;
      revoke all on hub_private.before_switch from public, anon, authenticated;
      insert into hub_private.before_switch (kept) select jsonb_build_object(
        'works', (select jsonb_agg(to_jsonb(x)) from hub.works x where x.user_id = uid and x.kind = 'book'),
        'entries', (select jsonb_agg(to_jsonb(x)) from hub.entries x join hub.works w on w.row_id = x.work where x.user_id = uid and w.kind = 'book'),
        'reads', (select jsonb_agg(to_jsonb(x)) from hub.reads x join hub.entries e on e.row_id = x.entry join hub.works w on w.row_id = e.work where x.user_id = uid and w.kind = 'book'),
        'copies', (select jsonb_agg(to_jsonb(x)) from hub.copies x join hub.entries e on e.row_id = x.entry join hub.works w on w.row_id = e.work where x.user_id = uid and w.kind = 'book'),
        'log', (select jsonb_agg(to_jsonb(x)) from hub.log x where x.user_id = uid and x.unit = 'pages'),
        'list_items', (select jsonb_agg(to_jsonb(x)) from hub.list_items x where x.user_id = uid),
        'contents', (select jsonb_agg(to_jsonb(x)) from hub.contents x where x.user_id = uid),
        'series', (select jsonb_agg(to_jsonb(x)) from hub.series x where x.user_id = uid),
        'legacy_books', (select jsonb_agg(to_jsonb(x)) from hub.legacy_books x where x.user_id = uid));
    end if;

    -- 1. Our Library's books, each with the hub title it went to. Deleted from the hub: left out.
    create temp table c_gone on commit drop as
    select distinct (x ->> 'legacy_id')::int as id, d.title from hub.deleted d, jsonb_array_elements(coalesce(d.kept -> 'legacy_books', '[]')) x where d.user_id = uid;

    create temp table c_rows on commit drop as
    select b.*, hub.mig_eff(b.status, b.start_date, b.finish_date) as eff, coalesce((to_jsonb(b) ->> 'hidden')::boolean, false) as hid,
           case when hub.title_key(b.title) = '' then 'id:' || b.id else hub.work_key(b.title, b.author) end as gkey,
           exists (select 1 from books.reading_log l where l.user_id = uid and l.book_id = b.id and l.pages > 0 and coalesce(l.source, '') <> 'deleted') as has_log,
           lb.work, lb.read, lb.legacy_id is null as added_since, b.updated_at > base as touched, true as live, null::text as rs
    from books.books b left join hub.legacy_books lb on lb.user_id = uid and lb.legacy_id = b.id
    where b.user_id = uid and not exists (select 1 from c_gone g where g.id = b.id);

    -- A book added since joins the title it matches: first by Our Library's own rows, then by the hub's titles.
    update c_rows r set work = k.work from (select gkey, min(work) as work from c_rows where work is not null group by gkey) k where r.work is null and k.gkey = r.gkey;
    update c_rows r set work = k.work from (
      select hub.work_key(w.title, w.creators) as gkey, (array_agg(w.row_id order by e.row_id is null, w.row_id))[1] as work
      from hub.works w left join hub.entries e on e.work = w.row_id where w.user_id = uid and w.kind = 'book' and hub.title_key(w.title) <> '' group by 1) k
    where r.work is null and k.gkey = r.gkey;

    -- Hub titles as they stand before anything changes: edited here since the migration, or not.
    create temp table c_works on commit drop as
    select w.row_id as work, w.updated_at <= base as w_same, coalesce(e.updated_at <= base, true) as e_same, false as is_new
    from hub.works w left join hub.entries e on e.work = w.row_id where w.user_id = uid and w.kind = 'book';

    select coalesce(max(id), 0) into nxt from hub.works where user_id = uid;
    create temp table c_new on commit drop as
    select gkey, nxt + (row_number() over (order by min(id)))::int as id, min(id) as legacy_id, (array_agg(coalesce(nullif(btrim(title), ''), '(no title)') order by id desc))[1] as title from c_rows where work is null group by gkey;
    insert into hub.works (user_id, id, kind, title, legacy_id) select uid, id, 'book', title, legacy_id from c_new order by id;
    update c_rows r set work = w.row_id from c_new c join hub.works w on w.user_id = uid and w.id = c.id where r.work is null and r.gkey = c.gkey;
    insert into c_works select w.row_id, true, true, true from c_new c join hub.works w on w.user_id = uid and w.id = c.id;

    update c_rows r set live = r.eff <> 'Removed' or g.all_removed from (select work, bool_and(eff = 'Removed') as all_removed from c_rows group by work) g where g.work = r.work;
    update c_rows set rs = case when live and eff in ('Reading', 'Paused', 'Finished', 'DNF') then eff
      when has_log or (eff = 'Removed' and live and (start_date is not null or finish_date is not null)) then case when finish_date is not null then 'Finished' else 'Paused' end end;

    -- 2. Pages tried out in the hub, on books Our Library has.
    create temp table c_tried on commit drop as
    select l.row_id, l.amount, e.work from hub.log l join hub.reads r on r.row_id = l.read join hub.entries e on e.row_id = r.entry
    where l.user_id = uid and l.unit = 'pages' and l.legacy_book_id is null and exists (select 1 from c_rows c where c.work = e.work);

    -- 3. The titles to bring into line: see the top of this file.
    create temp table c_set on commit drop as
    select r.work from c_rows r left join hub.entries e on e.work = r.work group by r.work
    having bool_or(r.touched or r.added_since or r.eff = 'Reading') or bool_or(coalesce(e.status, '') = 'Reading') or bool_or(e.row_id is null) or bool_or(exists (select 1 from c_tried t where t.work = r.work));

    -- What the report says about them, before they change.
    create temp table c_before on commit drop as
    select e.work, w.title, e.status, e.rating, e.tier, not c.e_same or exists (select 1 from hub.reads r where r.entry = e.row_id and r.updated_at > base) as hub_changed
    from hub.entries e join hub.works w on w.row_id = e.work join c_works c on c.work = e.work;

    -- 4. Details.
    update hub.works w set
      title = case when c.w_same then coalesce(d.title, w.title) else w.title end,
      creators = case when c.w_same then coalesce(d.author, w.creators) else coalesce(w.creators, d.author) end,
      year = case when c.w_same then coalesce(d.year, w.year) else coalesce(w.year, d.year) end,
      type = case when c.w_same then coalesce(d.type, w.type) else coalesce(w.type, d.type) end,
      form = case when c.w_same then coalesce(d.form, w.form) else coalesce(w.form, d.form) end,
      pages = case when c.w_same then coalesce(d.pages, w.pages) else coalesce(w.pages, d.pages) end,
      series = case when c.w_same then coalesce(d.series, w.series) else coalesce(w.series, d.series) end,
      series_num = case when c.w_same then coalesce(d.series_num, w.series_num) else coalesce(w.series_num, d.series_num) end,
      publisher = case when c.w_same then coalesce(d.publisher, w.publisher) else coalesce(w.publisher, d.publisher) end,
      genre = case when c.w_same then coalesce(d.genre, w.genre) else coalesce(w.genre, d.genre) end,
      synopsis = case when c.w_same then coalesce(d.synopsis, w.synopsis) else coalesce(w.synopsis, d.synopsis) end,
      cover = case when c.w_same then coalesce(d.cover, w.cover) else coalesce(w.cover, d.cover) end,
      isbn = case when c.w_same then coalesce(d.isbn, w.isbn) else coalesce(w.isbn, d.isbn) end,
      award = w.award or d.award
    from (
      select r.work,
        (array_agg(btrim(r.title) order by not r.live, r.id desc) filter (where btrim(r.title) <> ''))[1] as title,
        (array_agg(btrim(r.author) order by not r.live, r.id desc) filter (where btrim(r.author) <> ''))[1] as author,
        (array_agg(r.year order by not r.live, r.id desc) filter (where r.year is not null))[1] as year,
        coalesce(hub.mig_kind((array_agg(r.format order by not r.live, r.id desc) filter (where btrim(r.format) <> ''))[1]),
                 hub.mig_kind((array_agg(r.type order by not r.live, r.id desc) filter (where btrim(r.type) <> ''))[1]), 'Book') as type,
        (array_agg(btrim(r.type) order by not r.live, r.id desc) filter (where btrim(r.type) <> ''))[1] as form,
        (array_agg(r.pages order by not r.live, r.id desc) filter (where r.pages is not null))[1] as pages,
        (array_agg(btrim(r.series) order by not r.live, r.id desc) filter (where btrim(r.series) <> ''))[1] as series,
        (array_agg(r.series_num order by not r.live, r.id desc) filter (where r.series_num is not null))[1] as series_num,
        (array_agg(btrim(r.publisher) order by not r.live, r.id desc) filter (where btrim(r.publisher) <> ''))[1] as publisher,
        (array_agg(btrim(r.genre) order by not r.live, r.id desc) filter (where btrim(r.genre) <> ''))[1] as genre,
        (array_agg(r.synopsis order by not r.live, r.id desc) filter (where btrim(r.synopsis) <> ''))[1] as synopsis,
        (array_agg(btrim(r.cover) order by not r.live, r.id desc) filter (where btrim(r.cover) <> ''))[1] as cover,
        (array_agg(btrim(r.isbn) order by not r.live, r.id desc) filter (where btrim(r.isbn) <> ''))[1] as isbn,
        bool_or(hub.mig_award(r.awards)) as award
      from c_rows r group by r.work having bool_or(r.touched or r.added_since)
    ) d join c_works c on c.work = d.work
    where w.row_id = d.work;

    -- 5. Entries.
    insert into hub.entries (user_id, work, status) select uid, s.work, 'To read' from c_set s where not exists (select 1 from hub.entries e where e.work = s.work);
    update hub.entries e set status = s.status, stage = null,
      tier = case when s.status = 'To read' then s.tier end, tier_order = case when s.status = 'To read' then s.tier_order end,
      rating = coalesce(s.rating, e.rating), favourite = case when s.touched then s.favourite else e.favourite or s.favourite end, hidden = s.hidden,
      why = case when c.e_same then coalesce(s.why, e.why) else coalesce(e.why, s.why) end,
      notes = case when s.notes is null or not s.touched then e.notes when c.e_same or e.notes is null then s.notes when position(s.notes in e.notes) > 0 then e.notes else e.notes || E'\n\n' || s.notes end,
      added = coalesce(least(e.added, s.added), e.added, s.added)
    from (
      select r.work, bool_or(r.touched or r.added_since) as touched,
        case when bool_and(r.eff = 'Removed') then 'Removed' when bool_or(r.eff = 'Reading') filter (where r.live) then 'Reading' when bool_or(r.eff = 'Paused') filter (where r.live) then 'Paused'
             when bool_or(r.eff in ('To read', 'Unknown')) filter (where r.live) then 'To read' when bool_or(r.eff = 'Finished') filter (where r.live) then 'Finished'
             when bool_or(r.eff = 'DNF') filter (where r.live) then 'DNF' else 'To read' end as status,
        hub.mig_tier((array_agg(r.tier order by r.id desc) filter (where r.live and r.eff = 'To read' and hub.mig_tier(r.tier) is not null))[1]) as tier,
        (array_agg(r.up_next_order order by r.id desc) filter (where r.live and r.eff = 'To read' and hub.mig_tier(r.tier) is not null))[1] as tier_order,
        coalesce((array_agg(r.rating order by r.finish_date desc nulls last, r.id desc) filter (where r.live and r.eff = 'Finished' and r.rating > 0))[1],
                 (array_agg(r.rating order by r.id desc) filter (where r.live and r.rating > 0))[1]) as rating,
        coalesce(bool_or(r.favourite) filter (where r.live), false) as favourite,
        (array_agg(btrim(r.why) order by not r.live, r.id desc) filter (where btrim(r.why) <> ''))[1] as why,
        string_agg(distinct btrim(r.notes), E'\n\n') filter (where btrim(r.notes) <> '') as notes, bool_or(r.hid) as hidden, min(r.added) as added
      from c_rows r join c_set t on t.work = r.work group by r.work
    ) s join c_works c on c.work = s.work
    where e.work = s.work;

    -- 6. Reads. The log goes first: it all comes back in step 7. Pages logged here on a book Our Library doesn't have stay.
    delete from hub.log l where l.user_id = uid and l.unit = 'pages' and (l.legacy_book_id is not null or (l.read is null and l.title is not null) or l.row_id in (select row_id from c_tried));

    update hub.reads h set status = r.rs, started = coalesce(r.start_date, h.started), finished = r.finish_date, rating = coalesce(r.rating, h.rating), current = r.current_page
    from c_rows r join c_set s on s.work = r.work where h.row_id = r.read and r.rs is not null;

    -- A time through started here and there is the same one.
    update hub.reads h set legacy_id = a.id, status = a.rs, started = coalesce(a.start_date, h.started), finished = a.finish_date, rating = coalesce(a.rating, h.rating), current = a.current_page
    from (select h2.row_id, r.id, r.rs, r.start_date, r.finish_date, r.rating, r.current_page
          from (select x.*, row_number() over (partition by x.work order by x.id desc) as k from c_rows x join c_set s on s.work = x.work where x.read is null and x.rs is not null) r
          join (select y.row_id, y.finished, e.work, row_number() over (partition by e.work order by y.row_id desc) as k from hub.reads y join hub.entries e on e.row_id = y.entry
                where y.user_id = uid and y.legacy_id is null and (y.status in ('Reading', 'Paused') or exists (select 1 from c_rows q where q.work = e.work and q.read is null and q.finish_date = y.finished))) h2
            on h2.work = r.work and h2.k = r.k) a
    where h.row_id = a.row_id;
    insert into hub.reads (user_id, entry, status, started, finished, rating, current, legacy_id)
    select uid, e.row_id, r.rs, r.start_date, r.finish_date, r.rating, r.current_page, r.id
    from c_rows r join c_set s on s.work = r.work join hub.entries e on e.work = r.work
    where r.rs is not null and r.read is null and not exists (select 1 from hub.reads h where h.user_id = uid and h.legacy_id = r.id) order by r.id;

    delete from hub.reads h using c_rows r, c_set s where s.work = r.work and h.row_id = r.read and r.rs is null;                       -- put back unstarted in Our Library
    delete from hub.reads h using hub.entries e, c_set s where e.row_id = h.entry and s.work = e.work and h.legacy_id is null and h.status in ('Reading', 'Paused');   -- tried out here

    insert into hub.legacy_books (user_id, legacy_id, work) select uid, r.id, r.work from c_rows r where r.added_since;
    update hub.legacy_books lb set read = h.row_id from hub.reads h where lb.user_id = uid and h.user_id = uid and h.legacy_id = lb.legacy_id and lb.read is distinct from h.row_id;

    -- 7. The reading log, whole, in order.
    insert into hub.log (user_id, date, read, amount, unit, reached, minutes, logged_at, source, title, legacy_book_id)
    select uid, l.date, lb.read, l.pages, 'pages', l.page_reached, l.minutes, case when l.logged_at ~ '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$' then l.logged_at::timestamp end,
           l.source, case when lb.read is null then coalesce(l.title, 'Unknown book') end, l.book_id
    from books.reading_log l left join hub.legacy_books lb on lb.user_id = uid and lb.legacy_id = l.book_id
    where l.user_id = uid and not exists (select 1 from c_gone g where g.id = l.book_id) order by l.row_id;

    -- 8. Copies and loans, tags: for books changed in Our Library since.
    create temp table c_hot on commit drop as select work from c_rows group by work having bool_or(touched or added_since);
    insert into hub.copies (user_id, entry, format)
    select uid, e.row_id, f.fmt from (select r.work, (array_agg(btrim(x) order by r.id desc))[1] as fmt from c_rows r join c_hot h on h.work = r.work, regexp_split_to_table(coalesce(r.copies, ''), '\s*[|,;]\s*') x
                                      where r.live and btrim(x) <> '' group by r.work, lower(btrim(x))) f
    join hub.entries e on e.work = f.work where not exists (select 1 from hub.copies c where c.entry = e.row_id and lower(c.format) = lower(f.fmt) and not c.wanted);
    create temp table c_loan on commit drop as
    select e.row_id as entry, l.lent, l.lent_to, l.lent_on from hub.entries e join c_hot h on h.work = e.work
    left join lateral (select true as lent, nullif(btrim(r.loanee), '') as lent_to, case when btrim(r.loaned) ~ '^\d{4}-\d{2}-\d{2}' then left(btrim(r.loaned), 10)::date end as lent_on
      from c_rows r where r.work = e.work and r.live and (btrim(r.loanee) <> '' or lower(btrim(coalesce(r.loaned, ''))) not in ('', 'no', 'false', 'n')) order by r.id desc limit 1) l on true;
    insert into hub.copies (user_id, entry, format) select uid, l.entry, 'Physical' from c_loan l where l.lent and not exists (select 1 from hub.copies c where c.entry = l.entry and not c.wanted);
    update hub.copies c set lent = false, lent_to = null, lent_on = null from c_loan l where c.entry = l.entry and c.lent and c.updated_at <= base;
    update hub.copies c set lent = true, lent_to = l.lent_to, lent_on = l.lent_on from c_loan l
    where l.lent and not exists (select 1 from hub.copies x where x.entry = l.entry and x.lent)
      and c.row_id = (select x.row_id from hub.copies x where x.entry = l.entry and not x.wanted order by lower(x.format) = 'physical' desc, x.row_id limit 1);

    insert into hub.tags (user_id, name)
    select uid, (array_agg(btrim(t) order by r.id))[1] from c_rows r, unnest(array[r.theme1, r.theme2, r.theme3]) t
    where (r.touched or r.added_since) and r.live and btrim(t) <> '' and not exists (select 1 from hub.tags g where g.user_id = uid and lower(g.name) = lower(btrim(t))) group by lower(btrim(t));
    insert into hub.work_tags (user_id, work, tag)
    select distinct uid, r.work, g.row_id from c_rows r, unnest(array[r.theme1, r.theme2, r.theme3]) t, hub.tags g
    where (r.touched or r.added_since) and r.live and btrim(t) <> '' and g.user_id = uid and lower(g.name) = lower(btrim(t)) on conflict do nothing;

    -- 9. The wishlist: new ones, changed ones, and the ones dropped (a bought one is a book by now, dealt with above).
    create temp table c_wish on commit drop as
    select w.*, case when hub.title_key(w.title) = '' then 'wl:' || w.id else hub.work_key(w.title, w.author) end as gkey, null::bigint as work from books.wishlist w
    where w.user_id = uid and not exists (select 1 from c_rows r where r.id = w.book_id) and not exists (select 1 from c_gone g where g.id = w.book_id);
    delete from c_wish w using c_rows r where r.gkey = w.gkey;
    update c_wish w set work = k.work from (select hub.work_key(x.title, x.creators) as gkey, (array_agg(x.row_id order by e.row_id is null, x.row_id))[1] as work from hub.works x left join hub.entries e on e.work = x.row_id
      where x.user_id = uid and x.kind = 'book' and hub.title_key(x.title) <> '' group by 1) k where k.gkey = w.gkey;
    update c_wish w set work = e.work from hub.entries e where w.work is null and e.user_id = uid and position('Wishlist ' || w.id in coalesce(e.notes, '')) > 0;      -- renamed since
    delete from c_wish w where w.work is null and exists (select 1 from hub.deleted d, jsonb_array_elements(d.kept -> 'works') x where d.user_id = uid and d.kind = 'book' and hub.work_key(x ->> 'title', x ->> 'creators') = w.gkey);
    select coalesce(max(id), 0) into nxt from hub.works where user_id = uid;
    create temp table c_want on commit drop as
    select gkey, nxt + (row_number() over (order by min(id)))::int as id from c_wish where work is null group by gkey;
    insert into hub.works (user_id, id, kind, title, creators, type, form, series, series_num, publisher)
    select uid, c.id, 'book', coalesce((array_agg(btrim(w.title) order by w.id) filter (where btrim(w.title) <> ''))[1], '(no title)'), (array_agg(btrim(w.author) order by w.id) filter (where btrim(w.author) <> ''))[1],
      coalesce(hub.mig_kind((array_agg(w.format order by w.id) filter (where btrim(w.format) <> ''))[1]), hub.mig_kind((array_agg(w.type order by w.id) filter (where btrim(w.type) <> ''))[1]), 'Book'),
      (array_agg(btrim(w.type) order by w.id) filter (where btrim(w.type) <> ''))[1], (array_agg(btrim(w.series) order by w.id) filter (where btrim(w.series) <> ''))[1],
      (array_agg(btrim(w.number)::numeric order by w.id) filter (where btrim(w.number) ~ '^\d+(\.\d+)?$'))[1], (array_agg(btrim(w.publisher) order by w.id) filter (where btrim(w.publisher) <> ''))[1]
    from c_want c join c_wish w using (gkey) group by c.id;
    update c_wish w set work = x.row_id from c_want c join hub.works x on x.user_id = uid and x.id = c.id where w.work is null and w.gkey = c.gkey;
    create temp table c_wants on commit drop as
    select w.work, bool_or(w.updated_at > base) as touched, min(w.added) as added,
      (array_agg(case when w.stage in ('Inbox', 'Download', 'Buy', 'Borrow') then w.stage when w.stage = 'To download' then 'Download' when w.stage = 'To buy' then 'Buy' when w.stage = 'To borrow' then 'Borrow'
        when w.stage in ('Waiting', 'Got it') then case w.want_as when 'Kobo' then 'Download' when 'PDF' then 'Download' when 'Physical' then 'Buy' when 'Library' then 'Borrow' else 'Inbox' end else 'Inbox' end order by w.id))[1] as stage,
      string_agg(concat_ws(E'\n', nullif(btrim(w.notes), ''),
        'Availability: ' || case when w.stage = 'Waiting' then 'Coming soon' when w.checked = 'Unavailable' then 'Not available' else nullif(btrim(w.checked), '') end || coalesce(' (checked ' || w.checked_on || ')', ''),
        'Release: ' || nullif(btrim(w.release), ''), 'Get it as: ' || nullif(btrim(w.want_as), ''), 'Price: ' || nullif(btrim(w.price), ''), 'Link: ' || nullif(btrim(w.link), ''), 'Seen in: ' || nullif(btrim(w.seen_in), ''),
        'Interest: ' || nullif(btrim(w.interest), ''), 'Waiting: ' || nullif(btrim(w.waiting), ''), case when w.gift then 'Gift idea' end, 'Wishlist ' || w.id), E'\n\n' order by w.id) as notes
    from c_wish w group by w.work;
    update hub.entries e set stage = t.stage, notes = t.notes from c_wants t join c_works c on c.work = t.work where e.work = t.work and t.touched and c.e_same and e.status = 'Want';
    insert into hub.entries (user_id, work, status, stage, added, notes) select uid, t.work, 'Want', t.stage, t.added, t.notes from c_wants t where not exists (select 1 from hub.entries e where e.work = t.work);
    create temp table c_drop on commit drop as
    select e.row_id, e.work from hub.entries e join c_works c on c.work = e.work
    where e.user_id = uid and e.status = 'Want' and c.e_same and not c.is_new and e.notes ~ 'Wishlist WL\d+' and not exists (select 1 from c_wish w where w.work = e.work);
    update hub.entries e set status = 'Removed', stage = null from c_drop d where d.row_id = e.row_id;

    -- 10. Everything kept beside the books.
    insert into hub.rating_details (user_id, read, work, title, date, category, gut, criteria, standout, fatal_flaw, suggested, final)
    select uid, lb.read, lb.work, case when lb.work is null then t.title end, t.date, t.category, t.gut, t.criteria, t.standout, t.fatal_flaw, t.suggested, t.final
    from books.ratings t left join hub.legacy_books lb on lb.user_id = uid and lb.legacy_id = t.book_id
    where t.user_id = uid and t.updated_at > base and not exists (select 1 from c_gone g where g.id = t.book_id)
      and not exists (select 1 from hub.rating_details d where d.user_id = uid and d.work is not distinct from lb.work and d.date is not distinct from t.date and d.final is not distinct from t.final and d.gut is not distinct from t.gut) order by t.row_id;

    insert into hub.quotes (user_id, work, quote, from_title, character, author, page, added)
    select uid, coalesce(lb.work, (select min(r.work) from c_rows r where hub.title_key(q.from_title) <> '' and r.gkey = hub.work_key(q.from_title, q.author))), q.quote, q.from_title, q.character, q.author, q.page, q.added
    from books.quotes q left join hub.legacy_books lb on lb.user_id = uid and lb.legacy_id = q.book_id
    where q.user_id = uid and q.updated_at > base and not exists (select 1 from hub.quotes h where h.user_id = uid and h.quote is not distinct from q.quote) order by q.row_id;

    create temp table c_contents on commit drop as
    select lb.work, c.story, c.start_page, c.saved_at, c.row_id from books.contents c join hub.legacy_books lb on lb.user_id = uid and lb.legacy_id = c.book_id
    join (select distinct on (l2.work) l2.work, c2.book_id, c2.saved_at from books.contents c2 join hub.legacy_books l2 on l2.user_id = uid and l2.legacy_id = c2.book_id where c2.user_id = uid order by l2.work, c2.saved_at desc nulls last, c2.book_id desc) b
      on b.work = lb.work and b.book_id = c.book_id and b.saved_at is not distinct from c.saved_at
    where c.user_id = uid and exists (select 1 from books.contents c3 join hub.legacy_books l3 on l3.user_id = uid and l3.legacy_id = c3.book_id where c3.user_id = uid and l3.work = lb.work and c3.updated_at > base);
    delete from hub.contents h where h.user_id = uid and h.work in (select work from c_contents);
    insert into hub.contents (user_id, work, story, start_page, saved_at) select uid, work, story, start_page, saved_at from c_contents order by row_id;

    insert into hub.series (user_id, series, author, publisher, kind, status, released, sold_as, link, notes)
    select uid, s.series, s.author, s.publisher, s.kind, s.status, s.released, s.sold_as, s.link, s.notes from books.series_tracker s where s.user_id = uid and s.updated_at > base
    on conflict (user_id, series) do update set author = excluded.author, publisher = excluded.publisher, kind = excluded.kind, status = excluded.status, released = excluded.released, sold_as = excluded.sold_as, link = excluded.link, notes = excluded.notes;

    -- Reading lists, afresh: by Our Library's book id where it has one, so two books of the same name don't mix.
    create temp table c_list on commit drop as
    select l.*, coalesce(nullif(btrim(l.list), ''), '(no list)') as list_name, case when hub.title_key(l.title) = '' then 'rl:' || l.id else hub.work_key(l.title, l.author) end as gkey, lb.work
    from books.reading_lists l left join hub.legacy_books lb on lb.user_id = uid and lb.legacy_id = l.book_id where l.user_id = uid and not exists (select 1 from c_gone g where g.id = l.book_id);
    update c_list l set work = i.work from hub.list_items i join hub.works w on w.row_id = i.work where l.work is null and i.user_id = uid and i.legacy_id = l.id and l.updated_at <= base;
    update c_list l set work = k.work from (select hub.work_key(x.title, x.creators) as gkey, (array_agg(x.row_id order by e.row_id is null, x.row_id))[1] as work from hub.works x left join hub.entries e on e.work = x.row_id
      where x.user_id = uid and x.kind = 'book' and hub.title_key(x.title) <> '' group by 1) k where l.work is null and k.gkey = l.gkey;
    delete from c_list l where l.work is null and exists (select 1 from hub.deleted d, jsonb_array_elements(d.kept -> 'works') x where d.user_id = uid and d.kind = 'book' and hub.work_key(x ->> 'title', x ->> 'creators') = l.gkey);
    select coalesce(max(id), 0) into nxt from hub.works where user_id = uid;
    create temp table c_listed on commit drop as select gkey, nxt + (row_number() over (order by min(id)))::int as id, (array_agg(coalesce(nullif(btrim(title), ''), '(no title)') order by id))[1] as title, (array_agg(nullif(btrim(author), '') order by id))[1] as author from c_list where work is null group by gkey;
    insert into hub.works (user_id, id, kind, title, creators, type) select uid, id, 'book', title, author, 'Book' from c_listed order by id;
    update c_list l set work = w.row_id from c_listed c join hub.works w on w.user_id = uid and w.id = c.id where l.work is null and l.gkey = c.gkey;
    create temp table c_was on commit drop as select distinct work from hub.list_items where user_id = uid and legacy_id is not null;
    delete from hub.list_items where user_id = uid and legacy_id is not null;
    insert into hub.lists (user_id, name) select distinct uid, list_name from c_list on conflict do nothing;
    insert into hub.list_items (user_id, list, work, sort_order, status, notes, legacy_id)
    select uid, h.row_id, l.work, l.sort_order, l.status, l.notes, l.id from c_list l join hub.lists h on h.user_id = uid and h.name = l.list_name order by l.row_id;

    -- A name-only title that was here just for a list, now that the list points at the real book.
    delete from hub.works w using c_was c where w.row_id = c.work and not exists (select 1 from hub.entries e where e.work = w.row_id) and not exists (select 1 from hub.list_items i where i.work = w.row_id)
      and not exists (select 1 from hub.quotes q where q.work = w.row_id) and not exists (select 1 from hub.legacy_books b where b.work = w.row_id);

    -- The streak's settings. The yearly goal has no year in Our Library: one changed since the migration is taken as 2027's.
    insert into hub.settings (user_id, key, value, note) select uid, s.key, s.value, s.note from books.settings s where s.user_id = uid and s.key in ('streakStartDate', 'streakMinPages') and s.updated_at > base
    on conflict (user_id, key) do update set value = excluded.value;
    insert into hub.goals (user_id, kind, year, target, unit) select uid, 'book', 2027, s.value::numeric, 'books' from books.settings s
    where s.user_id = uid and s.key = 'yearBookGoal' and s.updated_at > base and s.value ~ '^[1-9]\d{0,3}$' on conflict do nothing;

    -- 11. The Brain reads the hub's log from now on. Anyone who isn't the owner still gets their own rows from Our Library.
    execute $v$create or replace view shared.activity with (security_invoker = true) as
      select l.date as date, 'books'::text as app, w.id::text as item_id, coalesce(w.title, l.title) as title, l.amount as amount, 'pages'::text as unit, l.logged_at as logged_at, l.source as source, null::text as note
      from hub.log l left join hub.reads r on r.row_id = l.read left join hub.entries e on e.row_id = r.entry left join hub.works w on w.row_id = e.work
      where l.unit = 'pages' and l.amount > 0 and coalesce(l.source, '') <> 'deleted'
      union all
      select l.date, 'books', l.book_id::text, coalesce(nullif(l.title, ''), b.title), l.pages, 'pages', nullif(l.logged_at, '')::timestamp, l.source, null
      from books.reading_log l left join books.books b on b.user_id = l.user_id and b.id = l.book_id
      where l.pages > 0 and coalesce(l.source, '') <> 'deleted' and not (select shared.is_owner())$v$;
    insert into hub.settings (user_id, key, value, note) values (uid, 'switched', today::text, 'The day reading moved from Our Library to the hub');

    -- 12. The report. The first rows must match.
    select coalesce(sum(l.pages), 0) into n from books.reading_log l where l.user_id = uid and coalesce(l.source, '') <> 'deleted' and not exists (select 1 from c_gone g where g.id = l.book_id);
    select coalesce(sum(l.amount), 0) into m from hub.log l where l.user_id = uid and l.unit = 'pages' and coalesce(l.source, '') <> 'deleted' and (l.legacy_book_id is not null or l.read is null);
    report := report || jsonb_build_object('a', case when n = m then '✓ ' else '⚠ ' end || 'Pages logged, all time', 'b', 'Our Library ' || n::text || ', hub ' || m::text, 'c', 'Last logged: ' || coalesce((select max(date)::text from hub.log where user_id = uid and unit = 'pages'), '-'));
    select count(distinct r.work) into n from c_rows r where r.live and r.eff = 'Reading';
    select count(*), string_agg(w.title || coalesce(' (page ' || (select max(h.current) from hub.reads h where h.entry = e.row_id and h.status = 'Reading') || ')', ''), ', ' order by w.title) into m, names from hub.entries e join hub.works w on w.row_id = e.work where e.user_id = uid and w.kind = 'book' and e.status = 'Reading' and exists (select 1 from c_rows r where r.work = e.work);
    report := report || jsonb_build_object('a', case when n = m then '✓ ' else '⚠ ' end || 'Reading now', 'b', 'Our Library ' || n::text || ', hub ' || m::text, 'c', names);
    select count(*) into n from c_rows r where r.rs = 'Finished' and extract(year from r.finish_date) = extract(year from today);
    select count(*) into m from hub.reads h where h.user_id = uid and h.legacy_id is not null and h.status = 'Finished' and extract(year from h.finished) = extract(year from today);
    report := report || jsonb_build_object('a', case when n = m then '✓ ' else '⚠ ' end || 'Finished this year', 'b', 'Our Library ' || n::text || ', hub ' || m::text, 'c', 'Differs if you changed a finish date in the hub');
    report := report || (select jsonb_build_object('a', 'Books new to the hub', 'b', count(*)::text, 'c', string_agg(title, ', ' order by title)) from c_new);
    report := report || (select jsonb_build_object('a', 'Status changes', 'b', count(*)::text, 'c', string_agg(b.title || ': ' || b.status || ' to ' || e.status, ', ' order by b.title)) from c_before b join hub.entries e on e.work = b.work where e.status <> b.status);
    report := report || (select jsonb_build_object('a', 'Ratings changed or added', 'b', count(*)::text, 'c', string_agg(b.title || ': ' || coalesce(b.rating::text, 'none') || ' to ' || e.rating, ', ' order by b.title)) from c_before b join hub.entries e on e.work = b.work where e.rating is distinct from b.rating);
    report := report || (select jsonb_build_object('a', 'Changed in both apps: Our Library''s kept', 'b', count(*)::text, 'c', string_agg(b.title, ', ' order by b.title)) from c_before b join hub.entries e on e.work = b.work join c_set s on s.work = b.work where b.hub_changed and (e.status <> b.status or e.rating is distinct from b.rating or e.tier is distinct from b.tier));
    report := report || (select jsonb_build_object('a', 'Pages tried out in the hub: cleared', 'b', coalesce(sum(t.amount), 0)::text, 'c', string_agg(distinct w.title, ', ')) from c_tried t join hub.works w on w.row_id = t.work);
    report := report || (select jsonb_build_object('a', 'On the wishlist: new', 'b', count(*)::text, 'c', string_agg(w.title, ', ' order by w.title)) from c_want c join hub.works w on w.user_id = uid and w.id = c.id);
    report := report || (select jsonb_build_object('a', 'On the wishlist: dropped', 'b', count(*)::text, 'c', string_agg(w.title, ', ' order by w.title)) from c_drop d join hub.works w on w.row_id = d.work);
    report := report || (select jsonb_build_object('a', 'Deleted in the hub, used in Our Library since', 'b', count(*)::text, 'c', string_agg(b.title, ', ' order by b.title)) from books.books b join c_gone g on g.id = b.id where b.user_id = uid and b.updated_at > base);
    report := report || (select jsonb_build_object('a', 'Gone from Our Library, still in the hub', 'b', count(*)::text, 'c', string_agg(w.title, ', ' order by w.title)) from hub.legacy_books lb join hub.works w on w.row_id = lb.work where lb.user_id = uid and not exists (select 1 from books.books b where b.user_id = uid and b.id = lb.legacy_id));
    report := report || (select jsonb_build_object('a', 'Book goal for 2027', 'b', coalesce(max(g.target)::text, 'not set'), 'c', 'Change it on the Goals page') from hub.goals g where g.user_id = uid and g.kind = 'book' and g.year = 2027);
    if not apply then raise exception 'preview' using errcode = 'HB001'; end if;
  exception when sqlstate 'HB001' then null;
  end;
  return query select case when apply then 'SWITCHED' else 'PREVIEW: nothing has changed' end, case when apply then 'Done' else '' end,
      case when report::text like '%⚠%' then 'Something doesn''t match (⚠ below). ' || case when apply then 'Send this to Claude.' else 'Don''t switch yet: send this to Claude.' end when apply then 'Log your reading in the hub from now on.' else 'If it looks right, run: select * from hub.catch_up(true);' end
    union all select x.value ->> 'a', x.value ->> 'b', left(coalesce(x.value ->> 'c', ''), 1500) from jsonb_array_elements(report) x;
end $$;
revoke execute on function hub.catch_up(boolean) from public, anon, authenticated;

-- The preview.
select * from hub.catch_up();
