# Switching on the weekly refresh

About 5 minutes, once. **Do the parts in order.** No new accounts or keys. Merge the pull request first.

**What happens after:** posters, album covers and game covers for everything already in the hub start filling in by themselves, about 40 titles every 5 minutes. Expect it to take most of a day. You can close the app. After that it checks every Wednesday from 3 am. It never changes a detail you've edited, and never replaces one that's already filled in, except dates and states that move.

## 1. Update the `lookup` function
1. Open [index.ts](https://github.com/jcm-book-library/entertainment-hub/blob/main/supabase/functions/lookup/index.ts) and click the **Copy raw file** icon (two squares, top right of the code).
2. Open the [Supabase dashboard](https://supabase.com/dashboard), choose **jcm-apps**, then **Edge Functions**, then **lookup**.
3. Open its **Code** tab. Select all the code, delete it, and paste.
4. Click **Deploy** and wait for the success message. Your keys stay as they are.
5. On the **Details** (or Settings) tab, check **Verify JWT with legacy secret** is still **off**.

**Check:** search still works in the hub (any section, Add).

## 2. Start the clock
1. Open [08-refresh.sql](https://github.com/jcm-book-library/entertainment-hub/blob/main/supabase/08-refresh.sql) and click **Copy raw file**.
2. In Supabase: **SQL Editor**, **New query**, paste, **Run**.
3. If Supabase warns about "destructive" changes, run it anyway: those lines only replace access rules this file makes itself.
4. Expect one row: **Ready**, and how many titles are waiting.

**Check:** wait 10 minutes, then open the hub's **Settings**. **Weekly refresh** shows how many are done.

## Titles that need you
When it can't be certain (two films with the same name, or a title spelt differently), it leaves the title alone and lists it in Settings under **Needs you**. Open it, tap **Find its details** and pick the right one. If a title gets the wrong details, use **Wrong one? Pick another** on its page.

## If something's wrong
| You see | Do this |
|---|---|
| "The refresh isn't switched on yet" | Part 2 hasn't run. |
| The count stays at 0 after 15 minutes | Part 1: the old code is still there, or Verify JWT is on. If both are right, send Claude the last lines of the function's **Logs** tab. |
| Some "couldn't be checked" | Usually a source having a bad moment. It tries again by itself. If the reason names a key, check that key. |

**To stop it:** in the SQL Editor, run `select cron.unschedule('hub-refresh');`. Running `08-refresh.sql` again restarts it.
