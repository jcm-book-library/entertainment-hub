-- 09-delete.sql: deleting a title, and putting it back. Paste into the Supabase SQL Editor and Run. Safe to re-run.
-- First update the lookup function (docs/SETUP-DELETE.md, part 1). This file deletes no title by itself.
--
-- hub.delete_title takes a title and everything about it out of the hub, and keeps a copy in hub.deleted.
-- hub.restore_title puts the copy back as it was, under the same ids. The copy stays until then, so nothing is lost by a slip.
--   * Its log goes too (the pages and hours logged against it), or the totals would count a title that isn't here.
--   * A quote stays, without its title, and is joined up again if the title comes back.
--   * What was last checked and changed (hub.checks, hub.changes) isn't kept: the refresh simply looks again.
-- Both run as the signed-in user, so Row Level Security still applies.

create table if not exists hub.deleted (
  row_id      bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  kind        text not null,
  title       text not null,
  year        integer,
  kept        jsonb not null,                       -- { "works": [row], "entries": [row], ... }
  deleted_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
do $$
begin
  alter table hub.deleted enable row level security;
  create index if not exists deleted_user_idx on hub.deleted (user_id);
  drop trigger if exists touch on hub.deleted;
  create trigger touch before update on hub.deleted for each row execute function hub.touch();
  drop policy if exists "own rows" on hub.deleted;
  create policy "own rows" on hub.deleted for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
  -- The same lock as control-room's owner-only.sql, so that file needn't be run again.
  if to_regprocedure('shared.is_owner()') is not null then
    drop policy if exists "owner only" on hub.deleted;
    create policy "owner only" on hub.deleted as restrictive for all to authenticated using ((select shared.is_owner())) with check ((select shared.is_owner()));
  end if;
end $$;
revoke all on hub.deleted from public, anon;
grant select, insert, update, delete on hub.deleted to authenticated;

create or replace function hub.delete_title(p_work bigint) returns bigint
language plpgsql security invoker set search_path = '' as $$
declare w hub.works; entry_ids bigint[]; read_ids bigint[]; k jsonb; t text; rows jsonb; n bigint;
begin
  if (select auth.uid()) is null then raise exception 'Sign in first.' using errcode = '42501'; end if;
  select * into w from hub.works where row_id = p_work and user_id = (select auth.uid()) for update;
  if not found then raise exception 'That title is no longer in the hub.' using errcode = 'P0002'; end if;
  select coalesce(array_agg(row_id), '{}') into entry_ids from hub.entries where work = p_work;
  select coalesce(array_agg(row_id), '{}') into read_ids from hub.reads where entry = any (entry_ids);

  k := jsonb_build_object('works', jsonb_build_array(to_jsonb(w)),
    'entries', (select coalesce(jsonb_agg(to_jsonb(x) order by x.row_id), '[]') from hub.entries x where x.work = p_work),
    'reads', (select coalesce(jsonb_agg(to_jsonb(x) order by x.row_id), '[]') from hub.reads x where x.row_id = any (read_ids)),
    'log', (select coalesce(jsonb_agg(to_jsonb(x) order by x.row_id), '[]') from hub.log x where x.read = any (read_ids)),
    'copies', (select coalesce(jsonb_agg(to_jsonb(x) order by x.row_id), '[]') from hub.copies x where x.entry = any (entry_ids)),
    'links', (select coalesce(jsonb_agg(to_jsonb(x) order by x.row_id), '[]') from hub.links x where p_work in (x.work, x.other)),
    'rating_details', (select coalesce(jsonb_agg(to_jsonb(x) order by x.row_id), '[]') from hub.rating_details x where x.work = p_work or x.read = any (read_ids)),
    'quotes', (select coalesce(jsonb_agg(x.row_id), '[]') from hub.quotes x where x.work = p_work));
  foreach t in array array['work_tags', 'list_items', 'contents', 'credits', 'seasons', 'release_dates', 'awards', 'tracks', 'legacy_books'] loop
    execute format('select coalesce(jsonb_agg(to_jsonb(x) order by x.row_id), ''[]'') from hub.%I x where x.work = $1', t) into rows using p_work;
    k := k || jsonb_build_object(t, rows);
  end loop;

  insert into hub.deleted (kind, title, year, kept) values (w.kind, w.title, w.year, k) returning row_id into n;
  delete from hub.log where read = any (read_ids);
  delete from hub.works where row_id = p_work;          -- everything else goes with it
  return n;
end $$;

create or replace function hub.restore_title(p_id bigint) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare d hub.deleted; k jsonb; t text; no integer;
begin
  if (select auth.uid()) is null then raise exception 'Sign in first.' using errcode = '42501'; end if;
  select * into d from hub.deleted where row_id = p_id and user_id = (select auth.uid()) for update;
  if not found then raise exception 'That title has already been put back.' using errcode = 'P0002'; end if;
  k := d.kept; no := (k #>> '{works,0,id}')::integer;
  -- A title added since may have been given its number.
  if exists (select 1 from hub.works where user_id = d.user_id and id = no) then
    select max(id) + 1 into no from hub.works where user_id = d.user_id;
    k := jsonb_set(k, '{works,0,id}', to_jsonb(no));
  end if;
  -- What it pointed at may have gone meanwhile: a box set, a tag, a list, a person, another title.
  k := k || jsonb_build_object(
    'copies', (select coalesce(jsonb_agg(case when exists (select 1 from hub.sets s where s.row_id = (x ->> 'set_id')::bigint) then x else x || '{"set_id": null}' end), '[]') from jsonb_array_elements(k -> 'copies') x),
    'awards', (select coalesce(jsonb_agg(case when exists (select 1 from hub.people p where p.row_id = (x ->> 'person')::bigint) then x else x || '{"person": null}' end), '[]') from jsonb_array_elements(k -> 'awards') x),
    'work_tags', (select coalesce(jsonb_agg(x), '[]') from jsonb_array_elements(k -> 'work_tags') x where exists (select 1 from hub.tags y where y.row_id = (x ->> 'tag')::bigint)),
    'list_items', (select coalesce(jsonb_agg(x), '[]') from jsonb_array_elements(k -> 'list_items') x where exists (select 1 from hub.lists y where y.row_id = (x ->> 'list')::bigint)),
    'credits', (select coalesce(jsonb_agg(x), '[]') from jsonb_array_elements(k -> 'credits') x where exists (select 1 from hub.people y where y.row_id = (x ->> 'person')::bigint)),
    'links', (select coalesce(jsonb_agg(x), '[]') from jsonb_array_elements(k -> 'links') x where (select count(*) from hub.works y where y.row_id in ((x ->> 'work')::bigint, (x ->> 'other')::bigint)) = 1));
  foreach t in array array['works', 'entries', 'reads', 'log', 'copies', 'work_tags', 'links', 'list_items', 'contents', 'rating_details', 'credits', 'seasons', 'release_dates', 'awards', 'tracks', 'legacy_books'] loop
    execute format('insert into hub.%I overriding system value select * from jsonb_populate_recordset(null::hub.%I, $1)', t, t) using coalesce(k -> t, '[]'::jsonb);
  end loop;
  update hub.quotes set work = (k #>> '{works,0,row_id}')::bigint where work is null and row_id in (select x::bigint from jsonb_array_elements_text(k -> 'quotes') x);
  delete from hub.deleted where row_id = p_id;
  return jsonb_build_object('id', no, 'kind', d.kind);
end $$;
revoke all on function hub.delete_title(bigint), hub.restore_title(bigint) from public, anon;
grant execute on function hub.delete_title(bigint), hub.restore_title(bigint) to authenticated;

-- lookup now looks among TMDB's films for a show it can't find (stand-up, one-off specials). Give the unmatched ones another go.
delete from hub.checks c using hub.works w where w.row_id = c.work and w.kind = 'tv' and c.result = 'unsure' and c.filled_at is null;

notify pgrst, 'reload schema';

-- Check: expect one row that says Ready, and how many titles are waiting for another look.
select case when has_function_privilege('authenticated', 'hub.delete_title(bigint)', 'execute') and not has_function_privilege('anon', 'hub.delete_title(bigint)', 'execute')
             and has_function_privilege('authenticated', 'hub.restore_title(bigint)', 'execute') and (select relrowsecurity from pg_class where oid = 'hub.deleted'::regclass)
            then 'Ready' else 'Something is wrong: send this to Claude' end as "delete a title",
       (select count(*) from hub_private.due(1000000)) as "titles waiting to be checked";
