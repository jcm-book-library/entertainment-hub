-- 08-refresh.sql: details that fill themselves in. Paste into the Supabase SQL Editor and Run. Safe to re-run.
-- First update the lookup function (docs/SETUP-REFRESH.md, part 1). This file changes no title by itself.
--
-- Every 5 minutes the database looks for titles that are due and, only if there are some, asks the lookup function
-- to check a batch. Due means:
--   * never checked (so everything already in the hub gets its poster and details once, over some hours)
--   * each Wednesday from 3 am Melbourne time: what can still change (shows not ended, films, games and albums not out,
--     and films in their first six months, when the Australian, digital and disc dates appear)
-- Books aren't part of it: they are filled in when added, and their covers come from Calibre (SPEC section 10).
--
-- What it may change (hub_private.fill_in decides, for the weekly job and the app's Refresh details alike):
--   * a detail changed by hand ("locked"): never
--   * an empty detail: filled in
--   * a detail that has a value: kept, except the ones that move (dates and state until it's out, a show's next episode)
--
-- The function holds no database key. It is let in by a random key made here, which nobody ever sees or types.
-- To stop it: select cron.unschedule('hub-refresh');

create table if not exists hub.checks (             -- when each title was last checked, and how that went
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  work        bigint not null unique references hub.works on delete cascade,
  checked_at  timestamptz not null default now(),
  result      text not null check (result in ('asking', 'ok', 'unsure', 'error')),
  note        text,
  tries       integer not null default 0,           -- failures in a row
  filled_at   timestamptz,                          -- the last time its details arrived
  updated_at  timestamptz not null default now()
);
create table if not exists hub.changes (            -- what the refresh found had changed ("What changed this week")
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  work        bigint not null references hub.works on delete cascade,
  what        text not null,
  was         text,
  now         text,
  found_at    timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists changes_found_idx on hub.changes (found_at);

create schema if not exists hub_private;            -- not shared with the app or the internet
create table if not exists hub_private.refresh_key (one boolean primary key default true check (one), key text not null);
insert into hub_private.refresh_key (key) values (replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '')) on conflict do nothing;

do $$
declare t text;
begin
  foreach t in array array['checks', 'changes'] loop
    execute format('alter table hub.%I enable row level security', t);
    execute format('create index if not exists %I on hub.%I (user_id)', t || '_user_idx', t);
    execute format('drop trigger if exists touch on hub.%I', t);
    execute format('create trigger touch before update on hub.%I for each row execute function hub.touch()', t);
    execute format('drop policy if exists "own rows" on hub.%I', t);
    execute format('create policy "own rows" on hub.%I for all to authenticated
                    using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()))', t);
    -- The same lock as control-room's owner-only.sql, so that file needn't be run again.
    if to_regprocedure('shared.is_owner()') is not null then
      execute format('drop policy if exists "owner only" on hub.%I', t);
      execute format('create policy "owner only" on hub.%I as restrictive for all to authenticated
                      using ((select shared.is_owner())) with check ((select shared.is_owner()))', t);
    end if;
  end loop;
end $$;
alter table hub_private.refresh_key enable row level security;
drop policy if exists "owner only" on hub_private.refresh_key;
create policy "owner only" on hub_private.refresh_key as restrictive for all using (false) with check (false);
revoke all on schema hub_private from public, anon, authenticated;
revoke all on all tables in schema hub_private from public, anon, authenticated;
revoke all on hub.checks, hub.changes from public, anon;
grant select on hub.checks, hub.changes to authenticated;

-- ---------- what is due ----------
create or replace function hub_private.due(p_n integer) returns setof bigint
language sql stable set search_path = '' as $$
  with wed as (    -- the last Wednesday, 3 am in Melbourne
    select (date_trunc('week', (now() at time zone 'Australia/Melbourne') - interval '2 days 3 hours') + interval '2 days 3 hours') at time zone 'Australia/Melbourne' as t)
  select w.row_id
  from hub.works w cross join wed
  left join hub.checks c on c.work = w.row_id
  left join hub.entries e on e.work = w.row_id
  where w.kind in ('film', 'tv', 'game', 'album') and coalesce(e.status, '') <> 'Removed'
    and (c.work is null
      or (c.result = 'asking' and c.checked_at < now() - interval '1 hour')
      or (c.result = 'error' and c.tries < 5 and c.checked_at < now() - interval '1 hour')
      or (c.checked_at < wed.t and c.result <> 'asking' and (c.result = 'error' or case w.kind
            when 'tv' then coalesce(w.show_state, '') not in ('Ended', 'Cancelled')
            when 'film' then coalesce(w.release_state, '') not in ('Out', 'Cancelled') or w.release_date > current_date - 180
            else coalesce(w.release_state, '') not in ('Out', 'Cancelled') end)))
  order by (c.work is null), coalesce(e.status, '') in ('Watched', 'Finished', 'Played', 'Listened', 'DNF'), w.row_id
  limit p_n
$$;

-- ---------- the one place that decides what a source may change ----------
create or replace function hub_private.fill_in(p_work bigint, d jsonb, p_replace boolean) returns integer
language plpgsql set search_path = '' as $$
declare
  cols constant text[] := array['creators','year','release_date','release_state','where_to_find','type','pages','runtime','episodes','show_state','next_air',
    'series','series_num','publisher','studio','label','genre','synopsis','cover','budget','critic_score','hours_main','hours_complete','hours_count',
    'vinyl_exists','isbn','ol_work','tmdb','imdb','igdb','mbid'];
  w hub.works; cur jsonb; f jsonb := coalesce(d -> 'work', '{}'); s jsonb := '{}'; k text; moves text[] := '{}'; ahead boolean; known boolean;
  held boolean; list text; had text[]; r record; person_id bigint; last_season integer; n integer;
  today constant date := (now() at time zone 'Australia/Melbourne')::date;
begin
  perform pg_advisory_xact_lock(hashtext('hub.fill_in'));      -- one at a time, so a person is never added twice
  select * into w from hub.works where row_id = p_work for update;
  if not found then raise exception 'That title is no longer in the hub.' using errcode = 'P0002'; end if;
  cur := to_jsonb(w);
  known := exists (select 1 from hub.checks where work = p_work and filled_at is not null);    -- the first fill isn't a change
  ahead := coalesce(w.release_state in ('In development', 'Announced', 'Coming soon'), false) or coalesce(w.kind = 'film' and w.release_date > today - 180, false);
  -- A date still to come isn't swapped for one that has passed: it's out somewhere, not here yet.
  held := coalesce(w.release_date > today and (f ->> 'release_date')::date <= today, false);
  if ahead and not held then moves := array['release_date', 'release_state', 'year']; end if;
  if w.kind = 'tv' then moves := moves || array['next_air', 'show_state', 'episodes']; end if;
  if w.kind = 'game' then moves := moves || array['critic_score', 'hours_main', 'hours_complete', 'hours_count']; end if;

  foreach k in array cols loop
    continue when k = any (w.locked) or f -> k is null or f -> k = 'null' or f -> k = cur -> k;
    if cur -> k = 'null' or cur ->> k = '' or k = any (moves) or (p_replace and k <> 'creators') then s := s || jsonb_build_object(k, f -> k); end if;
  end loop;
  if w.kind = 'tv' and w.next_air < today and not f ? 'next_air' and not 'next_air' = any (w.locked) then s := s || '{"next_air": null}'; end if;
  -- Put back to a bare year: a day that no longer fits it goes.
  if ahead and not held and w.release_date > today and not f ? 'release_date' and coalesce(f ->> 'release_state', '') not in ('', 'Out', 'Cancelled')
     and (f ->> 'year')::integer <> extract(year from w.release_date) and not 'release_date' = any (w.locked) then s := s || '{"release_date": null}'; end if;

  select string_agg(format('%I', x), ', '), count(*) into list, n from jsonb_object_keys(s) x;
  if n > 0 then
    execute format('update hub.works set (%s) = (select %s from jsonb_populate_record(null::hub.works, $1)) where row_id = $2', list, list) using s, p_work;
  end if;
  if known and not p_replace then
    insert into hub.changes (user_id, work, what, was, now)
    select w.user_id, p_work, x.key, cur ->> x.key, x.value from jsonb_each_text(s) x
    where x.key in ('release_date', 'release_state', 'show_state') or (x.key = 'next_air' and x.value is not null and (w.next_air is null or w.next_air < today - 21));
  end if;

  if p_replace then
    delete from hub.credits where work = p_work; delete from hub.seasons where work = p_work;
    delete from hub.release_dates where work = p_work; delete from hub.tracks where work = p_work;
  end if;
  select coalesce(array_agg(distinct role), '{}') into had from hub.credits where work = p_work;
  for r in select x.value ->> 'role' as role, x.value ->> 'name' as name, case when x.value ->> 'band' = 'true' then 'band' else 'person' end as kind, x.n
           from jsonb_array_elements(coalesce(d -> 'credits', '[]')) with ordinality x(value, n) order by x.n loop
    continue when r.role = any (had) or r.name is null or w.kind = 'book';
    select p.row_id into person_id from hub.people p where p.user_id = w.user_id and p.name = r.name and p.kind = r.kind order by p.row_id limit 1;
    if person_id is null then insert into hub.people (user_id, name, kind) values (w.user_id, r.name, r.kind) returning row_id into person_id; end if;
    insert into hub.credits (user_id, work, person, role, sort_order) values (w.user_id, p_work, person_id, r.role, r.n) on conflict do nothing;
  end loop;

  select max(number) into last_season from hub.seasons where work = p_work;
  if known and not p_replace and last_season is not null then
    insert into hub.changes (user_id, work, what, now)
    select w.user_id, p_work, 'season', concat_ws(', ', 'Season ' || x.number, x.premiere) from jsonb_to_recordset(coalesce(d -> 'seasons', '[]')) x(number integer, premiere date) where x.number > last_season;
  end if;
  insert into hub.seasons as z (user_id, work, number, episodes, premiere, online)
    select distinct on (x.number) w.user_id, p_work, x.number, x.episodes, x.premiere, x.online
    from jsonb_to_recordset(coalesce(d -> 'seasons', '[]')) x(number integer, episodes integer, premiere date, online numeric) where x.number is not null
  on conflict (work, number) do update set episodes = coalesce(excluded.episodes, z.episodes), premiere = coalesce(excluded.premiere, z.premiere), online = coalesce(excluded.online, z.online)
    where (z.episodes, z.premiere, z.online) is distinct from (coalesce(excluded.episodes, z.episodes), coalesce(excluded.premiere, z.premiere), coalesce(excluded.online, z.online));
  insert into hub.release_dates as z (user_id, work, kind, date, year)
    select distinct on (x.kind) w.user_id, p_work, x.kind, x.date, x.year
    from jsonb_to_recordset(coalesce(d -> 'release_dates', '[]')) x(kind text, date date, year integer) where x.kind is not null
  on conflict (work, kind, region) do update set date = excluded.date, year = excluded.year
    where ahead and not coalesce(z.date > today and excluded.date <= today, false) and (z.date, z.year) is distinct from (excluded.date, excluded.year);
  if not exists (select 1 from hub.tracks where work = p_work) then
    insert into hub.tracks (user_id, work, disc, position, title, minutes)
      select w.user_id, p_work, coalesce(x.disc, 1), x.position, x.title, x.minutes
      from jsonb_to_recordset(coalesce(d -> 'tracks', '[]')) x(disc integer, position integer, title text, minutes numeric) where x.position is not null and x.title is not null
    on conflict do nothing;
  end if;
  return coalesce(n, 0);
end $$;

create or replace function hub_private.checked(p_work bigint, p_result text, p_note text) returns void
language sql set search_path = '' as $$
  insert into hub.checks as c (user_id, work, result, note, tries, filled_at)
    select w.user_id, w.row_id, p_result, p_note, case when p_result = 'error' then 1 else 0 end, case when p_result = 'ok' then now() end from hub.works w where w.row_id = p_work
  on conflict (work) do update set checked_at = now(), result = excluded.result, note = excluded.note, filled_at = coalesce(excluded.filled_at, c.filled_at),
    tries = case when excluded.result = 'error' then c.tries + 1 when excluded.result = 'asking' then c.tries else 0 end
$$;

-- ---------- the lookup function's two doors, each opened only by the random key ----------
-- They sit in "public" so that signed-out visitors still get nothing at all in the hub schema.
create or replace function public.hub_refresh_due(p_key text, p_n integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare picked bigint[]; id bigint;
begin
  if not exists (select 1 from hub_private.refresh_key where key = p_key) then raise exception 'This is private.' using errcode = '42501'; end if;
  select coalesce(array_agg(x), '{}') into picked from hub_private.due(least(greatest(p_n, 1), 20)) x;
  foreach id in array picked loop
    perform hub_private.checked(id, 'asking', null);
  end loop;
  return (select coalesce(jsonb_agg(jsonb_build_object('work', w.row_id, 'kind', w.kind, 'title', w.title, 'creators', w.creators, 'year', w.year, 'tmdb', w.tmdb, 'imdb', w.imdb, 'igdb', w.igdb, 'mbid', w.mbid)
                          order by array_position(picked, w.row_id)), '[]') from hub.works w where w.row_id = any (picked));
end $$;
create or replace function public.hub_refresh_save(p_key text, p_work bigint, p_result text, p_note text, p_details jsonb) returns text
language plpgsql security definer set search_path = '' as $$
declare res text := p_result; say text := p_note;
begin
  if not exists (select 1 from hub_private.refresh_key where key = p_key) then raise exception 'This is private.' using errcode = '42501'; end if;
  if not exists (select 1 from hub.checks where work = p_work) then return 'gone'; end if;      -- deleted meanwhile, or never handed out
  if p_result = 'ok' then
    begin perform hub_private.fill_in(p_work, p_details, false);
    exception when others then res := 'error'; say := left(sqlerrm, 200); end;
  end if;
  perform hub_private.checked(p_work, res, say);
  return res;
end $$;
revoke all on function public.hub_refresh_due(text, integer), public.hub_refresh_save(text, bigint, text, text, jsonb) from public, authenticated;
grant execute on function public.hub_refresh_due(text, integer), public.hub_refresh_save(text, bigint, text, text, jsonb) to anon;

-- ---------- the app's own: Refresh details on a title's page, and how the refresh is going ----------
create or replace function hub.fill_in(p_work bigint, p_details jsonb, p_replace boolean default false) returns integer
language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  if (select auth.uid()) is null or not exists (select 1 from hub.works where row_id = p_work and user_id = (select auth.uid())) then
    raise exception 'That title is no longer in the hub.' using errcode = '42501';
  end if;
  n := hub_private.fill_in(p_work, p_details, p_replace);
  perform hub_private.checked(p_work, 'ok', null);
  return n;
end $$;
create or replace function hub.refresh_status() returns jsonb
language sql stable security invoker set search_path = '' as $$
  with t as (select w.id, w.kind, w.title, w.year, c.result, c.note, c.checked_at, c.filled_at from hub.works w left join hub.entries e on e.work = w.row_id left join hub.checks c on c.work = w.row_id
             where w.kind in ('film', 'tv', 'game', 'album') and coalesce(e.status, '') <> 'Removed')
  select jsonb_build_object(
    'total', (select count(*) from t), 'checked', (select count(*) from t where result <> 'asking' or filled_at is not null),
    'last', (select max(checked_at) from t where result <> 'asking'),
    'failed', (select count(*) from t where result = 'error'), 'why', (select note from t where result = 'error' order by checked_at desc limit 1),
    'unsure', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'title', title, 'year', year) order by kind, title), '[]') from t where result = 'unsure'),
    'changes', (select coalesce(jsonb_agg(x order by x.found_at desc, x.title), '[]') from (select w.id, w.kind, w.title, g.what, g.was, g.now, g.found_at
                from hub.changes g join hub.works w on w.row_id = g.work where g.found_at > now() - interval '28 days' order by g.found_at desc limit 200) x))
$$;
revoke all on function hub.fill_in(bigint, jsonb, boolean), hub.refresh_status() from public, anon;
grant execute on function hub.fill_in(bigint, jsonb, boolean), hub.refresh_status() to authenticated;
revoke all on all functions in schema hub_private from public, anon, authenticated;

-- ---------- the clock ----------
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then create extension if not exists pg_cron; end if;
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then create extension if not exists pg_net; end if;
end $$;
create or replace function hub_private.tick() returns void
language plpgsql set search_path = '' as $$
begin
  if exists (select 1 from hub_private.due(1)) then
    perform net.http_post(
      url := 'https://apeflgdzclpxiktaxyfk.supabase.co/functions/v1/lookup', body := '{"refresh": true}'::jsonb,
      headers := jsonb_build_object('Content-Type', 'application/json', 'apikey', 'sb_publishable_AHVRXW-Zi3lLaHilBab1Sg_fPzPvWcg', 'x-refresh-key', (select key from hub_private.refresh_key)),
      timeout_milliseconds := 120000);
  end if;
  delete from cron.job_run_details r using cron.job j where j.jobid = r.jobid and j.jobname = 'hub-refresh' and r.end_time < now() - interval '3 days';
end $$;
revoke all on function hub_private.tick() from public, anon, authenticated;
select cron.schedule('hub-refresh', '*/5 * * * *', 'select hub_private.tick()');

notify pgrst, 'reload schema';

-- Check: expect one row that says Ready, and how many titles are waiting.
select case when exists (select 1 from cron.job where jobname = 'hub-refresh' and active) and not has_schema_privilege('anon', 'hub_private', 'usage')
             and not has_table_privilege('authenticated', 'hub_private.refresh_key', 'select') then 'Ready' else 'Something is wrong: send this to Claude' end as "refresh",
       (select count(*) from hub_private.due(1000000)) as "titles waiting to be checked";
