# Entertainment Hub: handover

Last rewritten: 23 Dec 2026. **Rewrite this file at the end of each session; don't add to the bottom.** Under 800 words. The plan is `docs/SPEC.md`; the look and every page are on the claude.ai canvas "Entertainment Hub sketches"; decisions are in the claude.ai doc "Entertainment Hub: design decisions".

## Where things stand
- **The data is all in.** Supabase (`jcm-apps`, schema `hub`) holds books (migrated from Our Library) and the films, TV, games and albums (imported from the archive sheets). Both are locked (`migrationLocked`, `importLocked`). Our Library is still the live app until the switch (SPEC section 9).
- **No app yet.** Next is build step 3, the shell. `project.json` stage is still Planning; set it to Building when step 3 starts.

## Done in the last stretch (21–23 Dec)
- Step 1 (`01-schema.sql`, `02-migrate.sql`) run and locked: summary clean.
- Step 2: `tools/import/build_import.py` turns the four archive workbooks plus the IMDb ratings export into data parts (personal, never committed) that `supabase/04-import.sql` loads in order. Films get their IMDb id from the export; rows matching one IMDb title are merged; films rated on IMDb but missing from the archive were added as Watched.
- Film rating audit: `05-audit.sql`, then `06-reaudit.sql` moved it to the gentler rule (SPEC section 5). The owner re-rated the 12 flagged films from the Drive sheet "Film rating review"; their "Check rating" tags are cleared.
- Keys for TMDB, Twitch (IGDB), Discogs and setlist.fm are in Supabase function secrets (`TMDB_TOKEN`, `TWITCH_CLIENT_ID`, `TWITCH_CLIENT_SECRET`, `DISCOGS_TOKEN`, `SETLIST_KEY`).
- `tests/sql/migrate.sh`: 106 checks, all passing.

## Decisions the owner has made
- The old sheets are the baseline; where a decision differs from a sheet, the change is intended (21 Dec).
- Archive sheets per section in the owner's Drive folder "Entertainment Hub archive" replace backups in the sheets; the app's Download (SPEC section 8) is the ongoing copy, with a quiet "Last download: X ago" on Home.
- TV tracks the season only; games: Playlist · Playing · Played · DNF, hours as the console's running total.
- Film ratings: the gentler audit rule (23 Dec). Further changes happen in the app, a film at a time.
- Covers from Calibre wait for step 6; the library is on the owner's Mac in Downloads, to be connected with Remote Control then.

## Next steps (in order)
1. **Step 3, the shell** (SPEC section 10): left menu with the five section colours, sign-in, themes, Home, Settings with Download. Follow `control-room/STANDARDS.md`: source `app.html`, `index.html` built by `tools/build-pages.py` from `control-room/templates/tools/` (A1); manifest and icons (A2); shared colour tokens and Roboto (A3); scripts only from cdnjs, pinned (A6); Supabase email-code sign-in with a password option and the shared session key `jcm-sb-session` (A8); works at 390 and 1280 px (A5); tests in the repo (A4). Mock-ups: the canvas artboards Main, Phone and Sections. Download: one spreadsheet, a tab per section in the archive's columns (SheetJS from cdnjs), saved to the device only.
2. Add `https://jcm-book-library.github.io/entertainment-hub/**` to the Supabase Auth redirect URLs (owner) and turn on GitHub Pages for this repo.
3. Step 4: section and title pages. Step 5: `lookup`/Add and the Wednesday `refresh` (Edge Functions using the keys above; films and shows match TMDB by their IMDb id first).

## Gotchas
- `02-migrate.sql` clears the whole hub and part 1 of the import clears all non-book works: both are locked now; don't unlock them once the app is in use.
- `shared.activity` still reads `books.reading_log`. Don't rebuild it over `hub.log` until switch day.
- The Supabase SQL Editor warns about `UPDATE` without `WHERE` when a function updates a temp table: safe.
- The Drive connector and the Sheets connector are signed in to different Google accounts. To read a Drive sheet back, export it to .xlsx: the text view drops blank cells.
- The test needs PostgreSQL 16 at `/usr/lib/postgresql/16/bin`; it prints a harmless `wal_level` warning.

## Open questions for the owner
- Lego as a sixth section (not in the schema yet); goal tier colours; shared kit with the Life Hub (SPEC section 11).
- Owner: delete the duplicate "tweaks and fixes" doc on claude.ai.

## Files that matter
- `docs/SPEC.md`: the plan. `supabase/01–06`: schema, migration, import, audit. `tools/import/`: the archive import. `tests/sql/`: the database tests.

## Start the next session with
> Repo: entertainment-hub. Task: build step 3, the shell (left menu, sign-in, themes, Home, Settings with Download). Size: one stage. Done when: it signs in, shows Home with real counts from `hub`, switches themes and downloads the spreadsheet, at 390 and 1280 px. Read CLAUDE.md and HANDOVER.md first, tell me in 5 lines where things stand, and wait for my OK before anything big.
