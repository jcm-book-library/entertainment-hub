# Consolidation playbook

How the Entertainment Hub's build step 1 was done (8 Dec 2026), written so the same exercise can be repeated for The Brain and the other apps. Belongs in `control-room/plans/` long term; it's here because that session could only push to this repo.

## Start prompt (copy into a new session, fill in the brackets)

```
Repo: [target repo]. Task: consolidate [source app(s)] into [target], step 1 only:
the new schema, the migration and a check summary, as numbered SQL files in supabase/.
Follow entertainment-hub/docs/CONSOLIDATION-PLAYBOOK.md.
Source schema: [repo]/supabase/[file].sql. Don't touch the source tables.
Size: one stage. Done when: the local Postgres test passes and I have a summary to compare with today's counts.
Read CLAUDE.md and HANDOVER.md first, tell me in 5 lines where things stand, and list the
decisions you need from me before writing SQL.
```

## Before writing anything
- Read the target's `CLAUDE.md`, `HANDOVER.md`, spec and `project.json`, and `control-room` `HOUSE-RULES.md` and `STANDARDS.md`.
- Clone the source repos read-only and read **the source schema and the app code that gives the data meaning**: status words, how ids work, how duplicates or re-reads are grouped, soft deletes, old values the app still reads. The schema alone was not enough: "Re-read" and the wishlist stages only made sense from the app's code and handover.
- Find any shared house code to reuse rather than invent (the seasonal accent came from Proton Seasons' month colours in Our Library).

## Decisions to get from the owner up front
- Whose rows move: owner only (via `shared.owners`) or the family too.
- Shared catalogue or per-person rows (own-rows RLS makes "shared" impossible without extra policies).
- What happens to each source table that has no home in the plan: keep as its own table, fold into notes, or leave behind.
- Status-word mapping (STANDARDS T3 table) and any renamed values (tiers became Next 10 / This year / One day).

## The files
1. `01-schema.sql`: new schema. Every table `row_id`, `user_id default auth.uid()`, `updated_at` with a `touch` trigger, own-rows RLS, live sync, grants to `authenticated` only. Safe to re-run. Ends with a check query.
2. `02-migrate.sql`: one `do $$` block, so it's all or nothing. Header says plainly what it reads, what it replaces and how to lock it. Ends with the summary.
3. `03-check.sql`: the summary on its own, read-only.
4. `tests/sql/migrate.sh`: throwaway Postgres 16 with stand-ins for Supabase (`auth.users`, `auth.uid()`, roles, `supabase_realtime`, `shared.owners`), a fixture copy of the source schema, awkward sample rows, both files run **twice**, PASS/FAIL lines.

## Patterns that worked
- **Only read the source.** The test takes an md5 of the source rows before and after.
- **Re-run = replace.** Delete the owner's rows in the new schema, then copy afresh. A setting (`migrationLocked = true`) stops re-runs once the new app holds real data.
- **Stable ids:** number new ids in the order of the old ids, so a re-run gives the same ids. Keep the old id (`legacy_id`) plus a bookkeeping table mapping old row to new rows.
- **Copy the old app's matching rule exactly**, quirks included, so the counts agree. Write it in SQL, then check it against the app's own JavaScript with node on 20+ awkward inputs (26 of 26 matched here).
- **Nothing silently dropped:** fields with no column go into notes as labelled lines; rows with no home (archive, orphan log entries) come across clearly marked, or are counted in the summary.
- **Check summary with three verdicts:** ✓ must match and does, ⚠ must match and doesn't, info expected to differ with the reason. Compute the source side from the source tables, not from the new ones. Include numbers the owner can see in the old app today (finished this year, pages this year).
- **Migration helpers are SQL Editor only:** revoke execute from `anon` and `authenticated`.
- **Shared feeds wait for switch day:** `shared.activity` kept reading the old log so The Brain didn't lose pages.
- **Update the spec in the same branch** for every decision made while building, plus `HANDOVER.md`, README and the charter's stage.

## Gotchas
- A function that creates a temp table must be `volatile`.
- Temp tables inside the `do` block: `on commit drop`, and drop them first.
- Test scripts with `set -o pipefail` need `|| true` on checks that are expected to fail.
- `lower()` only does ASCII under some collations: strip accents (`normalize(..., NFKD)` and remove combining marks) before lower-casing.
- Owner-only lock lives in `control-room/supabase/owner-only.sql`: add the new schema to `v_schemas` and re-run, and fix the repo in a control-room session.
- Write test expectations from the old app's rules, not from what seems right. Several first-run "failures" were the test being smarter than Our Library.

## Notes for the next ones
- **The Brain** is already on Supabase (schema `brain`, owner-only, reads `shared.activity`). Per the hub spec: Home, Fitness and Paper stay; Upcoming, Family & Friends, Notes and Setup need homes. Start by deciding where each tab goes (a table per destination) before any SQL; a tab moving to another app is a migration like this one.
- **Film Vault, TV Tracker, Music Collection, Game Tracker** join the hub's `works` / `entries` / `reads` / `log` (hub spec step 8). They are still Google Sheets apps, so HOUSE-RULES section 1 applies: read the sheet through a script, never write it, and load a CSV export into a staging table instead of reading `books.*`. Known gaps (STANDARDS section 3): films have no Paused or DNF; albums keep `Owned` in Status, which becomes a copy (T7).
- Album ids start at 1000 and 7000 (T4): keep them as `legacy_id`, not as the new id.
