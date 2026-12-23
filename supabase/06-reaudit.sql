-- Entertainment Hub: move the film rating audit onto the gentler rule (23 Dec), and merge films
-- that the IMDb step added twice. For a hub where 05-audit.sql was applied with the first rule.
-- New query > paste all of this > Run. It shows a PREVIEW. Nothing changes until you run:
--     select * from hub.rating_reaudit(true);
--
-- WHAT IT DOES
--   * Merges each film added from the IMDb export that is already in the archive under another
--     year (same title, years up to 3 apart, the archive one with no IMDb id): the archive film
--     keeps its details and gains the IMDb id, score, runtime, year and date rated; the copy goes.
--   * Every film the audit changed is worked out again from its old rating with the gentler rule
--     (the same one 05-audit.sql now uses):
--       old 1-3 stay · old 4 -> 3 · old 5 -> 4 · old 6 -> 5 (4 if IMDb under 6)
--       old 7 -> 5 (6 if IMDb 7+) · old 8 -> 6 (7 if IMDb 7+, 8 if IMDb 7.8+)
--   * "Check rating" tags are cleared and set again: 4+ away from IMDb, or no IMDb score.
--   * It runs once (setting ratingAudit = gentler).

create or replace function hub.audit_rule(old numeric, score numeric) returns numeric
language sql immutable set search_path = '' as $$
  select case
    when old <= 3 then old
    when old = 4 then 3
    when old = 5 then 4
    when old = 6 then case when coalesce(score, 0) < 6 then 4 else 5 end
    when old = 7 then case when coalesce(score, 0) >= 7 then 6 else 5 end
    when old = 8 then case when coalesce(score, 0) >= 7.8 then 8 when coalesce(score, 0) >= 7 then 7 else 6 end
    else old end
$$;

create or replace function hub.rating_reaudit(p_apply boolean default false, p_flag numeric default 4)
returns table ("What" text, "Films" bigint)
language plpgsql volatile set search_path = '' as $$
declare
  uid  uuid := hub.mig_owner();
  cut  constant date := '2025-12-01';
  tg   bigint;
  state text;
begin
  select value into state from hub.settings where user_id = uid and key = 'ratingAudit';
  if state is null then
    raise exception 'The rating audit has not been run yet: use 05-audit.sql. Nothing was changed.';
  end if;
  if p_apply and state = 'gentler' then
    raise exception 'The gentler rule is already in place. Nothing was changed.';
  end if;

  -- 1. Films the IMDb step added twice.
  drop table if exists pg_temp.dup;
  create temp table dup on commit drop as
  select a.row_id as keep, b.row_id as copy, b.imdb, b.imdb_score, b.runtime, b.year, eb.rated_on, a.title
  from hub.works a
  join hub.entries ea on ea.work = a.row_id
  join hub.works b on b.user_id = a.user_id and b.kind = 'film' and b.row_id <> a.row_id
                  and lower(b.title) = lower(a.title) and abs(b.year - a.year) <= 3
  join hub.entries eb on eb.work = b.row_id and eb.notes like 'Added from the IMDb ratings export%'
  where a.user_id = uid and a.kind = 'film' and a.imdb is null
    and coalesce(ea.notes, '') not like 'Added from the IMDb ratings export%';

  -- 2. The audited films, worked out again (after any merge, so a merged film gets its IMDb score).
  drop table if exists pg_temp.aud;
  create temp table aud (entry bigint, work bigint, old numeric, cur numeric, score numeric,
                         new numeric, flag boolean not null default false) on commit drop;

  if p_apply then
    update hub.works w set imdb = d.imdb, imdb_score = d.imdb_score, runtime = coalesce(w.runtime, d.runtime), year = d.year
    from dup d where w.row_id = d.keep;
    update hub.entries e set rated_on = coalesce(e.rated_on, d.rated_on)
    from dup d where e.work = d.keep;
    delete from hub.works w using dup d where w.row_id = d.copy;
  end if;

  insert into aud (entry, work, old, cur, score)
  select en.row_id, wk.row_id, en.old_rating, en.rating,
         coalesce(wk.imdb_score, (select d.imdb_score from dup d where d.keep = wk.row_id and not p_apply))
  from hub.entries en join hub.works wk on wk.row_id = en.work
  where en.user_id = uid and wk.kind = 'film' and en.old_rating is not null and en.old_rating < 9
    and coalesce(greatest(en.rated_on, (select max(rr.finished) from hub.reads rr where rr.entry = en.row_id)), '1900-01-01') < cut
    and (p_apply or en.work not in (select copy from dup));
  update aud set new = hub.audit_rule(old, score);
  update aud set flag = (score is null or abs(new - score) >= p_flag);

  if p_apply then
    update hub.entries en set rating = a.new from aud a where a.entry = en.row_id;
    insert into hub.tags (user_id, name) values (uid, 'Check rating')
    on conflict (user_id, lower(name)) do nothing;
    select row_id into tg from hub.tags where user_id = uid and lower(name) = 'check rating';
    delete from hub.work_tags where tag = tg;
    insert into hub.work_tags (user_id, work, tag)
    select uid, a.work, tg from aud a where a.flag
    on conflict do nothing;
    update hub.settings set value = 'gentler', note = 'Film rating audit moved to the gentler rule on ' || current_date
    where user_id = uid and key = 'ratingAudit';
  end if;

  "What" := case when p_apply then 'DONE. Films added twice, now merged' else 'PREVIEW (nothing changed). Films added twice, to merge' end;
  select count(*) into "Films" from dup; return next;
  for "What", "Films" in select '  ' || title || ' (' || year || ')', 1::bigint from dup order by title loop
    return next;
  end loop;
  "What" := 'Audited films whose rating changes';
  select count(*) into "Films" from aud where new <> cur; return next;
  "What" := 'Audited films that stay the same';
  select count(*) into "Films" from aud where new = cur; return next;
  for "What", "Films" in
    select '  audited films at ' || r || ': ' || coalesce(sum(case when a.cur = r then 1 else 0 end), 0) || ' → ' ||
           coalesce(sum(case when a.new = r then 1 else 0 end), 0), null::bigint
    from generate_series(1, 8) r left join aud a on true group by r order by r
  loop return next; end loop;
  "What" := 'Tagged "Check rating" (' || p_flag || '+ away from IMDb, or no IMDb score)';
  select count(*) into "Films" from aud where flag; return next;
end $$;

revoke execute on function hub.audit_rule(numeric, numeric), hub.rating_reaudit(boolean, numeric)
  from public, anon, authenticated;

select * from hub.rating_reaudit();
