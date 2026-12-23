-- 07-save.sql: one safe way for the app to save. Paste into the Supabase SQL Editor and Run. Safe to re-run; changes no data.
--
-- hub.save(changes) takes a list of small changes and makes all of them or none, so a log entry and the page
-- you're on can never be saved apart. Each update or delete says what the app thought was there ("was"); if that is
-- no longer true (changed on another device, or the same save arriving twice), nothing is saved and the app reloads.
--   { "op": "update", "table": "reads", "id": 12, "set": {"current": 90}, "was": {"current": 68} }
--   { "op": "insert", "table": "log",   "set": {...}, "ref": {"read": 0} }     ref: use the id from change number 0
--   { "op": "delete", "table": "copies", "id": 5, "was": {...} }
-- It returns the row ids, in order. It runs as the signed-in user, so Row Level Security still applies.

create or replace function hub.save(changes jsonb) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
  allowed constant text[] := array['works','entries','reads','log','copies','sets','tags','work_tags','links','lists','list_items',
    'quotes','contents','rating_details','series','people','credits','person_links','seasons','release_dates','awards','tracks',
    'gigs','gig_acts','characters','goals'];
  c jsonb; t text; o text; r record; vals jsonb; was jsonb; cur jsonb; cols text; new_id bigint; ids jsonb := '[]';
begin
  if (select auth.uid()) is null then raise exception 'Sign in first.' using errcode = '42501'; end if;
  if changes is null or jsonb_typeof(changes) <> 'array' or jsonb_array_length(changes) not between 1 and 50 then
    raise exception 'Nothing to save, or too much at once.' using errcode = '22023';
  end if;

  for c in select x.value from jsonb_array_elements(changes) with ordinality as x(value, n) order by x.n loop
    t := c ->> 'table'; o := c ->> 'op';
    if t is null or not t = any (allowed) then raise exception 'Can''t save to "%".', t using errcode = '22023'; end if;
    if o is null or o not in ('insert', 'update', 'delete') then raise exception 'Unknown change "%".', o using errcode = '22023'; end if;
    vals := coalesce(c -> 'set', '{}'); was := coalesce(c -> 'was', '{}');
    for r in select key, value from jsonb_each_text(coalesce(c -> 'ref', '{}')) loop
      if ids -> r.value::int is null then raise exception 'Unknown reference.' using errcode = '22023'; end if;
      vals := vals || jsonb_build_object(r.key, ids -> r.value::int);
    end loop;
    if vals ?| array['row_id', 'user_id', 'updated_at'] then raise exception 'Those columns look after themselves.' using errcode = '22023'; end if;
    select string_agg(format('%I', k), ', ') into cols from jsonb_object_keys(vals) k;
    if o <> 'delete' and cols is null then raise exception 'Nothing to save.' using errcode = '22023'; end if;

    if o = 'insert' then
      execute format('insert into hub.%I (%s) select %s from jsonb_populate_record(null::hub.%I, $1) returning row_id', t, cols, cols, t)
        into new_id using vals;
    else
      new_id := (c ->> 'id')::bigint;
      execute format('select to_jsonb(x) from hub.%I x where x.row_id = $1 and x.user_id = (select auth.uid()) for update', t) into cur using new_id;
      if cur is null then raise exception 'That has changed since you opened it.' using errcode = 'PT409'; end if;
      if o = 'update' and exists (select 1 from jsonb_object_keys(vals) k where not was ? k) then
        raise exception 'An update has to say what was there.' using errcode = '22023';
      end if;
      for r in select key, value from jsonb_each(was) loop
        if cur -> r.key is distinct from r.value then raise exception 'That has changed since you opened it.' using errcode = 'PT409'; end if;
      end loop;
      if o = 'update' then
        execute format('update hub.%I set (%s) = (select %s from jsonb_populate_record(null::hub.%I, $1)) where row_id = $2', t, cols, cols, t) using vals, new_id;
      else
        execute format('delete from hub.%I where row_id = $1', t) using new_id;
      end if;
    end if;
    ids := ids || to_jsonb(new_id);
  end loop;
  return ids;
end $$;

revoke execute on function hub.save(jsonb) from public, anon;
grant execute on function hub.save(jsonb) to authenticated;
notify pgrst, 'reload schema';

-- Check: expect one row that says Ready.
select case when has_function_privilege('authenticated', 'hub.save(jsonb)', 'execute')
             and not has_function_privilege('anon', 'hub.save(jsonb)', 'execute') then 'Ready' else 'Something is wrong: send this to Claude' end as "hub.save";
