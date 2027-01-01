# Entertainment Hub: spec

Version 2.0, 21 Dec 2026. Rewritten from the planning walkthrough (9–21 Dec), whose record is the claude.ai doc "Entertainment Hub: design decisions" (Plan tab). Where this spec and that doc differ, the doc is newer: bring the change here by pull request. Mockups of every page are on the claude.ai canvas "Entertainment Hub sketches".

## 1. What it is
- One app for **books, films, TV, music and games**: what I own, what I've read, watched, listened to or played, and what I want next.
- It replaces Our Library, Film Vault, TV Tracker, Music Collection and Game Tracker. All five are planned now, so none is bolted on later. **Lego** is planned as a sixth section (section 12).
- **Nothing starts again.** Every section already has its backlog (about 2,300 films). The work is filling in details automatically.
- **Our Library stays live and untouched** until the hub does my daily reading log. Then the domain moves across (section 9).
- **Just me for now.** The data leaves room for more people (shared works and copies, per-person status, ratings and logs), but nobody is added for at least six months.

## 2. Decisions
| Topic | Decision |
|---|---|
| Data | Supabase only, project `jcm-apps`, schema `hub`. **No Google Sheet backend.** |
| Old sheets | Read only. Where a decision here differs from an old sheet's layout, the change is on purpose. |
| Archive | One clean Google Sheet per section (Films, TV, Games, Music) in the Drive folder "Entertainment Hub archive", made 21 Dec in the agreed layout. Frozen: a record and a place to make lists, not a fallback. |
| Download | A Download button in Settings: one spreadsheet, a tab per section, the same columns as the archive. A quiet "Last download: 3 months ago" in a corner of Home. **No automatic backups.** |
| Editing | No edit mode. Tap a value to change it, and it saves. |
| Adding | Search first: find, check, place. |
| Wishlist | Folded into the status Want. |
| Re-reads | Each read, viewing, season or playthrough keeps its own dates. |
| Tiers | **Next 10 · This year · One day** (was Up next · Soon · Someday). Changes STANDARDS T2: raise a `standard` issue in `control-room`. |
| Themes (tags) | Free tags from a shared list, any number per work. |
| Awards | Books: a trophy marker. Films: nominations and wins (Oscars first). |
| Setting | Dropped. Instead, **where the author is from** is a Books Insights stat. |
| Ratings | Each section has its own scale (section 3). Stars by default for books, with an optional "rate in depth" step. |
| Streaks | Only the reading streak, kept small on the Books side. No others. |
| Goals | A yearly goal per section, set on a Goals screen. The daily target is worked out, and days are coloured by how much was done, never by failure. |
| Covers | My upload or photo, then Calibre, then the section's source. |
| Hubs | The Entertainment Hub, Life Hub and a coming Sports Hub share a structure and basic look, with separate code. Each looks subtly different. |
| Life Hub links | Nice to have, never needed, never slowing either app. Money: one way ("Want to buy" sends title and rough cost; owned is marked here by hand). Calendar: releases, the next in a series and gigs as single days; festivals as banners. People: "Lent to" and "Recommended by" link to Family & Friends. |
| Domain | Keep `ourlibrary.au`. |

## 3. Data model (schema `hub`)
Every table has `row_id`, `user_id` (default `auth.uid()`), `updated_at` and own-rows RLS. SQL: `supabase/01-schema.sql` (28 tables).

Four layers:
- **Work** (`works`): one title. Facts, mostly filled in from the sources. `kind` is book, film, tv, album or game. A detail changed by hand is listed in `locked`, and the refresh never overwrites it.
- **My entry** (`entries`): me and one work. Status, tier, rating, why, notes, favourite, recommended by, buy link.
- **Each time through** (`reads`): a read, a viewing, a season watched or a playthrough, each with its own dates.
- **Copies** (`copies`, `sets`): things I own, or an upgrade I want. One box set covers several titles.

| Table | One row per | Holds |
|---|---|---|
| `works` | title | title, creators line, year, release date, **release state** (In development · Announced · Coming soon · Out · Cancelled), where to find it, pages / runtime / episodes, show state and next air date (TV), series, publisher, studio, label, genre, synopsis, cover, based on, budget, IMDb and critic scores, hours to beat (main, completionist, how many players), vinyl exists, source ids (ISBN, Open Library, TMDB, IMDb, IGDB, MusicBrainz, Discogs, Calibre), `locked`, `legacy_id` |
| `entries` | me × work | status, tier and order, Want stage, rating, hooked (games), from memory, old rating and when it was rated (the film audit), can't find it, favourite and when, why, recommended by, buy link and shop, notes, added |
| `reads` | each time through | status, started, finished, rating, page reached (books), season and how it closed (TV: DNF · Binged · Steady), how watched (Plex, a streaming service, cinema, plane, disc), console, completionist and hours (games, the console's running total) |
| `log` | entry in time | books: pages; TV: the old episode log (history); games: hours |
| `copies`, `sets` | thing owned | format, edition, console, seasons held, set, barcode, pressing, catalogue number, Discogs release, value and when, wanted, to sell, bundle, lent to and when |
| `people`, `credits`, `person_links` | person or band | authors (with their country), cast and crew, artists and bands (origin, followed, want to see live and why); who did what on a work; band members |
| `seasons` | TV season | episodes, episode length, premiere, finale, online rating |
| `release_dates` | date per kind | Australian cinema, digital and disc dates; per-platform game dates; year only when that's all there is |
| `awards` | nomination | award, category, year, won, person |
| `tracks` | album track | so setlists can lead back to albums |
| `gigs`, `gig_acts` | gig, act on the bill | date (or dates), venue, city, setlist.fm id, playlist link, notes; headliner, order, set time, tour, setlist |
| `characters` | character in a series | who, related to, faction, first book, fate (never filled in automatically: spoilers) |
| `goals` | section × year | target and unit |
| `tags`, `work_tags`, `links`, `lists`, `list_items`, `quotes`, `contents`, `rating_details`, `settings`, `series` | as in Our Library | `links`: series, adaptation, soundtrack, related; `series` gains a wiki link |
| `legacy_books` | old `books.books` row | migration bookkeeping; dropped after the switch |

**Statuses per section** (checked by `hub.check_status`; Removed, recoverable, in all):

| Section | Statuses |
|---|---|
| Books | Want · To read · Reading · Paused · Finished · DNF |
| Films | Watchlist · Watched · DNF |
| TV | Watchlist · Watching · Paused · Finished · DNF |
| Music | Want · To listen · Listened (owning one is a copy) |
| Games | Playlist · Playing · Played · DNF (Played means finished) |

Where a title is in its life (coming soon, out, where to find it) is the release state, shown as a small tag, not a status.

**Rating scales**, each stored on its own scale and never converted: books out of 5 (half points), films out of 10, TV out of 10 with decimals (suggested from season ratings), music out of 10 (half points), games out of 100. Hooked sits beside a game's score.

- **TV** tracks only the season I'm on, not the episode: the player keeps track.
- **Ids:** `works.id` is the number the app shows (highest + 1). `legacy_id` is where it came from: the lowest old book id, or the old sheet's id for the other sections.
- **Same book** means the same title and first author, by Our Library's re-read rule. `hub.title_key`, `hub.author_key` and `hub.work_key` are that rule in SQL.
- **Works are per person for now.** A shared catalogue can come with family.

## 4. Screens
Every page is mocked up on the "Entertainment Hub sketches" canvas.
- **Home:** a summary across all five. A fixed top (what I'm in the middle of, what's coming up this week), then three modules picked fresh each day from a pool (last finished, next up, on this day, a gem from the collection, a soundtrack pairing and more).
- **Section pages:** (changed 31 Dec: each has tabs, see the January update in section 11.) First built as one flat layout for all five, no tab menu inside. Header (colour, date, emblem), one toolbar (search, filters, Add), the watchlist or next up, recently finished, then everything (about 24, Show more). Posters by default, List for reading through words.
- **Books, Reading now:** every current book on one compact line: ring with %, title, author, series position, page X of Y, pages to go, average a day, approximate finish, 14 days of bars, and an On page box with Log.
- **Logging pages:** type the page reached and tap Log. A lower page corrects the last entry, or just moves the page when it goes back further; never negative pages. The last page offers Finished with a rating. Average a day and finish date follow Our Library's rule (pages reached over days since started, last 14 days for a longer read).
- **Saving:** every change goes through `hub.save` (`supabase/07-save.sql`): all or nothing, refused if the value changed on another device, with Undo.
- **Quick actions:** films, Log a viewing (date, how, rating); music, Log a listen; TV, Finish season (Binged or Steady, a score, then start the next, pause, or show finished); games, the console's total hours, and progress as a % I type (24 Dec: hours say nothing about how far through a game is). Each time through is its own line, and one logged by mistake can be deleted (not a book's reads). If the status rested on it, the app asks what the status should be.
- **My rating and a viewing's rating** move together, except where they already differ (the film rating review), when each is changed on its own. A show's score is separate from its seasons'; their average is offered.
- **Title page:** left is mine (status, progress, rating, each time through, copies, tags, why, notes); right is about the title (filled in, cover, Refresh details). A film shows its soundtrack album beside it with both ratings (later, with gigs, Want to see live and Wednesday listening).
- **Add** (24 Dec): find it, check it, place it, on one page per section (`#/films/add`). Search, pick the match, pick a cover and fix any detail (a fixed one is `locked`), then status, plan, copies and tags (suggested from the same series or person). What's already in the hub is marked and can't be added twice: known by its id in the source, or by name with the year or author. Something removed comes back with what it had. Type it in when nothing matches. Undo takes it all out again. Uploading a cover comes with step 6, barcode scanning with the stocktake.
- **Insights:** one page per section, three General and three My library questions each, every chart opening with a question and a takeaway. An insight stays hidden until there's enough data.
- **Goals:** each section's yearly goal and the worked-out daily or weekly target.
  - **Today's target** (books): the pages left to reach the goal over the days left, so it moves with me; never more than half as much again as an even share. A typical book is the average of what I've finished this year and of my Next 10. The days are coloured by the even share, so past days don't change colour.
  - **Where the author is from** waits: the hub doesn't hold it yet.
- **Gigs, Want to see live, Coming up:** in Music. "What changed this week" on Thursday morning, from the refresh.
- **Phone quick screen:** a simple screen for the most common job per section, then tap past it for the full section. Match the Life Hub's version.

## 5. Moving the data across
- **Books:** `supabase/02-migrate.sql` copies the owner's `books.*` rows into `hub.*` and reshapes them (rows with the same title and first author become one work with several reads; themes become tags; copies, loans and the wishlist fold in; setting is dropped). It **clears the whole hub** each run, so it runs first and is locked (`migrationLocked = true`) before anything else comes in. `03-check.sql` shows its check summary again.
- **Films, TV, games and music:** a one-off import from the archive sheets, after the Books migration is locked, plus films rated on IMDb that the archive never had (Watched, with the IMDb rating and date). `tools/import/build_import.py` reads the four archive workbooks and the IMDb ratings export and writes the data in parts of about 250 KB (personal data, never committed); `supabase/04-import.sql` loads them in order (part 1 replaces the last import; books are never touched). Films and shows are given their IMDb id from the export (exact title and year, then a close title in the same year); the first refresh looks them up on TMDB by that id, and the rest by title and year, with a "pick the right one" queue. Two archive rows that match one IMDb title are merged like the other duplicates.
- **Film rating audit:** `supabase/05-audit.sql` previews, then applies with `hub.rating_audit(true)`, once. Flagged films get the tag "Check rating".
- **Already done in the archive:** statuses mapped to the new ones, dates turned into real dates, format split from ownership (music), Next Up to the Next 10 tier, Unavailable to Can't find it, Coming Soon to a release state, game ratings × 10, duplicate film rows (2026 rewatches) merged with the older rating kept as Old rating.
- **Film rating audit:** leave 9s, 10s and ratings from about Dec 2025 on. Older ones, by the gentler rule (23 Dec; the first rule, old − 2, pushed too many films to 2 and 3 and emptied 8): old 1–3 stay · 4 → 3 · 5 → 4 · 6 → 5 (4 if IMDb under 6) · 7 → 5 (6 if IMDb 7+) · 8 → 6 (7 if IMDb 7+, 8 if IMDb 7.8+). Flag strong disagreements (4+ from IMDb, or no IMDb score) for a one-tap check. `06-reaudit.sql` moved the first run onto this rule.
- **New ways of logging start after the move.** Old data goes across first.

## 6. Look
- **Snug base:** dark main area, lighter left menu, Roboto (big light numbers, bold headings), no boxed cards (an invisible grid, spacing and thin lines), progress rings, symmetric. Works at 390 px and 1280 px.
- **Feel:** a bit glitzy compared with the Life Hub: cover art, colour, themes and small motion on the same base.
- **Section colours:** Books green, Films blue, TV magenta, Music purple, Games yellow. Each shows in the left menu and lightly tints its section. Home and the phone screen are neutral (links light grey with an underline). Charts use deeper shades that pass contrast and colour-blind checks: Books `#45a866`, Games `#b8962e`, Films `#4a92d6`, TV `#d9508f`, Music `#9a6fe0`; comparison lines are a light grey `#c3c8d1`, dashed or hollow.
- **Emblems:** a small drawing at the top right of each section (book, film camera, TV, record, controller).
- **Themes:** ready-made looks to pick from, each setting text, background, buttons and highlights. **No seasonal or monthly accent.** A custom theme is on the Shiny list.
- **Buttons:** dark grey with light writing, all one size. Hooked is an outline tag.
- **Low pressure:** no failure colours anywhere. A day with nothing done stays plain.

## 7. Sources and the weekly refresh
| Section | Source | Key | Fills in |
|---|---|---|---|
| Books | Open Library, then Google Books; Calibre for covers | No (Google Books: optional) | title, author, year, pages, cover, series |
| Films | TMDB | Free | synopsis, poster, runtime, genres, credits, budget, Australian release dates, IMDb id |
| TV | TMDB | Same key | seasons, episodes per season, episode length, next air date, returning or ended, network |
| Games | IGDB | Free (Twitch) | platforms, dates per platform, studio, state, hours to beat |
| Music | MusicBrainz, Cover Art Archive | No | album, artist, year, tracks, cover, vinyl edition |
| Vinyl | Discogs | Free token | pressings, catalogue numbers, value, barcode lookup |
| Gigs | setlist.fm | Free | venue, tour, setlist |

- **One front door:** the app asks one Supabase function, `lookup`, which answers in the same shape for every section. The app never talks to the sources itself. It only reads, and answers only the owner. Set-up: `docs/SETUP-LOOKUP.md`.
- **Keys stay in Supabase function secrets,** typed in by me. Never the repo, a chat or the browser.
- **The weekly refresh** (24 Dec): a clock in the database (`supabase/08-refresh.sql`) asks `lookup` to check what's due, in small batches. First everything already in the hub, once, for its cover and details. Then each Wednesday what can still change: shows not ended; films, games and albums not out; films in their first six months. Books aren't part of it. Set-up: `docs/SETUP-REFRESH.md`.
- **What it may change:** my edits (`locked`) never. Empty details are filled. Filled ones stay, except those that move: dates and state until it's out here, a show's next episode and whether it has ended, a game's hours and score. Decided in one place, `hub_private.fill_in`, for the refresh and a title page's **Refresh details** alike.
- **Matching:** by the source's id, then IMDb id, then the same name and about the same year. Anything less certain waits in Settings for me to pick.
- **What changed** is kept in `hub.changes` (shown in Settings; later "What changed this week" on Thursdays). `hub.checks` says when each title was last checked.
- **Covers:** films, shows and games from their source; albums, vinyl included, use the album's front cover. A pressing's own cover would come from Discogs, with the stocktake.
- **IMDb:** a one-tap link on every film and show, and the ratings export for the audit.
- **Calibre:** about 1,700 Kobo books with hand-made covers. A one-off script reads the Calibre Library folder (once copied to the Mac), matches by title and author, and uploads covers to Supabase Storage.
- TMDB's terms ask for a line on an About screen: "This product uses the TMDB API but is not endorsed or certified by TMDB."

## 8. Download
- A Download button in Settings gives one spreadsheet: a tab per section in the archive's columns, then every hub table as stored, so nothing is left out. It downloads to the device; nothing is sent anywhere.
- **Deleted titles** aren't in it. Delete, at the bottom of a title's page, moves the title and everything about it into `hub.deleted`, and Settings can put it back (`supabase/09-delete.sql`).
- Home shows "Last download: X ago" small in a corner, in plain text. Tapping it opens the button.
- On Supabase's free plan there is no backup to download from Supabase itself, so this is the copy. Every few months is enough.
- **Never in GitHub:** the repos are public.

## 9. Infrastructure and switch-over
- **Supabase:** same project and sign-in. Steps (HANDOVER has the detail):
  - Run `01-schema.sql`, then `02-migrate.sql`; compare the summary; lock it.
  - Add `hub` to Exposed schemas, and to the owner-only list in `control-room`.
  - Add `https://jcm-book-library.github.io/entertainment-hub/**` to the Auth redirect URLs.
- **`shared.activity`** reads `books.reading_log` until the switch, which rebuilds it over `hub.log` with the same columns (`item_id` is then the hub's number). Anyone but the owner still gets their own rows from Our Library.
- **Domain `ourlibrary.au`:** stays on GitHub Pages, so DNS at VentraIP doesn't change. A week after the switch: remove `CNAME` from `my-book-library`, add it here and set the custom domain in this repo's Pages settings. Expect a few minutes' gap while the certificate is reissued.
- **Old app:** stays at its github.io address, read only, for a month, then it's archived.

## 10. Build order
1. **Schema and Books migration:** done and locked (21 Dec).
2. **Import the other four** from the archive sheets (section 5), with the film rating audit: done and locked (23 Dec).
3. **Shell:** left menu, sign-in, themes, Home, Settings with Download: built (23 Dec). Buttons that need later steps (Add, Search, Log, Rate, Scan) arrive with step 4 or 5, and the phone quick screen after Add; Home's daily shuffle comes later.
4. **Section pages and title pages** for all five, with Reading now and logging for books. Books first (done and live 23 Dec), then Films, TV, Music and Games (built 23 Dec). Characters, Sides and story notes on a book's page come later.
5. **`lookup` and Add:** done and live (24 Dec). **The weekly refresh**, with a catch-up for what was already here: built (24 Dec).
6. **Goals and Insights, books first:** built (27 Dec). Goals for books, films, albums and games; the daily target, the coloured days, the reading streak and Insights for books. Other sections' Insights come as their logs fill; TV's goal (in hours) comes with TV's.
7. **The switch:** built (28 Dec), run by the owner with `docs/SETUP-SWITCH.md`. `10-switch.sql` shows a preview, then `hub.catch_up(true)` brings over what Our Library has gained since 21 Dec, once. The whole log comes afresh; pages tried out in the hub on Our Library's books are cleared; for books changed there since, its status, page, dates, rating and plan win, and hub edits to other details stay. From then on reading is logged in the hub only. After a week, **move the domain** (section 9).
8. **Phone quick screen**, then **Calibre covers**, then Lists (section 11).
9. **After the move:** the disc and vinyl stocktake with barcode scanning (section 11), the gigs back catalogue from setlist.fm, Lego.
10. **Family**, no sooner than six months.

## 11. Improvements for later
Ideas from using the app. Not scheduled; add new ones here.
- **The January update: layout and title pages** (owner, 30 Dec; mocked up and approved 30 Dec; all three parts are built, 31 Dec; part 1 was everything in this item but the year's list, the graph, the strip and the blurb). It takes in the graph, strip, must list and Lists items below, and other small saved changes where they fit.
  - **Each section gets tabs: Home, Library, Lists, Goals, Insights.** Home is where you land: on the go, Next 10, recently finished, that section's part of the year's list. Library is searching and filtering. The reading list (with the plan buttons) and Series move to Lists.
  - Films and Music have nothing half finished, so their Home leads with Recently Watched and Recently Played. The owner may prefer Recently Bought in Music; that needs a bought date on copies. Film, TV, music and game Insights stay hidden until there's something to show.
  - **The hub's Home has the summary** of Goals and the year's list. Seeing it all and editing happen inside each section.
  - "2027 Must" is called **2027 Shortlist**. TV's goal counts **seasons** (about 20), so shows still running count.
  - **Title pages, all sections: capitals in headings and labels.** Marking something finished asks for the day, today by default, or not sure (no date).
  - "Your book": Recommended By, then Reason (was Why), then Notes. Book copies: Kobo, Download (was PDF), Physical, Borrowed (subscriptions such as Marvel's, and the library; not owned). A Favourite filter.
  - "About this": essentials first with the synopsis, a break, then the rest, in every section. Book: Title, Author, Pages, Synopsis; then Year, Form, Type, Genre, Publisher, Series, Number In Series, ISBN, Award Winner. Agreed for the rest (30 Dec), top | below the break:
    - Film: Title, Director, Year, Runtime, Where To Find It, Synopsis | Genre, Release, Release Date, Based On, Title It's Based On, IMDb, IMDb Score.
    - TV: Title, Returning or Ended, Next On, Where To Find It, Synopsis | Year, Genre, Release, Release Date, Based On, Title It's Based On, IMDb, IMDb Score.
    - Album: Title, Artist, Year, Genre, a short blurb if it can be had | Label, Release, Release Date.
    - Game: Title, Studio, Hours To Beat, Hours For Everything, Synopsis | Year, Genre, Publisher, Release, Release Date.
    - The blurb: Wikipedia's opening lines, found through MusicBrainz's link to it, credited. Not tried yet: Wikipedia refused test calls as too many. Needs a new column and `lookup` pasted again.
  - "Details from the web": "Details sourced from ..." in place of the sentence; buttons "Refresh Information" and "Incorrect? Try Again".
- **After the first weeks of real use** (owner, 29 Dec; one bigger update, early January, once more notes are in):
  - **Part 2 is built (31 Dec):** the graph, the career chart, the strip and the small bars, as picked below. Not in the mock-ups: the grey line starts from 2026, so it shows from January 2027; days before a gap of 90 days or more, when there are fewer than 30 of them, aren't part of the career; a day with nothing read counts as an innings of 0; the strip no longer shows today's target, which stays in Goals.
  - **"How much have I been reading?" gets redrawn**, closer to Our Library's "Pages per day": 7 days, 30 days, 90 days, 12 months (no "This year"). This year in green, with the same days last year faint behind in blue or purple. A labelled scale up the side and dates along the bottom. Pages and Books stay as two views.
    - The problem now: bars change from days to weeks to months, and only hovering says so. Mock up first and go through it with the owner.
    - "Last year" means 2026 behind 2027; 2025 doesn't matter. So the long view is the calendar year, January to December, filling up over 2026.
    - It's mostly for seeing whether they're keeping up. 100 pages a day is the aim, 50 a good middle, more is a bonus. **Never right or wrong:** green for any pages, purple from 50, pink from 100. Not too much colour overall.
    - Every bar reads as pages a day (a week's bar is its average), so 50 and 100 mean the same in each view.
    - A second chart for Insights: every day as a thin bar, like a cricketer's career scores, with the average, fifties and hundreds. The whole career is plain green; picking one year shows it in the three colours, with that year's own figures (owner, 29 Dec).
    - Picked so far: the front strip as mocked (today; this month with pages a day; books with a tick once reached; days in a row; Update goals), and the small bars beside a book in the three colours. The main graph: three colours, 2026 as a grey line (its 7-day average), seen on 30 days. 90 days in days, the year in weeks.
    - **Each has its own job and place** (owner, 29 Dec): the strip at the front, a glance while logging (Home and Books); the main graph first in Books Insights, the general picture; the career chart further down Insights, the long look back.
    - Taken as defaults: the strip on both pages, those bar sizes, and the career's white line as form (average of the last 30 days).
  - **Today and this month** on the front page (pages), in view while updating a page number. On both Home and Books.
  - **A reached goal is a tick** beside it, not "Goal reached, anything more is a bonus".
  - **The goals link says** "Set goals" or "Update goals", with no year.
  - **Filter by plan:** built (30 Dec): Next 10, This year, One day and No plan, each with a count, on every section's plan list.
- **Insights for films next** (owner, 29 Dec): they've been tracked well. TV, games and music in 2028, once there's a year of stats. Watch out: many older film dates are when it was rated, not watched (see Lists below).
- **This or That** (owner, 1 Jan 2027; idea, not designed): part of Insights, not its own section. It shows two of my titles and I pick one. The picks do a job: put things I scored the same in order, prompt me to rate what has no rating, fill a best-of list, and sort a Watchlist or Next 10.
  - Suggested: a few at a time, always skippable, one section at a time. My scores never change by themselves; a pick that disagrees with a score offers a re-rate. Mock up first.
- **Behind The Hub** (1 Jan 2027): a plain-English guide to how the apps work, in the owner's private docs. No quiz for now (owner). When something it describes changes, such as the domain, offer to update it.
- **The year's must list, in Goals: built 31 Dec** as the Shortlist. A show ticks when a season is finished that year and the next isn't already under way. In December the unfinished ones are offered to next year, one at a time. (owner, 29 Dec): beside "100 books", the particular ones I have to get to this year: 20 books, 10 shows, some films, games, albums. It gives the goals some meat.
  - **One list for everything** (owner, 30 Dec), books, films, shows, games and albums together. It keeps its titles and ticks them off when finished that year (rereads count); Next 10 and This year only hold what's still waiting.
  - The owner is marking titles now with the note "2027 Must". Fill the list from those notes when it's built.
  - It's the first of the new Lists, all one structure: a name and lines, each a hub title (by id) or plain text, with three switches: tick off, ranked, year. That covers must lists, best of, guides and reading lists. Suggested, mocked up 30 Dec, waiting on the owner's picks.
  - Suggested: swap titles freely; in December the unfinished ones are offered to the next year, one at a time; guides start as typed lines.
- **Again** (owner, 24 Dec): on any title I've finished, in all five sections, a tick that says I want to watch, read, play or listen to it again. Ticked titles show in their own spot on that section's page, with favourites and up next, not only behind a filter. The title stays Watched or Finished, with everything it had.
  - Doing it again adds one to its tally (seen 3 times); it isn't a separate record or list. The title shows the date and rating of the latest time. Earlier ones stay on its page.
  - To decide: whether finishing it clears the tick by itself; what shows when the latest time has no rating.
- **Recommend it** (owner, 24 Dec; with step 10, family): a tick on a title that recommends it to one or more people.
  - Each person gets a message at the end of the month listing what was picked for them: a few books, a show, a film. It has to work for someone who never signs in.
  - Those who do join, with their own sign-in, can recommend to each other, and can look at what's been recommended to them any time.
  - The full layout may be too much for some of them: a simpler way in, or only the sections they want.
  - To decide: how the message goes out; whether it waits for my OK before sending; whether they can answer ("seen it", "loved it"). Names and contact details live in the database only, never in this repo.
- **How To Watch: built 31 Dec** (`12-watch.sql`), films and TV. How I Watched is Plex, Streaming (then its service), Cinema, Plane, Physical or FTA. A title not finished yet has How To Watch: as many ways as apply, filled in when it's logged, and a filter on the Watchlist. Owned Copies shows once Physical is ticked or a copy is owned; owning a disc ticks Physical. **Showing On Now** suggests what TMDB lists for Australia (from JustWatch, credited), to tap, never saved by itself; hidden once Plex is ticked. Its "Plex" is a public service, not the owner's server, so it's left out. **Under a poster** (owner, 31 Dec): Plex, then an owned copy, then the services, with rent-or-buy only if there's nothing else. The title's own page shows everything ticked.
- **The stocktake** (owner, 31 Dec; after the move to Ballarat, before the discs go on display, are sold or go into storage): scan every barcode, and Owned Copies fills itself in. **The scan is the final word on what's owned.**
  - A copy already there isn't added twice: the scan gives it its barcode, format and the day it was seen. A title not in the hub yet is added.
  - A barcode nothing recognises, or a box set, is put aside to sort out by hand. It never guesses.
  - **One show, one entry** (owner, 31 Dec): a DVD per season is several copies under the one show, each saying which seasons it holds (`copies.seasons`), never separate titles. A box set of films is one set (`sets`) with a copy under each film. To work out: how often a barcode's own listing says it's a box set or which season it is; where it doesn't, ask.
  - Copies the scan didn't find are listed at the end, to remove or keep. Nothing is removed by itself.
- **Where it is** (owner, 27 Dec; before or with the stocktake in step 9): each physical copy, in every section, says **On shelf** or **Boxed**. Boxed adds a box number and a place, like "Box 4, spare room cupboard".
  - It belongs to the copy (`hub.copies`), not the title, and shows only on physical ones. Needs new columns, so one Supabase step for the owner.
  - Worth having with it: pick a box already used rather than typing it again; move a whole box to a new place in one go; see everything in a box; search "Box 4".
- **Lists: built 31 Dec** (`11-lists.sql`; each section's Lists tab). A list belongs to a section but can hold titles from any. Typing a year offers everything finished that was released in it. Still to come: "watched in" a year, looking up a highlighted line, sharing.
- **Lists, as first asked for** (owner, 26 Dec): make lists of any kind in every section. **Design it from scratch**, starting from what it needs to do. Our Library's reading lists were an adaptation of an adaptation; don't copy how they work.
  - **Kinds the owner makes:** best of a person (an actor, a director); best of the year (films, kept on IMDb now, to be brought across); a reading list; a guide.
  - **A guide** is for a very long show where some episodes are essential: Star Wars: The Clone Wars, about 45 or 50 of 130. Found online or made by the owner, for themselves or as a best-of for someone else. It's worked through and ticked off, so it's close to a plan. The hub has no single episodes yet.
  - **Best of a year starts from what I've seen,** so nothing has to be remembered or added by hand. Two versions: everything I **watched in** a year, and everything I've seen that was **released in** a year (1986, say). I pick my favourites out of it. Films with no watch date can only appear in the second.
    - **Many older dates are when a film was rated or re-rated, not when it was watched** (owner, 26 Dec). So a "watched in" list for an older year has to say its dates may be rating dates. Released in a year isn't affected, so build that one first.
    - Nice to have: well-known films from that year that aren't in the hub, to tick as seen. The owner expects few gaps: their IMDb ratings have been kept up carefully.
  - **First version:** type or paste lines, tick them off. A line can stay plain text.
  - **Later (shiny):** highlight a line to look it up in the hub, or online, and link or add it.
  - **A line links to one exact title by its id, never by name.** In Our Library, two books with the same name can put the wrong one on a list.
  - The old lists are already in `hub.lists` and `hub.list_items`, but no page shows them. **Check them for wrong books with the owner** before using them.
  - To decide: ranked, ticked, or both; whether a list can mix sections; sharing with family ("Recommend it" above).

## 12. Open questions
- **Lego as a sixth section:** sets owned with a state (boxed, built, on display, taken apart), a rebuild queue, set details from Rebrickable or Brickset, value from BrickLink. Not in the step 1 schema yet; adding it needs a new `kind` and its statuses.
- **Shared kit with the Life Hub:** build the sidebar, sign-in and colours once, or each hub its own? Waiting on the Life Hub's next mockup.
- **Feed into the Life Hub:** pages read, upcoming gigs and release dates; exactly what and how is open.
- **Goals:** the day colours are four greens for now (any reading, an even share of the goal, twice it, three times it); the first idea was green, blue and two more. The owner to say after using it.
- **Works for the family:** a shared catalogue or per person? Decide with family.
- **The Brain:** its other tabs (Upcoming, Family & Friends, Notes, Setup) need homes. A separate plan.
