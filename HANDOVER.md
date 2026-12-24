# Entertainment Hub: handover

Last rewritten: 24 Dec 2026. **Rewrite this file at the end of each session; don't add to the bottom.** Under 800 words. Plan: `docs/SPEC.md`. Look: claude.ai canvas "Entertainment Hub sketches". Decisions: claude.ai doc "Entertainment Hub: design decisions".

## Where things stand
- **The data is all in.** Supabase (`jcm-apps`, schema `hub`) holds all five sections, locked (`migrationLocked`, `importLocked`). Our Library is still the live app until the switch (SPEC section 9).
- **Steps 3 and 4 are live** and checked by the owner on the real data: the shell, and all five sections with a page per title. `07-save.sql` is run.
- **Real reading is still logged in Our Library** until the switch. The hub's log is a copy from 21 Dec.

## Done in the last stretch (23–24 Dec)
- Films, TV, Music and Games now have the Books layout, with a page per title where a tap changes a value.
- Quick actions: Log a viewing, Log a listen, Finish season, Update hours.
- One set of code draws all five sections: `KIND` in `app.html` holds what differs (words, filters, formats), `ABOUT` the fields, `RATE` the scales.
- Tests: `tests/app/run.sh` (525), `tests/sql/migrate.sh` (138), all pass.

## Decisions the owner has made
- The old sheets are the baseline; where a decision differs from a sheet, the change is intended (21 Dec).
- Archive sheets per section in the owner's Drive folder "Entertainment Hub archive" replace backups in the sheets; the app's Download (SPEC section 8) is the ongoing copy, with a quiet "Last download: X ago" on Home.
- TV tracks the season only; games: Playlist · Playing · Played · DNF, hours as the console's running total.
- Film ratings: the gentler audit rule (23 Dec). Further changes happen in the app, a film at a time.
- Covers from Calibre wait for step 6; the library is on the owner's Mac in Downloads, to be connected with Remote Control then.

## Next steps (in order)
1. **Fixes, first:** a game's progress is a % the owner types (24 Dec); no %, no ring. Hours stay a plain number beside story and full completion times. `reads.current` is free for games, so no SQL. Also: a way to delete a viewing, listen, season or playthrough logged by mistake, with Undo.
2. **Step 5, Add** (chosen ahead of the phone screen, 24 Dec): the `lookup` Edge Function, then Add for all five sections. Keys in Supabase function secrets: `TMDB_TOKEN`, `TWITCH_CLIENT_ID`, `TWITCH_CLIENT_SECRET`, `DISCOGS_TOKEN`, `SETLIST_KEY`. The owner needs exact click-by-click steps to deploy it.
3. The Wednesday `refresh`: films and shows match TMDB by IMDb id first; never overwrite `locked` details (the owner filled in GTA 6 by hand).
4. The phone quick screen (artboard Phone).
5. Before the switch: a one-off catch-up of the reading log from Our Library (SPEC section 10, step 8). The owner logs pages in both apps: clear the hub's first, so nothing counts twice.

## Gotchas
- Supabase returns 1,000 rows at most per call. Always read with `sb.all`, which checks the total and refuses a partial answer.
- `tools/build-pages.py` rejects `<header>` in `app.html` (it looks for `<head`): use a `div`.
- Every write goes through `save()` and `hub.save`; a new column on a page must also be in the select that loads it, or `upd` refuses.
- Signing out signs out every app in that browser (shared session `jcm-sb-session`).
- cdnjs and Supabase are blocked in cloud sessions: the tests use the npm copy of SheetJS 0.18.5 and the fake.
- `02-migrate.sql` and part 1 of the import clear data: both are locked; don't unlock them.
- `shared.activity` still reads `books.reading_log`. Don't rebuild it over `hub.log` until switch day.

- Owned films, shows and games came across with no format. Tapping a format names that copy instead of adding one.
- The film review changed `entries.rating`, not the viewing's `reads.rating`; `rate()` leaves them apart where they differ.
- Don't name anything `history` in `app.html`: it hides the browser's own and breaks the email link sign-in.

## Open questions for the owner
- Lego as a sixth section (not in the schema yet); goal tier colours; shared kit with the Life Hub (SPEC section 11).
- Owner: delete the duplicate "tweaks and fixes" doc on claude.ai.

## Files that matter
- `app.html`: the app (`index.html` is built). `tests/app/`: its tests. `docs/SPEC.md`: the plan. `supabase/01–07`: schema, migration, import, audit, save. `tools/import/`: the archive import. `tests/sql/`: the database tests.

## Start the next session with
> Repo: entertainment-hub. Task: two fixes (game progress as a % I type; delete a viewing, listen, season or playthrough), then step 5's Add. Size: big change. Done when: I can set a game's %, delete a wrong entry, and add a title to each section by searching and picking the match. Read CLAUDE.md and HANDOVER.md first, tell me in 5 lines where things stand, and wait for my OK before anything big.
