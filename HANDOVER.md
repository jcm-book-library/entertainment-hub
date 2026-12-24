# Entertainment Hub: handover

Last rewritten: 24 Dec 2026. **Rewrite this file at the end of each session; don't add to the bottom.** Under 800 words. Plan: `docs/SPEC.md`. Look: claude.ai canvas "Entertainment Hub sketches". Decisions: claude.ai doc "Entertainment Hub: design decisions".

## Where things stand
- **The data is all in.** Supabase (`jcm-apps`, schema `hub`) holds all five sections, locked (`migrationLocked`, `importLocked`). Our Library is still the live app until the switch (SPEC section 9).
- **Steps 3 and 4 are live** and checked by the owner on the real data: the shell and all five sections. `07-save.sql` is run.
- **Real reading is still logged in Our Library** until the switch. The hub's log is a copy from 21 Dec.

## Done in the last stretch (23–24 Dec)
- One set of code draws all five sections: in `app.html`, `KIND` holds what differs, `ABOUT` the fields, `RATE` the scales.
- A game's progress is a % I type; a viewing, listen, season or playthrough can be deleted, with Undo.
- **Add** for all five sections (24 Dec): find, check, place. It searches through the `lookup` Edge Function, tested only with made-up answers: the sources are blocked in cloud sessions.
- Tests: `tests/app/run.sh` (app and `lookup`), `tests/sql/migrate.sh`, all pass.

## Decisions the owner has made
- Archive sheets per section in the owner's Drive folder "Entertainment Hub archive" replace backups in the sheets; the app's Download (SPEC section 8) is the ongoing copy.
- TV tracks the season only; games: Playlist · Playing · Played · DNF, hours as the console's running total.
- Film ratings: the gentler audit rule (23 Dec).
- Covers from Calibre wait for step 6; the library is on the owner's Mac in Downloads, to be connected with Remote Control then.

## Next steps (in order)
1. **Owner: switch on search** with `docs/SETUP-LOOKUP.md`, then add one real title in each section. Fix what the real answers show up.
2. The Wednesday `refresh`, and Refresh details on a title's page: films and shows match TMDB by IMDb id first; never overwrite `locked` details (the owner filled in GTA 6 by hand).
3. The phone quick screen (artboard Phone).
4. Before the switch: a one-off catch-up of the reading log from Our Library (SPEC section 10, step 8). Clear the hub's own log first, so nothing counts twice.

## Gotchas
- Supabase returns 1,000 rows at most per call. Read with `sb.all`, which checks the total and refuses a partial answer.
- `tools/build-pages.py` rejects `<header>` in `app.html` (it looks for `<head`): use a `div`.
- Every write goes through `save()` and `hub.save`; a new column on a page must also be in the select that loads it, or `upd` refuses.
- Signing out signs out every app in that browser (shared session `jcm-sb-session`).
- cdnjs and Supabase are blocked in cloud sessions: the tests use the npm copy of SheetJS 0.18.5 and the fake.
- `02-migrate.sql` and part 1 of the import clear data: both are locked; don't unlock them.
- `shared.activity` still reads `books.reading_log`. Don't rebuild it over `hub.log` until switch day.
- Owned films, shows and games came across with no format. Tapping a format names that copy instead of adding one.
- The film review changed `entries.rating`, not the viewing's `reads.rating`; `rate()` leaves them apart where they differ.
- `lookup` runs with Verify JWT off: it checks the owner itself (reads `hub.settings` with the caller's own sign-in). After changing it, the owner must paste and deploy it again.
- Add saves the title first, then cast, dates, seasons and tracks in saves of 50. `works.id` is the highest plus one.
- `reads.current` is the page for books and the % for games.
- Deleting a time through deletes its `log` rows first (the database would only unlink them). `opposite()` rejoins them on Undo. More than 48 log rows is refused (`hub.save` takes 50 changes). Books have no delete.
- Don't name anything `history` in `app.html`: it hides the browser's own and breaks the email link sign-in.

## Open questions for the owner
- Lego as a sixth section (not in the schema yet); goal tier colours; shared kit with the Life Hub (SPEC section 11).
- Owner: delete the duplicate "tweaks and fixes" doc.

## Files that matter
- `app.html`: the app (`index.html` is built). `tests/app/`: its tests. `docs/SPEC.md`: the plan. `supabase/01–07`: schema, migration, import, audit, save. `supabase/functions/lookup`: search. `tools/import/`: the archive import. `tests/sql/`: the database tests.

## Start the next session with
> Repo: entertainment-hub. Task: the Wednesday refresh. Size: big change. Done when: details that change update themselves each week, never over my edits, and I can refresh one title by hand. Read CLAUDE.md and HANDOVER.md first, tell me in 5 lines where things stand, and wait for my OK before anything big.
