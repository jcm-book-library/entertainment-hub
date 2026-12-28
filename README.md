# Entertainment Hub

One app for books, films, TV, music and games: what I own, what I've read, watched or played, and what I want next. It replaces Our Library, Film Vault, TV Tracker, Music Collection and Game Tracker.

Live: https://jcm-book-library.github.io/entertainment-hub/ (owner sign-in only). Status: building. Done: menu, sign-in, themes, Home, Download, all five sections (search, a page per title, tap to change, logging), adding a title by search, and a weekly refresh of details and covers. Next: the phone quick screen. The plan is `docs/SPEC.md`.

## Files
| File | What it is |
|---|---|
| `app.html` | The app, and the only source. |
| `index.html` | Built from `app.html` by `python3 tools/build-pages.py`. Never edit it by hand. |
| `manifest.webmanifest`, `icons/` | Home-screen install. The PNGs are drawn from `icons/app-icon.svg`. |
| `docs/SPEC.md` | The plan: decisions, data model, screens, build order. |
| `supabase/01-schema.sql` | The `hub` schema in Supabase (`jcm-apps`): tables, own-rows RLS, live sync. |
| `supabase/02-migrate.sql` | Copies Our Library (`books.*`) into `hub.*` and prints a check summary. Only reads `books`. |
| `supabase/10-switch.sql` | Shows what the switch would bring over from Our Library; `docs/SETUP-SWITCH.md` has the steps. |
| `supabase/03-check.sql` | Shows the check summary again. Reads only. |
| `supabase/07-save.sql` | `hub.save`, the one function the app saves through: all of a change or none. Changes no data itself. |
| `supabase/functions/lookup/` | The search behind Add, as a Supabase Edge Function. Set-up: `docs/SETUP-LOOKUP.md`. |
| `tests/lookup/` | Tests of it, with made-up answers from each source. Run by `tests/app/run.sh`. |
| `supabase/08-refresh.sql` | The weekly refresh: its clock, and what a source may change. Set-up: `docs/SETUP-REFRESH.md`. |
| `tests/app/` | App tests against a fake Supabase with made-up data. |
| `tests/sql/migrate.sh` | Runs every SQL file on a throwaway local Postgres 16 with awkward sample rows. |
| `tests/sql/books-schema.sql` | Test fixture: a copy of Our Library's books schema. Never run it in Supabase. |

SQL files are pasted into Supabase's SQL Editor by the owner, in number order. Each is safe to re-run.

## Tests
```bash
bash tests/app/run.sh
```
Builds `index.html`, then checks the app at 390 and 1280 px (about 30 seconds). Needs Playwright with Chromium; the first run fetches the spreadsheet library from npm. `ONLY=download` runs matching scenarios; `SHOTS=<dir>` saves screenshots.

```bash
bash tests/sql/migrate.sh
```
Needs PostgreSQL 16 binaries in `/usr/lib/postgresql/16/bin`. Prints PASS/FAIL lines, then the summary as the owner would see it.
