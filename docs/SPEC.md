# Entertainment Hub: spec

Version 1, 8 Dec 2026. Written from the planning chat of 7–8 Dec 2026. Design boards: the "Design directions: Our Library" canvas on claude.ai (boards 7–10 are the agreed direction).

## 1. What it is
- One app for **books, films, TV, music and games**: what I own, what I've read, watched or played, and what I want next.
- It replaces Our Library, Film Vault, TV Tracker, Music Collection and Game Tracker. **Books come first.** The others join one at a time, using the same tables.
- **Our Library stays live and untouched** until the hub does my daily reading log. Then the domain moves across (section 9).
- **Just me for now.** Family sharing comes back after the switch, using the rules in `my-book-library/supabase/04-family.sql`.

## 2. Decisions
| Topic | Decision |
|---|---|
| Build | Fresh app in this repo. Reuse proven parts from Our Library: sign-in, family rules, Insights chart logic, reading card. |
| Data | Supabase only, project `jcm-apps`, new schema `hub`. **No Google Sheet backend.** |
| Backup | One JSON file, refreshed automatically (section 8). |
| Look | "Snug" (board 7): charcoal and brass, no boxes, progress rings, symmetric, Roboto, sidebar (section 6). |
| Editing | No edit mode. Tap a value to change it, and it saves (board 8). |
| Adding | Search first: find, check, place (board 10). |
| Wishlist | Folded into status **Want**. No separate table. |
| Re-reads | Each read keeps its own dates. A small "2×" marker shows in lists. |
| Tiers | Renamed **Next 10 · This year · One day** (was Up next · Soon · Someday). This changes STANDARDS T2: raise a `standard` issue in `control-room`. |
| Themes | Become free tags from a shared list, any number per book. |
| Awards | A trophy marker only, filled automatically where possible. |
| Setting | Kept only if it can be filled automatically (it feeds the Insights map). |
| Rating breakdown | Kept as an optional "rate in depth" step when finishing. Stars are the default. |
| Covers | Priority: my upload or photo, then Calibre, then Open Library (section 7). |

## 3. Data model (schema `hub`)
Every table has `row_id`, `user_id` (default `auth.uid()`), `updated_at` and own-rows RLS, as in `books`.

| Table | One row per | Key columns |
|---|---|---|
| `works` | title (shared catalogue) | `kind` (book, film, tv, album, game), `title`, `creators`, `year`, `type` (Book / Graphic novel / Comic for books), `pages` / `runtime` / `episodes`, `series`, `series_num`, `publisher`, `genre`, `synopsis`, `cover`, `award` (bool), `setting`, ids: `isbn`, `ol_work`, `tmdb`, `igdb`, `mbid`, `calibre_id` |
| `entries` | person × work | `status`, `tier`, `tier_order`, `rating`, `favourite`, `why`, `notes`, `hidden`, `added` |
| `reads` | each time through | `entry`, `started`, `finished`, `rating`, `current` (page, episode or hour) |
| `log` | day × read | `date`, `read`, `amount`, `unit` (pages, episodes, minutes), `logged_at`, `source` |
| `copies` | thing owned | `entry`, `format` (Kobo, PDF, Physical, Blu-ray, Vinyl…), `edition`, `lent_to`, `lent_on` |
| `tags` / `work_tags` | tag, tag × work | the shared theme list, per user |
| `links` | work ↔ work | `type` (series, adaptation, soundtrack, related) |
| `lists` / `list_items` | reading lists | as today, pointing at `works` |
| `quotes`, `contents`, `rating_details`, `settings` | as today | pointing at `works` or `reads` |

- **Statuses:** Want · To read · Reading · Paused · Finished · DNF (+ Removed, recoverable). Want = I don't own it yet. To read = I own it.
- **Tier** applies to To read only: Next 10, This year, One day.
- **Ids:** `works` gets a new number id. The old book id is kept in `legacy_id` for the migration and for `shared.activity`.
- `shared.activity` is rebuilt over `hub.log`, so The Brain keeps getting pages.

## 4. Screens (books first)
- **Now:** reading cards (ring, pages to go, average a day, approx finish, 14-day bars, On page → Log), the month's numbers, Next 10, quote of the day. Insights that show **what changed** (records, unusual weeks, this month against the same month last year) rather than slow running totals.
- **Library** (board 9):
  - Views: **List** (default), **Authors**, **Series**. Status tabs with counts.
  - Hovering (or tapping on a phone) opens a preview: bigger cover, tags, facts line, author link, and the series strip with "Next up".
  - No series? Show "More by [author]". None of those either? Show "Similar by tags".
- **Book page** (board 8): left is "Your book" (status row, progress and Log, rating, reads, copies, tags, why, notes). Right is "About this book" (auto-filled, cover, Refresh details). Rare actions go along the bottom.
- **Add** (board 10): (1) search my Calibre data, then Open Library, and flag anything already in the hub; (2) pick a cover, with details pre-filled; (3) choose status, tier, copies and tags, then Add. Manual entry when neither source has it.
- **Next up:** the To read tiers and Want, with Inbox / Download / Buy / Borrow stages on Want.
- **Insights:** carried over (chapters, every chart answers a question, "?" explains it).

## 5. Fields: what changed
| Old (`books.books`) | New |
|---|---|
| `theme1–3` | tags |
| `tier`, `up_next_order` | `entries.tier`, `tier_order` (renamed values) |
| `start_date`, `finish_date`, `current_page` | `reads` |
| `copies`, `loaned`, `loanee` | `copies` rows |
| `awards` | `works.award` (trophy) |
| `triaged` | dropped unless missed |
| Wishlist and its archive | entries with status Want, plus stage and notes |
| One row per re-read | one work and entry, several reads |

## 6. Look
- **Base:** charcoal `#161718`, sidebar `#0f1011`, rules `#2e3033`, text `#ececec`, muted `#a9abaf`.
- **Section accents:** Books brass `#c9a35a`, Film `#d07a6e`, TV `#8aa7c4`, Music `#7fb397`, Games `#d9925a`. Same layout everywhere; only the accent changes.
- **Type:** Roboto. Big light numbers (300), bold headings (900).
- **Shapes:** no boxed cards. Thin rules, and a 4 px accent bar on top of each section. Progress rings and spark bars carried over.
- **Behaviour:** symmetric layouts, a sidebar, a back-to-top button, works at 390 px and 1280 px.
- **Later:**
  - Per-account themes (family members pick a skin; Dad would like "Reading room", board 4).
  - Seasonal colour rotation.
- Section background pictures (books, records) are replaced by the shared base. Any texture is the same in every section.

## 7. Sources
- **Open Library:** search, details and covers. No key needed.
- **Calibre:** about 1,700 Kobo books, with hand-made covers.
  - The library is on the old PC. The **Calibre Library folder** (it holds `metadata.db` and each book's `cover.jpg`) needs copying to the Mac.
  - A one-off script reads that folder, matches books to works **by title + author**, and uploads covers to Supabase Storage. It also fills pages, series and publisher where they're missing.
  - ISBNs were cleared in Calibre because they were mixed with Amazon codes, so matching relies on title and author. The script lists anything it couldn't match, for me to check.
  - Re-run it now and then for new books. The app can't reach Calibre on my computer directly.
- **Upload or photo:** any book's cover, from a file or the phone camera. Stored in Supabase Storage.
- **Later:** TMDB (films, TV), IGDB (games), MusicBrainz or Discogs (music). Store their ids on `works`.

## 8. Backup
- A JSON snapshot of every `hub` table (plus a CSV per table if wanted), written automatically **to my Google Drive** once a week when I open the app, using the existing Google sign-in.
- One file, overwritten each time, plus the previous one kept. **Never in GitHub:** the repos are public.

## 9. Infrastructure and switch-over
- **Supabase:** same project and sign-in, so nothing changes for me. Steps:
  - Add schema `hub` (numbered SQL files in `supabase/`, pasted into the SQL Editor).
  - Add `hub` to Exposed schemas.
  - Add the build address `https://jcm-book-library.github.io/entertainment-hub/**` to the Auth redirect URLs.
  - Put `hub` on the owner-only list until family returns.
- **Migration:** a SQL file copies `books.*` into `hub.*` and reshapes it (section 5). It leaves `books` as it is and prints a check summary (works, reads, tags, log rows). It's re-runnable until the switch.
- **Domain `ourlibrary.au`:** stays on GitHub Pages, so the DNS at VentraIP doesn't change. On switch day:
  - Remove `CNAME` from `my-book-library`.
  - Add it to this repo and set the custom domain in this repo's Pages settings.
  - Expect a few minutes' gap while the certificate is reissued.
  - Supabase's redirect URL and the Resend sender `hello@ourlibrary.au` keep working.
- **Old app:** stays at its github.io address, read-only, for a month, then it's archived.

## 10. Build order
1. **Schema and migration:** SQL files, and check the summary against today's counts.
2. **Shell:** sidebar, sign-in, the look, the Now screen with logging.
3. **Library:** List, Authors, Series, the preview, and the book page.
4. **Add flow** with Open Library, and manual entry.
5. **Calibre script and covers.**
6. **Backup to Drive**, then use both apps side by side for a week, then **switch the domain**.
7. **Family:** StoryGraph and Goodreads import, the sister trial, the rest of the family.
8. **Film** (Film Vault retires), then TV, Music, Games.

## 11. Open questions
- Tags: start the shared list from my current `theme1–3` values, then tidy it?
- `setting`: worth an automatic source, or drop it?
- Name on the domain: keep `ourlibrary.au` when it holds more than books?
- The Brain: its Home, Fitness and Paper stay. Its other tabs (Upcoming, Family & Friends, Notes, Setup) need homes. That's a separate plan.
