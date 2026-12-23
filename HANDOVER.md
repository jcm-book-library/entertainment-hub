# Entertainment Hub: handover

Last rewritten: 23 Dec 2026. **Rewrite this file at the end of each session; don't add to the bottom.** Under 800 words. Plan: `docs/SPEC.md`. Look: claude.ai canvas "Entertainment Hub sketches". Decisions: claude.ai doc "Entertainment Hub: design decisions".

## Where things stand
- **The data is all in.** Supabase (`jcm-apps`, schema `hub`) holds all five sections, locked (`migrationLocked`, `importLocked`). Our Library is still the live app until the switch (SPEC section 9).
- **Step 3, the shell, is merged and live** and checked by the owner.
- **Step 4, Books, is merged and live**, and `supabase/07-save.sql` is run. Checked by the owner on the real data: Reading now, opening a book, favourites and logging all work.
- **Real reading is still logged in Our Library** until the switch. The hub's log is a copy from 21 Dec.

## Done in the last stretch (23 Dec)
- Films, TV, Music and Games now have the Books layout, with a page per title where a tap changes a value. **Pull request to merge; no SQL to run.** Tested against the fake and a local Postgres, not yet on the real data.
- Quick actions: Log a viewing, Log a listen, Finish season, Update hours.
- One set of code draws all five sections: `KIND` in `app.html` holds what differs (words, filters, formats), `ABOUT` the fields, `RATE` the scales.
- Tests: `tests/app/run.sh` (525 checks) and `tests/sql/migrate.sh` (138), all passing.

## Decisions the owner has made
- The old sheets are the baseline; where a decision differs from a sheet, the change is intended (21 Dec).
- Archive sheets per section in the owner's Drive folder "Entertainment Hub archive" replace backups in the sheets; the app's Download (SPEC section 8) is the ongoing copy, with a quiet "Last download: X ago" on Home.
- TV tracks the season only; games: Playlist · Playing · Played · DNF, hours as the console's running total.
- Film ratings: the gentler audit rule (23 Dec). Further changes happen in the app, a film at a time.
- Covers from Calibre wait for step 6; the library is on the owner's Mac in Downloads, to be connected with Remote Control then.

## Next steps (in order)
1. **Owner:** merge, then try one title in each section on the phone and laptop.
2. **Step 4, last part:** the phone quick screen (artboard Phone).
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
- The Drive connector and the Sheets connector are signed in to different Google accounts. To read a Drive sheet back, export it to .xlsx: the text view drops blank cells.

- Owned films, shows and games came across with no format. Tapping a format names that copy instead of adding one.
- The film review changed `entries.rating`, not the viewing's `reads.rating`; `rate()` leaves them apart where they differ.
- Don't name anything `history` in `app.html`: it hides the browser's own and breaks the email link sign-in.

## Open questions for the owner
- Lego as a sixth section (not in the schema yet); goal tier colours; shared kit with the Life Hub (SPEC section 11).
- Owner: delete the duplicate "tweaks and fixes" doc on claude.ai.

## Files that matter
- `app.html`: the app (`index.html` is built). `tests/app/`: its tests. `docs/SPEC.md`: the plan. `supabase/01–07`: schema, migration, import, audit, save. `tools/import/`: the archive import. `tests/sql/`: the database tests.

## Start the next session with
> Repo: entertainment-hub. Task: step 4's last part, the phone quick screen (canvas artboard Phone, SPEC section 4). Size: one stage. Done when: on my phone I can do the most common job for each section in a tap or two, then go through to the full section. Read CLAUDE.md and HANDOVER.md first, tell me in 5 lines where things stand, and wait for my OK before anything big.
