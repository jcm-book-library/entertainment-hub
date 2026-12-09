# Handover

Updated 9 Dec 2026.

## Where we are
- **ON HOLD for planning (9 Dec 2026).** No building and nothing run in Supabase until the planning walkthrough is done. Decisions, open questions and parked ideas live in the claude.ai doc "Entertainment Hub: design decisions" (the Life Hub has its own doc, "Life Hub: design decisions").
- Build step 1 (SPEC section 10) is written and tested locally, but parked: the schema, the migration from `books.*` and a check summary. Expect to redo it once the doc settles the data model for all five media.
- SPEC is version 1.1: the accent is seasonal (section 6), and sections 3 and 5 describe the data model as built.

## When the hold lifts: run step 1 in Supabase
1. SQL Editor > New query > paste `supabase/01-schema.sql` > Run. Expect a list of 16 tables, all `rls_on` true.
2. Integrations > Data API > Settings > Exposed schemas: add `hub`.
3. Paste `control-room/supabase/owner-only.sql`, change `array['brain']` to `array['brain', 'hub']` and the email line as usual, Run. (Also needed by step 4: the migration finds your account in `shared.owners`.)
4. New query > paste `supabase/02-migrate.sql` > Run. It shows the check summary.
5. Compare the "Our Library" column with the app today. Every ✓ row matches; look at any ⚠ before going on. "info" rows explain their own differences.
6. Run `supabase/03-check.sql` any time to see the summary again.

## What changed this session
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

## Next steps
1. Planning walkthrough in the design-decisions doc: the other four media, the links to the Life Hub, shared parts.
2. Update `docs/SPEC.md` from the doc, then redo step 1 and run it (above).
3. In a `control-room` session: add `'hub'` to `v_schemas` in `supabase/owner-only.sql` so the repo matches what was run.
4. Build step 2 (shell: sidebar, sign-in, the look with the seasonal accent, Now screen with logging).
5. Still from before: the Calibre Library folder to the Mac, ready for step 5; raise the tier-names `standard` issue in `control-room` (SPEC section 2).

## Gotchas
- `shared.activity` still reads `books.reading_log`. Don't rebuild it over `hub.log` until switch day (SPEC section 9), or The Brain loses new pages.
- The test needs PostgreSQL 16 binaries at `/usr/lib/postgresql/16/bin`. It prints a harmless `wal_level` warning.
- `hub.mig_summary()` makes a temp table, so it's volatile; the app can't call it.
- If Our Library's schema changes before the switch, refresh `tests/sql/books-schema.sql` and re-run the test.

## Open questions
See SPEC section 11 (seasonal accent and sections, family works, Re-read with dates, setting, domain name, The Brain's tabs).
