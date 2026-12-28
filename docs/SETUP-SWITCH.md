# The switch: reading moves to the hub

About 5 minutes, once. **Before you start:**
- **Merge the pull request first**, and wait 2 minutes for the site to update.
- **After step 3, log reading only in the hub.** Anything logged in Our Library after that won't come across by itself.
- Where a book changed in both apps, **Our Library's status, page, dates, rating and plan are kept**. The preview names those books, so check that row.

## 1. See the preview (changes nothing)
1. Open [10-switch.sql](https://github.com/jcm-book-library/entertainment-hub/blob/main/supabase/10-switch.sql) and click the **Copy raw file** icon (two squares, top right of the code).
2. Open the [Supabase dashboard](https://supabase.com/dashboard), choose **jcm-apps**, then **SQL Editor**, then **New query**. Paste, then **Run**.
3. If Supabase warns about "destructive" changes, run it anyway: the preview undoes everything it tries.

## 2. Check it
- The first line says **PREVIEW: nothing has changed**.
- The next three lines start with **✓**. If any has a **⚠**, stop and send Claude a screenshot.
- **Reading now** lists the right books and pages.
- **Changed in both apps** and **Pages tried out in the hub: cleared** hold nothing you'd miss.

## 3. Switch
1. **New query**, paste this, **Run**:

   ```sql
   select * from hub.catch_up(true);
   ```
2. The first line says **SWITCHED**. It runs once; a second go is refused.

## 4. Check the hub
1. Reload the hub and open **Books**. The "copied up to" note is gone and your streak is right.
2. Log some pages, then look at The Brain: today's pages should appear there too.

## The week after
- Log only in the hub. Our Library stays as it is, to look things up in and compare.
- Then the last part: `ourlibrary.au` moves to the hub (SPEC section 9). Until then use the hub's own address.

## If something's wrong
| You see | Do this |
|---|---|
| "The switch was already made on ..." | It's done. Nothing was changed. |
| You logged in Our Library by mistake after switching | Log it in the hub as well. |
| A book looks wrong | Tell Claude which one. A copy of the hub's books from just before the switch is kept, and Our Library still has its own. |
