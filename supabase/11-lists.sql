-- 11-lists.sql: the yearly Shortlist and Lists, and the day a copy was bought. Paste into the Supabase SQL Editor and Run. Safe to re-run.
-- First update the lookup function (docs/SETUP-LISTS.md, part 1), so albums can get their blurb. It deletes no titles, ratings, dates or notes.
--
--   * A list is a name and its lines. A line is a title in the hub (by its id, never by name) or typed text.
--     Switches: "ticks" (tick off), "ranked", and "year" (the year's Shortlist: one a year, across every section).
--   * A Shortlist title is ticked by its own finish date, so nothing is stored for it. done_on is only for lines ticked by hand.
--   * The 2027 Shortlist is made here once, from every title with "2027 Must" in its notes. The notes stay as they are.
--     After that the app looks after it: running this again adds nothing.
--   * Book copies saved as PDF become Download, as the app already shows them.

alter table hub.lists add column if not exists kind   text;                            -- the section it's shown in; blank for a Shortlist
alter table hub.lists add column if not exists year   integer;                         -- a Shortlist's year
alter table hub.lists add column if not exists ranked boolean not null default false;
alter table hub.lists add column if not exists ticks  boolean not null default false;
alter table hub.lists drop constraint if exists lists_kind_check;
alter table hub.lists add constraint lists_kind_check check (kind is null or kind in ('book', 'film', 'tv', 'album', 'game'));
create unique index if not exists lists_year_key on hub.lists (user_id, year) where year is not null;

alter table hub.list_items alter column work drop not null;
alter table hub.list_items add column if not exists title   text;                      -- a typed line
alter table hub.list_items add column if not exists kind    text;                      -- the section it was typed in
alter table hub.list_items add column if not exists done_on date;                      -- ticked by hand
alter table hub.list_items drop constraint if exists list_items_line_check;
alter table hub.list_items add constraint list_items_line_check check (work is not null or btrim(coalesce(title, '')) <> '');

alter table hub.copies add column if not exists bought date;

do $$
declare u uuid; l bigint;
begin
  -- The lists that came from Our Library are book lists, worked through.
  update hub.lists set kind = 'book', ticks = true where kind is null and year is null;
  -- Every line has a place of its own, so moving one always works.
  update hub.list_items i set sort_order = x.n
  from (select row_id, row_number() over (partition by list order by sort_order nulls last, row_id) n from hub.list_items) x
  where x.row_id = i.row_id and i.list in (select list from hub.list_items group by list having count(*) > count(distinct sort_order));

  update hub.copies c set format = 'Download' from hub.entries e join hub.works w on w.row_id = e.work
  where e.row_id = c.entry and w.kind = 'book' and lower(btrim(c.format)) = 'pdf';

  for u in select distinct e.user_id from hub.entries e where e.notes ~* '2027[\s-]*must|must[\s-]*2027' and e.status <> 'Removed'
           and not exists (select 1 from hub.lists x where x.user_id = e.user_id and x.year = 2027) loop
    insert into hub.lists (user_id, name, year, ticks) values (u, '2027 Shortlist', 2027, true)
      on conflict (user_id, name) do update set year = 2027, ticks = true, kind = null returning row_id into l;
    insert into hub.list_items (user_id, list, work, sort_order)
    select u, l, w.row_id, coalesce((select max(sort_order) from hub.list_items where list = l), 0) + row_number() over (order by array_position(array['book', 'film', 'tv', 'album', 'game'], w.kind), w.title, w.row_id)
    from hub.entries e join hub.works w on w.row_id = e.work
    where e.user_id = u and e.status <> 'Removed' and e.notes ~* '2027[\s-]*must|must[\s-]*2027' and not exists (select 1 from hub.list_items i where i.list = l and i.work = w.row_id);
  end loop;
end $$;

-- Albums without a blurb are looked at again, a few at a time, over the next hour or so.
delete from hub.checks c using hub.works w where w.row_id = c.work and w.kind = 'album' and w.synopsis is null and c.result = 'ok';

notify pgrst, 'reload schema';

-- Check: expect one row that says Ready, and what went on the Shortlist.
select case when (select count(*) from information_schema.columns where table_schema = 'hub' and (table_name, column_name) in (('lists', 'kind'), ('lists', 'year'), ('lists', 'ranked'), ('lists', 'ticks'), ('list_items', 'title'), ('list_items', 'kind'), ('list_items', 'done_on'), ('copies', 'bought'))) = 8
            then 'Ready' else 'Something is wrong: send this to Claude' end as "lists",
       (select count(*) from hub.list_items i join hub.lists l on l.row_id = i.list where l.year = 2027) as "on the 2027 Shortlist",
       (select string_agg(coalesce(w.title, i.title), ', ' order by i.sort_order) from hub.list_items i join hub.lists l on l.row_id = i.list left join hub.works w on w.row_id = i.work where l.year = 2027) as "what's on it",
       (select count(*) from hub.lists where year is null) as "other lists";
