-- Entertainment Hub: the loader for films, TV, games and music from the archive sheets.
-- Run after 02-migrate.sql has been run AND locked: SQL Editor > New query > paste all of this > Run.
-- It only makes the function. The data comes next, in parts made by tools/import/build_import.py
-- (they hold personal data, so they are never in this repo): for each part in order,
-- New query > paste the whole part > Run. Each part shows its check summary.
--
-- READ THIS FIRST
--   * It needs the Books migration locked (migrationLocked = true), so it can never run
--     before the books are in.
--   * Part 1 REPLACES the films, TV, games and music: the owner's works that are not books are
--     deleted (with their entries, reads, copies and credits), along with archive log entries
--     and people who are credited on nothing else and on no gig. Books are never touched.
--     The later parts add to it, and must come in order from the same set of files.
--   * When you start using the hub for real, lock this too:
--       insert into hub.settings (user_id, key, value)
--       select user_id, 'importLocked', 'true' from shared.owners
--       on conflict (user_id, key) do update set value = 'true';
--   * Each part runs as one transaction: if anything fails, that part changes nothing.
--   * Running part 1 again also undoes the film rating audit (05-audit.sql).
--
-- WHAT YOU SEE: a check summary for the part. "Archive" counts what the part holds, "Hub" what
-- it put in the hub; OK shows ✓ where the two must match and ⚠ where they don't.

create or replace function hub.import_archive(p jsonb)
returns table ("#" int, "What" text, "Archive" bigint, "Hub" bigint, "OK" text, "Why they can differ" text)
language plpgsql volatile set search_path = '' as $$
declare
  uid  uuid := hub.mig_owner();
  base int;
  it   jsonb;
  rd   jsonb;
  pp   jsonb;
  n    int;
  w    bigint;
  e    bigint;
  r    bigint;
  i    int := 0;
  k    text;
  s    text;
  pt   int;
  pts  int;
  run  text;
begin
  if p is null or p->>'version' is distinct from '1' or jsonb_typeof(p->'items') <> 'array'
     or coalesce(p->>'part', '') !~ '^[0-9]+$' or coalesce(p->>'parts', '') !~ '^[0-9]+$' or p->>'run' is null then
    raise exception 'This is not an archive data file from tools/import/build_import.py. Nothing was changed.';
  end if;
  pt := (p->>'part')::int; pts := (p->>'parts')::int; run := p->>'run';
  if not exists (select 1 from hub.settings where user_id = uid and key = 'migrationLocked' and lower(value) = 'true') then
    raise exception 'Run and lock the Books migration (02-migrate.sql, then migrationLocked = true) first. Nothing was changed.';
  end if;
  if exists (select 1 from hub.settings where user_id = uid and key = 'importLocked' and lower(value) = 'true') then
    raise exception 'The import is locked (setting importLocked = true), so nothing was replaced. Nothing was changed.';
  end if;

  -- 1. Part 1 clears the last import (books stay); later parts follow on from the part before.
  if pt > 1 and not exists (select 1 from hub.settings where user_id = uid and key = 'importRun'
                            and value = run || ':' || (pt - 1)) then
    raise exception 'Run part % of % first (from the same set of files). Nothing was changed.', pt - 1, pts;
  end if;
  if pt = 1 then
  delete from hub.log      where user_id = uid and source = 'archive';
  delete from hub.works    where user_id = uid and kind <> 'book';   -- entries, reads, copies, credits ... go with them
  delete from hub.people   where user_id = uid
                             and not exists (select 1 from hub.credits c where c.person = people.row_id)
                             and not exists (select 1 from hub.gig_acts g where g.person = people.row_id);
  delete from hub.settings where user_id = uid and key = 'ratingAudit';
  end if;
  insert into hub.settings (user_id, key, value, note)
  values (uid, 'importRun', run || ':' || pt, 'Archive import: part ' || pt || ' of ' || pts || ' done')
  on conflict (user_id, key) do update set value = excluded.value, note = excluded.note;

  -- 2. People (and bands): found by kind and name, or added. Numbered as in the part.
  drop table if exists pg_temp.imp_people, pg_temp.imp_works;
  create temp table imp_people (idx int primary key, row_id bigint) on commit drop;
  create temp table imp_works (row_id bigint primary key) on commit drop;
  n := 0;
  for pp in select * from jsonb_array_elements(coalesce(p->'people', '[]')) loop
    select row_id into r from hub.people
    where user_id = uid and kind = coalesce(pp->>'kind', 'person') and lower(name) = lower(pp->>'name')
    order by row_id limit 1;
    if r is null then
      insert into hub.people (user_id, name, kind, notes)
      values (uid, pp->>'name', coalesce(pp->>'kind', 'person'), pp->>'notes')
      returning row_id into r;
    elsif pp->>'notes' is not null then
      update hub.people set notes = coalesce(notes, pp->>'notes') where row_id = r;
    end if;
    insert into imp_people values (n, r);
    n := n + 1;
  end loop;
  insert into hub.person_links (user_id, person, other, type, note)
  select uid, a.row_id, b.row_id, coalesce(l.type, 'Member'), l.note
  from jsonb_to_recordset(coalesce(p->'person_links', '[]')) as l(person int, other int, type text, note text)
  join imp_people a on a.idx = l.person
  join imp_people b on b.idx = l.other
  where a.row_id <> b.row_id
  on conflict do nothing;

  -- 3. Titles. Work ids carry on from the highest so far, in the parts' order, so a re-run gives the same ids.
  select coalesce(max(id), 0) into base from hub.works where user_id = uid;
  n := 0;
  for it in select * from jsonb_array_elements(p->'items') loop
    n := n + 1;
    insert into hub.works (user_id, id, kind, title, creators, year, release_date, release_state, genre,
                           based_on, source_title, runtime, imdb, imdb_score, legacy_id)
    select uid, base + n, x.kind, x.title, x.creators, x.year, x.release_date, x.release_state, x.genre,
           x.based_on, x.source_title, x.runtime, x.imdb, x.imdb_score, x.legacy_id
    from jsonb_populate_record(null::hub.works, it->'work') x
    returning row_id into w;
    insert into imp_works values (w);

    insert into hub.entries (user_id, work, status, tier, tier_order, stage, rating, hooked, from_memory,
                             old_rating, rated_on, cant_find, favourite, favourite_on, why, buy_link,
                             buy_shop, notes, added)
    select uid, w, x.status, x.tier, x.tier_order, x.stage, x.rating, x.hooked, coalesce(x.from_memory, false),
           x.old_rating, x.rated_on, coalesce(x.cant_find, false), coalesce(x.favourite, false), x.favourite_on,
           x.why, x.buy_link, x.buy_shop, x.notes, x.added
    from jsonb_populate_record(null::hub.entries, it->'entry') x
    returning row_id into e;

    for rd in select * from jsonb_array_elements(coalesce(it->'reads', '[]')) loop
      insert into hub.reads (user_id, entry, status, started, finished, rating, season, close, how,
                             platform, completionist, hours)
      select uid, e, coalesce(x.status, 'Finished'), x.started, x.finished, x.rating, x.season, x.close, x.how,
             x.platform, coalesce(x.completionist, false), x.hours
      from jsonb_populate_record(null::hub.reads, rd) x
      returning row_id into r;

      insert into hub.log (user_id, date, read, amount, unit, reached, source)
      select uid, x.date, r, coalesce(x.amount, 0), coalesce(x.unit, 'episodes'), x.reached, 'archive'
      from jsonb_populate_recordset(null::hub.log, coalesce(rd->'log', '[]')) x;
    end loop;

    insert into hub.copies (user_id, entry, format, edition, platform, seasons, wanted)
    select uid, e, x.format, x.edition, x.platform, x.seasons, coalesce(x.wanted, false)
    from jsonb_populate_recordset(null::hub.copies, coalesce(it->'copies', '[]')) x;

    insert into hub.credits (user_id, work, person, role, sort_order)
    select uid, w, ip.row_id, c.role, c.sort_order
    from jsonb_to_recordset(coalesce(it->'credits', '[]')) as c(person int, role text, sort_order numeric)
    join imp_people ip on ip.idx = c.person
    on conflict do nothing;
  end loop;

  -- 4. The check summary, for this part.
  drop table if exists pg_temp.imp_items;
  create temp table imp_items on commit drop as
  select x->'work'->>'kind' as kind, x->'entry'->>'status' as status,
         x->'work'->>'imdb' as imdb, x->'reads' as reads, x->'copies' as copies, x->'credits' as credits
  from jsonb_array_elements(p->'items') x;

  i := i + 1; "#" := i; "What" := 'Part ' || pt || ' of ' || pts;
  "Archive" := null; "Hub" := null; "OK" := 'info';
  "Why they can differ" := case when pt < pts then 'Run part ' || (pt + 1) || ' next.'
                                else 'All parts are in. Next: 05-audit.sql.' end;
  return next;

  foreach k in array array['film', 'tv', 'game', 'album'] loop
    continue when not exists (select 1 from imp_items where kind = k);
    i := i + 1; "#" := i;
    "What" := case k when 'film' then 'Films' when 'tv' then 'TV shows' when 'game' then 'Games' else 'Albums' end;
    select count(*) into "Archive" from imp_items where kind = k;
    select count(*) into "Hub" from hub.works wk join imp_works iw on iw.row_id = wk.row_id where wk.kind = k;
    "OK" := case when "Archive" = "Hub" then '✓' else '⚠' end;
    "Why they can differ" := 'Should match.';
    return next;
    for s in select distinct status from imp_items where kind = k order by 1 loop
      i := i + 1; "#" := i; "What" := '  ' || s;
      select count(*) into "Archive" from imp_items where kind = k and status = s;
      select count(*) into "Hub" from hub.entries en join imp_works iw on iw.row_id = en.work
        join hub.works wk on wk.row_id = en.work where wk.kind = k and en.status = s;
      "OK" := case when "Archive" = "Hub" then '✓' else '⚠' end;
      "Why they can differ" := 'Should match.';
      return next;
    end loop;
  end loop;

  i := i + 1; "#" := i; "What" := 'Times through (viewings, seasons, playthroughs, listens)';
  select coalesce(sum(jsonb_array_length(reads)), 0) into "Archive" from imp_items;
  select count(*) into "Hub" from hub.reads rr join hub.entries en on en.row_id = rr.entry
    join imp_works iw on iw.row_id = en.work;
  "OK" := case when "Archive" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match. A watched film with no dated viewing has one undated viewing.';
  return next;

  i := i + 1; "#" := i; "What" := 'Log entries (episodes, hours)';
  select count(*) into "Archive" from imp_items, jsonb_array_elements(reads) x, jsonb_array_elements(coalesce(x->'log', '[]'));
  select count(*) into "Hub" from hub.log l join hub.reads rr on rr.row_id = l.read
    join hub.entries en on en.row_id = rr.entry join imp_works iw on iw.row_id = en.work;
  "OK" := case when "Archive" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match.';
  return next;

  i := i + 1; "#" := i; "What" := 'Copies (owned, subscriptions and wanted)';
  select coalesce(sum(jsonb_array_length(copies)), 0) into "Archive" from imp_items;
  select count(*) into "Hub" from hub.copies cp join hub.entries en on en.row_id = cp.entry
    join imp_works iw on iw.row_id = en.work;
  "OK" := case when "Archive" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match.';
  return next;

  i := i + 1; "#" := i; "What" := 'Credits (directors, stars, cinematographers, artists)';
  select coalesce(sum(jsonb_array_length(credits)), 0) into "Archive" from imp_items;
  select count(*) into "Hub" from hub.credits cr join imp_works iw on iw.row_id = cr.work;
  "OK" := case when "Archive" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match.';
  return next;

  i := i + 1; "#" := i; "What" := 'Films and shows with an IMDb id';
  select count(*) into "Archive" from imp_items where imdb is not null;
  select count(*) into "Hub" from hub.works wk join imp_works iw on iw.row_id = wk.row_id where wk.imdb is not null;
  "OK" := case when "Archive" = "Hub" then '✓' else '⚠' end;
  "Why they can differ" := 'Should match. These match TMDB exactly at the first refresh; the rest by title and year.';
  return next;

  if pt = pts then
    foreach k in array array['film', 'tv', 'game', 'album', 'book'] loop
      i := i + 1; "#" := i; "Archive" := null; "OK" := 'info';
      "What" := 'All ' || case k when 'film' then 'films' when 'tv' then 'TV shows' when 'game' then 'games'
                                 when 'album' then 'albums' else 'books' end || ' now in the hub';
      select count(*) into "Hub" from hub.works where user_id = uid and kind = k;
      "Why they can differ" := case when k = 'book' then 'The same number as after the Books migration.'
                                    else 'Every part together.' end;
      return next;
    end loop;
    i := i + 1; "#" := i; "What" := 'All people and bands now in the hub'; "Archive" := null; "OK" := 'info';
    select count(*) into "Hub" from hub.people where user_id = uid;
    "Why they can differ" := 'Directors, stars, cinematographers, artists and band members (and anyone on a gig).';
    return next;
  end if;
end $$;

-- The loader is for the SQL Editor only.
revoke execute on function hub.import_archive(jsonb) from public, anon, authenticated;
