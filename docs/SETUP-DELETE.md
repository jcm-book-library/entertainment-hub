# Switching on Delete, and matching TV specials

About 5 minutes, once. **Do the parts in order**, after merging the pull request. No new accounts or keys.

**What it does:** adds **Delete** at the bottom of every title's page, and gives the TV titles without a match another go, this time looking among films as well. It deletes nothing by itself.

## 1. Update the `lookup` function
1. Open [index.ts](https://github.com/jcm-book-library/entertainment-hub/blob/main/supabase/functions/lookup/index.ts) and click the **Copy raw file** icon (two squares, top right of the code).
2. Open the [Supabase dashboard](https://supabase.com/dashboard), choose **jcm-apps**, then **Edge Functions**, then **lookup**.
3. Open its **Code** tab. Select all the code, delete it, and paste.
4. Click **Deploy** and wait for the success message. Your keys stay as they are.
5. On the **Details** (or Settings) tab, check **Verify JWT with legacy secret** is still **off**.

## 2. Run the SQL
1. Open [09-delete.sql](https://github.com/jcm-book-library/entertainment-hub/blob/main/supabase/09-delete.sql) and click **Copy raw file**.
2. In Supabase: **SQL Editor**, **New query**, paste, **Run**.
3. If Supabase warns about "destructive" changes, run it anyway: it only defines how Delete works, replaces its own access rules, and clears the "no match" marks on TV titles so they're looked at again.
4. Expect one row: **Ready**, and how many titles are waiting.

**Check:** after 10 minutes, open the hub's **Settings**. **Needs you** should be shorter.

## Deleting and putting back
- Open a title, scroll to the bottom, tap **Delete this film from the hub** (or show, book, album, game). It says what goes with it and asks first.
- Changed your mind? **Undo** in the message, or later **Settings**, **Deleted titles**, **Put back**. Everything returns: rating, dates, copies, tags and log.
- Deleting a book takes its logged pages out of the hub's totals too. Our Library isn't touched.

## If something's wrong
| You see | Do this |
|---|---|
| "Deleting isn't switched on yet" | Part 2 hasn't run. |
| The same number under Needs you after 15 minutes | Part 1: the old code may still be there. Deploy it, then run part 2 again. |
