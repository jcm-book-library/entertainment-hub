-- 12-watch.sql: How I Watched, with its streaming service, and How To Watch. Paste into the Supabase SQL Editor and Run. Safe to re-run.
-- It deletes nothing. Films and TV only: albums and games are left alone.
--
--   * reads.service: which streaming service, when reads.how is Streaming.
--   * entries.watch_on: where I can watch something I haven't yet. Plex, Streaming, Cinema, Physical and FTA are ways; anything else in it is a service.
--   * Old answers are tidied: Disc (and DVD, Blu-ray, 4K) becomes Physical, and a service on its own, like Stan, becomes Streaming with that service.

alter table hub.reads   add column if not exists service  text;
alter table hub.entries add column if not exists watch_on text[];      -- blank for not said; never required, so old deleted titles can still be put back

with names (was, service) as (values
  ('netflix', 'Netflix'), ('hbo max', 'HBO Max'), ('max', 'HBO Max'), ('hbo', 'HBO Max'), ('stan', 'Stan'), ('apple tv', 'Apple TV'), ('apple tv+', 'Apple TV'), ('apple tv plus', 'Apple TV'), ('apple', 'Apple TV'),
  ('disney+', 'Disney+'), ('disney plus', 'Disney+'), ('disney', 'Disney+'), ('prime', 'Prime'), ('prime video', 'Prime'), ('amazon prime', 'Prime'), ('amazon prime video', 'Prime'), ('amazon', 'Prime'),
  ('binge', 'BINGE'), ('paramount+', 'Paramount+'), ('paramount plus', 'Paramount+'), ('paramount', 'Paramount+'), ('abc iview', 'ABC iView'), ('iview', 'ABC iView'),
  ('sbs on demand', 'SBS On Demand'), ('sbs ondemand', 'SBS On Demand'), ('tubi', 'Tubi'))
update hub.reads r set how = 'Streaming', service = n.service
from names n, hub.entries e, hub.works w
where e.row_id = r.entry and w.row_id = e.work and w.kind in ('film', 'tv') and lower(btrim(r.how)) = n.was;

update hub.reads r set how = 'Physical' from hub.entries e, hub.works w
where e.row_id = r.entry and w.row_id = e.work and w.kind in ('film', 'tv') and lower(btrim(r.how)) in ('disc', 'dvd', 'blu-ray', 'bluray', '4k');

notify pgrst, 'reload schema';

-- Check: expect one row that says Ready.
with t as (select r.how, r.service from hub.reads r join hub.entries e on e.row_id = r.entry join hub.works w on w.row_id = e.work where w.kind in ('film', 'tv') and r.how is not null)
select case when (select count(*) from information_schema.columns where table_schema = 'hub' and (table_name, column_name) in (('reads', 'service'), ('entries', 'watch_on'))) = 2
            then 'Ready' else 'Something is wrong: send this to Claude' end as "how to watch",
       (select count(*) from t where service is not null) as "with a service",
       (select count(*) from t where how = 'Physical') as "physical",
       (select string_agg(distinct how, ', ') from t where how not in ('Plex', 'Streaming', 'Cinema', 'Plane', 'Physical', 'FTA')) as "other answers, left as they are";
