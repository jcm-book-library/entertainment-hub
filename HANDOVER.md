# Entertainment Hub: handover

Last rewritten: 23 Dec 2026. **Rewrite this file at the end of each session; don't add to the bottom.** Under 800 words. The plan is `docs/SPEC.md`; the look and every page are on the claude.ai canvas "Entertainment Hub sketches"; decisions are in the claude.ai doc "Entertainment Hub: design decisions".

## Where things stand
- **The data is all in.** Supabase (`jcm-apps`, schema `hub`) holds all five sections, locked (`migrationLocked`, `importLocked`). Our Library is still the live app until the switch (SPEC section 9).
- **Step 3, the shell, is built** (`app.html`): menu, sign-in, four themes, Home, Settings with Download. Tested only against a fake Supabase: **the first real sign-in, counts and download are still to be checked by the owner.**

## Done in the last stretch (23 Dec)
- Home: In progress, Coming up this week, Last 5 finished, Next up (Next 10, one per section in turn), "Last download". Section pages show the header and counts by status only.
- On the phone the menu becomes five section tiles on Home, with a bar at the top (The Hub, Settings).
- Download: section tabs in the archive's columns (Books has its own set), then every `hub` table raw. The only thing the app writes is `settings.lastDownload`.
- Tests: `tests/app/run.sh` (218 checks) and `tests/sql/migrate.sh` (106), all passing.

## Decisions the owner has made
- The old sheets are the baseline; where a decision differs from a sheet, the change is intended (21 Dec).
- Archive sheets per section in the owner's Drive folder "Entertainment Hub archive" replace backups in the sheets; the app's Download (SPEC section 8) is the ongoing copy, with a quiet "Last download: X ago" on Home.
- TV tracks the season only; games: Playlist · Playing · Played · DNF, hours as the console's running total.
- Film ratings: the gentler audit rule (23 Dec). Further changes happen in the app, a film at a time.
- Covers from Calibre wait for step 6; the library is on the owner's Mac in Downloads, to be connected with Remote Control then.

## Next steps (in order)
1. **Owner, to go live:** merge the step 3 pull request; turn on GitHub Pages (main, root); add `https://jcm-book-library.github.io/entertainment-hub/**` to the Supabase Auth redirect URLs; check `hub` is under Exposed schemas (the app says so if not). Then sign in, compare the counts and try Download on the phone and laptop.
2. **Step 4: section and title pages** (SPEC section 4; canvas artboards BooksSection, Films, TVSection, MusicSection, GamesSection, ReadingNow, Title and the title pages), with logging for books, then the phone quick screen (artboard Phone).
3. Step 5: `lookup`/Add and the Wednesday `refresh` (Edge Functions using the keys in Supabase function secrets: `TMDB_TOKEN`, `TWITCH_CLIENT_ID`, `TWITCH_CLIENT_SECRET`, `DISCOGS_TOKEN`, `SETLIST_KEY`; films and shows match TMDB by their IMDb id first).

## Gotchas
- Supabase returns 1,000 rows at most per call. Always read with `sb.all`, which checks the total and refuses a partial answer.
- `tools/build-pages.py` rejects `<header>` in `app.html` (it looks for `<head`): use a `div`.
- Signing out signs out every app in that browser (shared session `jcm-sb-session`).
- cdnjs and Supabase are blocked in cloud sessions: the tests use the npm copy of SheetJS 0.18.5 and the fake.
- `02-migrate.sql` clears the whole hub and part 1 of the import clears all non-book works: both are locked now; don't unlock them once the app is in use.
- `shared.activity` still reads `books.reading_log`. Don't rebuild it over `hub.log` until switch day.
- The Supabase SQL Editor warns about `UPDATE` without `WHERE` when a function updates a temp table: safe.
- The Drive connector and the Sheets connector are signed in to different Google accounts. To read a Drive sheet back, export it to .xlsx: the text view drops blank cells.
- The test needs PostgreSQL 16 at `/usr/lib/postgresql/16/bin`; it prints a harmless `wal_level` warning.

## Open questions for the owner
- Lego as a sixth section (not in the schema yet); goal tier colours; shared kit with the Life Hub (SPEC section 11).
- Owner: delete the duplicate "tweaks and fixes" doc on claude.ai.

## Files that matter
- `app.html`: the app (`index.html` is built). `tests/app/`: its tests. `docs/SPEC.md`: the plan. `supabase/01–06`: schema, migration, import, audit. `tools/import/`: the archive import. `tests/sql/`: the database tests.

## Start the next session with
> Repo: entertainment-hub. Task: build step 4, section and title pages, starting with Books (Reading now and logging). Size: big change. Done when: I can open a section, search it, open a title, change a value and log pages, at 390 and 1280 px. Read CLAUDE.md and HANDOVER.md first, tell me in 5 lines where things stand, and wait for my OK before anything big.
