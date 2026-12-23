-- Entertainment Hub: the film rating audit (SPEC section 5).
-- Run after the archive import (04-import.sql and its data file): New query > paste all of this > Run.
-- It only makes the function, then shows a PREVIEW. Nothing changes until you run:
--     select * from hub.rating_audit(true);
--
-- THE RULE (decided 21 Dec, made gentler 23 Dec)
--   * Left alone: every 9 and 10, every rating from 1 Dec 2025 on (the latest dated viewing or
--     the IMDb "date rated", whichever is later), and films that already hold an old rating.
--   * Older ratings (IMDb = IMDb's own score):
--       old 1-3 stay · old 4 -> 3 · old 5 -> 4 · old 6 -> 5 (4 if IMDb under 6)
--       old 7 -> 5 (6 if IMDb 7+) · old 8 -> 6 (7 if IMDb 7+, 8 if IMDb 7.8+)
--   * The rating before the audit is kept as the old rating.
--   * Strong disagreements get the tag "Check rating": a new rating 4 or more away from IMDb's
--     score, or no IMDb score to compare with. The cut-off is the second argument:
--     select * from hub.rating_audit(true, 3.5);   -- flags more
--
-- AFTERWARDS
--   * The films to check:
--       select w.title, w.year, e.old_rating, e.rating, w.imdb_score
--       from hub.work_tags wt join hub.tags t on t.row_id = wt.tag
--       join hub.works w on w.row_id = wt.work join hub.entries e on e.work = w.row_id
--       where t.name = 'Check rating' order by abs(e.rating - w.imdb_score) desc nulls first;
--   * To undo it: run the import's data parts again (they put every rating back as it was).
--   * Already ran the first, harsher rule? 06-reaudit.sql moves those films onto this one.
--   * It runs once. A second run with true is refused (setting ratingAudit = done).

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

create or replace function hub.rating_audit(p_apply boolean default false, p_flag numeric default 4)
returns table ("What" text, "Films" bigint)
language plpgsql volatile set search_path = '' as $$
declare
  uid uuid := hub.mig_owner();
  cut constant date := '2025-12-01';
  tg  bigint;
begin
  if p_apply and exists (select 1 from hub.settings where user_id = uid and key = 'ratingAudit') then
    raise exception 'The rating audit has already been run. Nothing was changed.';
  end if;

  drop table if exists pg_temp.aud;
  create temp table aud on commit drop as
  select en.row_id as entry, wk.row_id as work, en.rating as old, wk.imdb_score as score,
         greatest(en.rated_on, (select max(rr.finished) from hub.reads rr where rr.entry = en.row_id)) as rated,
         en.old_rating is not null as has_old
  from hub.entries en join hub.works wk on wk.row_id = en.work
  where en.user_id = uid and wk.kind = 'film' and en.rating is not null;

  alter table aud add column new numeric, add column flag boolean not null default false;
  update aud set new = hub.audit_rule(old, score)
  where old < 9 and (rated is null or rated < cut) and not has_old;
  update aud set flag = true where new is not null and (score is null or abs(new - score) >= p_flag);

  if p_apply then
    update hub.entries en set old_rating = a.old, rating = a.new
    from aud a where a.entry = en.row_id and a.new is not null;

    insert into hub.tags (user_id, name) values (uid, 'Check rating')
    on conflict (user_id, lower(name)) do nothing;
    select row_id into tg from hub.tags where user_id = uid and lower(name) = 'check rating';
    insert into hub.work_tags (user_id, work, tag)
    select uid, a.work, tg from aud a where a.flag
    on conflict do nothing;

    insert into hub.settings (user_id, key, value, note)
    values (uid, 'ratingAudit', 'done', 'Film rating audit run on ' || current_date)
    on conflict (user_id, key) do update set value = 'done', note = excluded.note;
  end if;

  "What" := case when p_apply then 'DONE. Ratings changed' else 'PREVIEW (nothing changed). Ratings that would change' end;
  select count(*) into "Films" from aud where new is not null and new <> old; return next;
  "What" := '  checked, same number under the rule';
  select count(*) into "Films" from aud where new is not null and new = old; return next;
  "What" := '  left alone: a 9 or 10';
  select count(*) into "Films" from aud where new is null and old >= 9; return next;
  "What" := '  left alone: rated from Dec 2025 on';
  select count(*) into "Films" from aud where new is null and old < 9 and rated >= cut; return next;
  "What" := '  left alone: already has an old rating';
  select count(*) into "Films" from aud where new is null and old < 9 and (rated is null or rated < cut) and has_old; return next;
  for "What", "Films" in
    select '  old ' || old || ' → new ' || new, count(*) from aud where new is not null and new <> old
    group by old, new order by old, new
  loop return next; end loop;
  "What" := 'Tagged "Check rating" (' || p_flag || '+ away from IMDb, or no IMDb score)';
  select count(*) into "Films" from aud where flag; return next;
  "What" := '  of those, no IMDb score';
  select count(*) into "Films" from aud where flag and score is null; return next;
  "What" := '  would be at 3+ away';
  select count(*) into "Films" from aud where new is not null and abs(new - score) >= 3; return next;
  "What" := '  would be at 5+ away';
  select count(*) into "Films" from aud where new is not null and abs(new - score) >= 5; return next;
end $$;

revoke execute on function hub.rating_audit(boolean, numeric), hub.audit_rule(numeric, numeric) from public, anon, authenticated;

select * from hub.rating_audit();
