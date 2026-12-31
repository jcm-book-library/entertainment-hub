# Entertainment Hub: handover

Last rewritten: 31 Dec 2026. **Rewrite this file at the end of each session; don't add to the bottom.** Under 800 words. Plan: `docs/SPEC.md`. Look and decisions: see `CLAUDE.md`.

## Where things stand
- **The data is all in.** Supabase (`jcm-apps`, schema `hub`) holds all five sections, locked (`migrationLocked`, `importLocked`).
- **Steps 3 and 4 are live** and checked by the owner. `07-save.sql` is run.
- **The switch is done** (28 Dec): only the hub is used.

## The January update (mocked up and approved 30 Dec; SPEC section 11)
Three parts, each its own PR:
1. **Tabs, title pages, the day it was finished: live.** TV's goal counts seasons.
2. **Reading graph, career chart, front strip: live.**
3. **2027 Shortlist, Lists, Bought On, album blurbs: live.** `11-lists.sql` is run (57 titles on the Shortlist).

**How To Watch: live**, films and TV (`12-watch.sql` is run). **Showing On Now** (suggested services): built; the owner pastes `lookup` again (`docs/SETUP-WATCH.md`).

## Decisions the owner has made
- The app's Download (SPEC section 8) is the ongoing backup; the Drive archive sheets are frozen.
- TV tracks the season only; games: Playlist · Playing · Played · DNF, hours as the console's running total.
- Covers from Calibre wait for step 6; the library is on the owner's Mac in Downloads.

## Next steps
1. Ask: do album blurbs arrive (Wikipedia was only tested with a stand-in), and are the old Our Library lists' books right?
2. Ask if Showing On Now names services right (TMDB's real names were only guessed at).
3. About 4 Jan, move `ourlibrary.au` here (SPEC section 9). Only the owner uses Our Library.
4. The phone quick screen (artboard Phone).
5. Calibre covers: needs the owner's Mac on. After the move: the barcode stocktake.
Then: "again", recommendations, "What changed this week", where a copy is kept (shelf or box).

## Gotchas
- Supabase returns 1,000 rows at most per call. Read with `sb.all`, which checks the total and refuses a partial answer.
- `tools/build-pages.py` rejects `<header>` in `app.html` (it looks for `<head`): use a `div`.
- Every write goes through `save()` and `hub.save`; a new column on a page must also be in the select that loads it, or `upd` refuses.
- Signing out signs out every app in that browser (shared session `jcm-sb-session`).
- cdnjs and Supabase are blocked in cloud sessions: the tests use the npm copy of SheetJS 0.18.5 and the fake.
- `02-migrate.sql` and part 1 of the import clear data: both are locked; don't unlock them.
- The switch points `shared.activity` (The Brain) at `hub.log`. Don't run `my-book-library`'s `03-shared.sql` after it: that points it back.
- The film review changed `entries.rating`, not the viewing's `reads.rating`; `rate()` leaves them apart where they differ.
- `lookup` runs with Verify JWT off: it checks the owner itself (reads `hub.settings` with the caller's own sign-in). After changing it, the owner must paste and deploy it again.
- The refresh is a clock in the database (`hub-refresh`, every 5 minutes) that calls `lookup` only when something is due. `lookup` has no database key: a random one made in `hub_private` opens two functions in `public`. What a source may change is decided only in `hub_private.fill_in`.
- Add saves the title first, then cast, dates, seasons and tracks in saves of 50. `works.id` is the highest plus one.
- `ui.tab` is the tab last open in a section: `backTo()` returns there. Home has its own `ui`.
- A Shortlist title's tick is worked out from its finish dates (`linesOf`), never stored; `done_on` is only for hand ticks.
- `reads.current` is the page for books and the % for games.
- Deleting a time through deletes its `log` rows first (the database would only unlink them). `opposite()` rejoins them on Undo. More than 48 log rows is refused (`hub.save` takes 50 changes). A book's reads can't be deleted one by one.
- Deleting a title moves it to `hub.deleted` (`09-delete.sql`), put back from Settings. The catch-up skips books in there.
- A TV special that TMDB files as a film has `tmdb` like `m:123`.
- Don't name anything `history` in `app.html`: it hides the browser's own and breaks the email link sign-in.

## Open questions for the owner
- Lego as a sixth section (not in the schema yet); shared kit with the Life Hub (SPEC section 12). Ideas for later: section 11.

## Files that matter
- `app.html`: the app (`index.html` is built). `tests/app/`: its tests. `docs/SPEC.md`: the plan. `supabase/01–12`: schema to how to watch. `supabase/functions/lookup`: search. `tools/import/`: the archive import. `tests/sql/`: the database tests.

## Start the next session with
> Repo: entertainment-hub. Task: the next step in HANDOVER. Size: medium. Read CLAUDE.md and HANDOVER.md first, tell me in 5 lines where things stand, and wait for my OK before anything big.
