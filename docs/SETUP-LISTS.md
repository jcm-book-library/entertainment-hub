# Switching on the Shortlist, Lists and the album blurbs

About 5 minutes, once. **Do the parts in order**, after merging the pull request: the SQL sends albums back for their blurb, so `lookup` has to know how first. No new accounts or keys.

**What it does:** makes the 2027 Shortlist from every title with "2027 Must" in its notes (the notes stay), switches on Lists and Bought On, and fills in album blurbs from Wikipedia. It deletes no titles, ratings, dates or notes.

## 1. Update the `lookup` function
1. Open [index.ts](https://github.com/jcm-book-library/entertainment-hub/blob/main/supabase/functions/lookup/index.ts) and click the **Copy raw file** icon (two squares, top right of the code).
2. Open the [Supabase dashboard](https://supabase.com/dashboard), choose **jcm-apps**, then **Edge Functions**, then **lookup**.
3. Open its **Code** tab. Select all the code, delete it, and paste.
4. Click **Deploy** and wait for the success message. Your keys stay as they are.
5. On the **Details** (or Settings) tab, check **Verify JWT with legacy secret** is still **off**.

## 2. Run the SQL
1. Open [11-lists.sql](https://github.com/jcm-book-library/entertainment-hub/blob/main/supabase/11-lists.sql) and click **Copy raw file**.
2. In Supabase: **SQL Editor**, **New query**, paste, **Run**.
3. If Supabase warns about "destructive" changes, run it anyway: it replaces its own rules, and clears the "already checked" marks on albums so they're looked at again.
4. Expect one row: **Ready**, how many are on the 2027 Shortlist, and their names.

**Check:** reload the hub. **2027 Shortlist** is on Home, under Goals. Album blurbs arrive by themselves over the next hour or so, under **About** on an album's page. An album Wikipedia has no page for stays blank.

## Good to know
- Titles you note "2027 Must" **after** this aren't picked up. Tap **2027 Shortlist** on the title's page instead.
- A list from Our Library shows a note asking you to check its books are the right ones.
