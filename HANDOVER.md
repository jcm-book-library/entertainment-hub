# Handover

Updated 23 Dec 2026 (steps 1 and 2 run and locked).

## Where we are
- **Step 1 is live (21 Dec 2026).** `01-schema.sql`, `owner-only.sql` (with `hub`) and `02-migrate.sql` were run in Supabase. The summary was clean: every ✓ row matched, no ⚠, and the info rows were as expected. **`migrationLocked = true` is set**, so `02` will refuse to run again.
- Pages logged in 2026 equal the all-time figure, which fits logging only having started this year.
- SPEC 2.0 (21 Dec) matches the design doc ("Entertainment Hub: design decisions").
- The archive sheets for films, TV, games and music are in the owner's Drive folder "Entertainment Hub archive" (SPEC section 2).

## Step 1 as it was run (for reference)
1. SQL Editor > New query > paste `supabase/01-schema.sql` > Run. Expect a list of 28 tables, all `rls_on` true.
2. Integrations > Data API > Settings > Exposed schemas: add `hub`.
3. Paste `control-room/supabase/owner-only.sql` (it already lists `'hub'`), set the email line in the editor only, Run.
4. New query > paste `supabase/02-migrate.sql` > Run. It shows the check summary.
5. Compare the "Our Library" column. Every ✓ row matches; look at any ⚠ before going on.
6. Lock it (new query): the `migrationLocked` insert at the top of `02`.
7. Run `supabase/03-check.sql` any time to see the summary again.

## What changed on 21 Dec
- `01-schema.sql` for all five sections. New columns on `works` (release state, where to find it, show state, studio, label, budget, IMDb and critic scores, hours to beat, Discogs, `locked` for hand edits), `entries` (hooked, from memory, old rating for the audit, can't find it, favourite date, recommended by, buy link), `reads` (also a viewing, a season watched or a playthrough: season, close DNF/Binged/Steady, how watched, console, hours) and `copies` (box sets, barcode, pressing, value, wanted upgrade, to sell). `works.setting` dropped.
- New tables: `people`, `credits`, `person_links`, `seasons`, `release_dates`, `awards`, `tracks`, `gigs`, `gig_acts`, `characters`, `goals`, `sets`. `series` gains `wiki`.
- Statuses per kind, checked by a trigger (`hub.check_status`): book Want/To read/Reading/Paused/Finished/DNF; film Watchlist/Watched/DNF; tv Watchlist/Watching/Paused/Finished/DNF; album Want/To listen/Listened; game Playlist/Playing/Played/DNF; Removed for all.
- `02-migrate.sql`: setting no longer copied; clears the new tables too. `tests/sql/migrate.sh`: 59 checks (11 new for the other sections).

## What changed on 9 Dec
- `supabase/01-schema.sql`: 16 tables (`works`, `entries`, `reads`, `log`, `copies`, `tags`, `work_tags`, `links`, `lists`, `list_items`, `quotes`, `contents`, `rating_details`, `settings`, `series`, `legacy_books`), own-rows RLS, live sync, and the matching keys `hub.title_key`, `hub.author_key`, `hub.work_key`.
- `supabase/02-migrate.sql`: the migration, plus `hub.mig_summary()` (34 checks). Migration helpers are SQL Editor only (no grants to the app).
- `supabase/03-check.sql`: the summary on its own.
- `tests/sql/migrate.sh` (48 checks) and `tests/sql/books-schema.sql` (a copy of Our Library's schema at `my-book-library` commit `8eded2d`, as a fixture).
- SPEC 1.1, README. `project.json` stage is back to Planning while on hold.

## Decisions made while building (all in SPEC)
- **Same book = same title + first author**, using Our Library's exact `readKey` rule. The SQL keys were checked against Our Library's JavaScript on 26 awkward names (initials, "Last, First", accents, Jr, particles, "and", slashes): all identical. Because it copies the old rule, "Glass Archive, The" and "The Glass Archive" are still two books, and "Tolkien" is not "J.R.R. Tolkien".
- **Re-run = replace.** Each run deletes the owner's hub rows and copies afresh. Lock with the setting `migrationLocked = true` (the SQL is at the top of 02) once the hub holds real data.
- **Owner only.** Only the account in `shared.owners` is copied.
- **Work ids** are numbered in order of the lowest old book id, so a re-run gives the same ids.
- **Statuses:** Re-read with a finish date is a finished read; started, not finished is Reading; not started is a planned re-read (To read). A TBR row with pages logged gets a Paused read, so no pages lose their book.
- **Wishlist** extras go into notes as labelled lines; items already in the library are skipped. **Archive:** only items that never reached the library, as Removed.
- **Extra columns and tables** not in SPEC 1.0, added so nothing is lost: `works.form`, `entries.stage`, `reads.status`, `log.reached`, `log.minutes`, `copies.lent`, `series`, `legacy_books`.
- **Works are per person** for now (SPEC said "shared catalogue"; own-rows RLS made that impossible). Open question for step 7.
- **Accent:** Proton Seasons month colours, anchored on the 15th, blended daily in OKLCH, never jumping. Per-section accents are an open question.

## Step 2: the other four (run 23 Dec: no errors, audit applied, importLocked set)
1. New query > paste `supabase/04-import.sql` > Run (makes the loader only).
2. Make the data parts: `python3 tools/import/build_import.py --films ... --tv ... --games ... --music ... --imdb ratings.csv --out import-data.sql` (the archive sheets as .xlsx and the IMDb export; output is personal, never committed). It prints a report: IMDb matches, merged rows, and films rated on IMDb that aren't in the archive.
3. Paste each part in order (`import-data-1-of-N.sql` ...) > Run. Every row should be ✓; the last part says "All parts are in".
4. `supabase/05-audit.sql` shows the rating audit preview; `select * from hub.rating_audit(true);` applies it once.
5. Lock: the `importLocked` insert at the top of `04`.
- Tested on the real archive (22 Dec) in local Postgres: every check ✓, about 95% of films carry an IMDb id, and the audit flags about 5% of the films it changes.

## Film ratings (23 Dec)
- The first audit rule was too harsh (22% of films at 2 or 3, almost none at 8). `06-reaudit.sql` moves the hub onto the gentler rule and merges Marie Antoinette, which the IMDb step added twice (archive 2004 vs IMDb 2006; the generator now matches the same title up to 3 years apart).
- Review done 23 Dec: the owner re-rated the 12 flagged films in the sheet "Film rating review" (Drive archive folder); a one-off SQL file (personal, not in the repo) set them and cleared their "Check rating" tags. Further changes happen in the app later. To read a sheet back, export it to .xlsx through Drive: the text view drops blank cells.

## Next steps
1. Build step 3, the shell (SPEC section 10), then the refresh function that fills in details from TMDB/IGDB.
2. Step 6 (covers): the Calibre Library is on the Mac in Downloads; connect it to the session with Remote Control then. Keys for TMDB, Twitch, Discogs and setlist.fm are in Supabase secrets.
3. Owner: delete the duplicate "tweaks and fixes" doc on claude.ai

## Gotchas
- `shared.activity` still reads `books.reading_log`. Don't rebuild it over `hub.log` until switch day (SPEC section 9), or The Brain loses new pages.
- The test needs PostgreSQL 16 binaries at `/usr/lib/postgresql/16/bin`. It prints a harmless `wal_level` warning.
- `hub.mig_summary()` makes a temp table, so it's volatile; the app can't call it.
- If Our Library's schema changes before the switch, refresh `tests/sql/books-schema.sql` and re-run the test.

## Open questions
See SPEC section 11 (seasonal accent and sections, family works, Re-read with dates, setting, domain name, The Brain's tabs).
