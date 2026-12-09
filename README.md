# Entertainment Hub

One app for books, films, TV, music and games: what I own, what I've read, watched or played, and what I want next. It replaces Our Library, Film Vault, TV Tracker, Music Collection and Game Tracker.

Status: planning (building on hold). No app yet (live link to come). The plan is `docs/SPEC.md`.

## Files
| File | What it is |
|---|---|
| `docs/SPEC.md` | The plan: decisions, data model, screens, build order. |
| `supabase/01-schema.sql` | The `hub` schema in Supabase (`jcm-apps`): tables, own-rows RLS, live sync. |
| `supabase/02-migrate.sql` | Copies Our Library (`books.*`) into `hub.*` and prints a check summary. Only reads `books`. |
| `supabase/03-check.sql` | Shows the check summary again. Reads only. |
| `tests/sql/migrate.sh` | Runs 01 and 02 on a throwaway local Postgres 16 with awkward sample rows. |
| `tests/sql/books-schema.sql` | Test fixture: a copy of Our Library's books schema. Never run it in Supabase. |

SQL files are pasted into Supabase's SQL Editor by the owner, in number order. Each is safe to re-run.

## Tests
```bash
bash tests/sql/migrate.sh
```
Needs PostgreSQL 16 binaries in `/usr/lib/postgresql/16/bin`. Prints PASS/FAIL lines, then the summary as the owner would see it.
