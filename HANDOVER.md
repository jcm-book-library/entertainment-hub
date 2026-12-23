# Entertainment Hub: handover

Last rewritten: 23 Dec 2026. **Rewrite this file at the end of each session; don't add to the bottom.** Under 800 words. Plan: `docs/SPEC.md`. Look: claude.ai canvas "Entertainment Hub sketches". Decisions: claude.ai doc "Entertainment Hub: design decisions".

## Where things stand
- **The data is all in.** Supabase (`jcm-apps`, schema `hub`) holds all five sections, locked (`migrationLocked`, `importLocked`). Our Library is still the live app until the switch (SPEC section 9).
- **Step 3, the shell, is merged and live** (`app.html`): menu, sign-in, four themes, Home, Settings with Download. Checked by the owner on the real data: all good.
- **Step 4, Books, is built** (pull request to merge): section page, a page per book, logging with Undo. Tested only against the fake and a local Postgres. **Before merging, the owner runs `supabase/07-save.sql` in the SQL Editor;** without it, nothing in Books saves (the app says so).
- **Real reading is still logged in Our Library** until the switch. The hub's log is a copy from 21 Dec.

## Done in the last stretch (23 Dec)
- Books: search, filters, Reading now, Next 10, Recently finished, posters or list; tap a value to change it; copies, tags, loans, each read's dates and ratings.
- `hub.save`: one all-or-nothing save with a "was it still that?" check. It covers every section's tables, so the other four need no new SQL.
- Tests: `tests/app/run.sh` (336 checks) and `tests/sql/migrate.sh` (130), all passing.

## Decisions the owner has made
- The old sheets are the baseline; where a decision differs from a sheet, the change is intended (21 Dec).
- Archive sheets per section in the owner's Drive folder "Entertainment Hub archive" replace backups in the sheets; the app's Download (SPEC section 8) is the ongoing copy, with a quiet "Last download: X ago" on Home.
- TV tracks the season only; games: Playlist · Playing · Played · DNF, hours as the console's running total.
- Film ratings: the gentler audit rule (23 Dec). Further changes happen in the app, a film at a time.
- Covers from Calibre wait for step 6; the library is on the owner's Mac in Downloads, to be connected with Remote Control then.

## Next steps (in order)
1. **Owner:** run `07-save.sql` (it should say Ready), merge, then try Books on the phone and laptop.
2. **Step 4, the rest:** Films, TV, Music and Games on the Books layout (canvas: Films, TVSection, MusicSection, GamesSection, Title, Show, Album, Game), then the phone quick screen (artboard Phone).
3. Step 5: `lookup`/Add and the Wednesday `refresh` (Edge Functions using the keys in Supabase function secrets: `TMDB_TOKEN`, `TWITCH_CLIENT_ID`, `TWITCH_CLIENT_SECRET`, `DISCOGS_TOKEN`, `SETLIST_KEY`; films and shows match TMDB by their IMDb id first).
4. Before the switch: a one-off catch-up of the reading log from Our Library (SPEC section 10, step 8).

## Gotchas
- Supabase returns 1,000 rows at most per call. Always read with `sb.all`, which checks the total and refuses a partial answer.
- `tools/build-pages.py` rejects `<header>` in `app.html` (it looks for `<head`): use a `div`.
- Every write goes through `save()` and `hub.save`; a new column on a page must also be in the select that loads it, or `upd` refuses.
- Signing out signs out every app in that browser (shared session `jcm-sb-session`).
- cdnjs and Supabase are blocked in cloud sessions: the tests use the npm copy of SheetJS 0.18.5 and the fake.
- `02-migrate.sql` clears the whole hub and part 1 of the import clears all non-book works: both are locked now; don't unlock them once the app is in use.
- `shared.activity` still reads `books.reading_log`. Don't rebuild it over `hub.log` until switch day.
- The Supabase SQL Editor warns about `UPDATE` without `WHERE` when a function updates a temp table: safe.
- The Drive connector and the Sheets connector are signed in to different Google accounts. To read a Drive sheet back, export it to .xlsx: the text view drops blank cells.

## Open questions for the owner
- Lego as a sixth section (not in the schema yet); goal tier colours; shared kit with the Life Hub (SPEC section 11).
- Owner: delete the duplicate "tweaks and fixes" doc on claude.ai.

## Files that matter
- `app.html`: the app (`index.html` is built). `tests/app/`: its tests. `docs/SPEC.md`: the plan. `supabase/01–07`: schema, migration, import, audit, save. `tools/import/`: the archive import. `tests/sql/`: the database tests.

## Start the next session with
> Repo: entertainment-hub. Task: step 4 continued, section and title pages for Films, TV, Music and Games on the Books layout. Size: big change. Done when: I can open each section, search it, open a title and change a value, at 390 and 1280 px. Read CLAUDE.md and HANDOVER.md first, tell me in 5 lines where things stand, and wait for my OK before anything big.
