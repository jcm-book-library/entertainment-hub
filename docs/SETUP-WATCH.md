# Switching on How To Watch and streaming services

About 2 minutes, once, after merging the pull request. No new accounts or keys. It deletes nothing.

1. Open [12-watch.sql](https://github.com/jcm-book-library/entertainment-hub/blob/main/supabase/12-watch.sql) and click **Copy raw file** (two squares, top right of the code).
2. Open the [Supabase dashboard](https://supabase.com/dashboard), choose **jcm-apps**, then **SQL Editor**, then **New query**. Paste, and **Run**.
3. Expect one row: **Ready**, how many viewings and seasons have a service, how many are Physical, and any other answers it left as they are.
4. Reload the hub. Open a film you haven't seen: **How To Watch** is above **Can't Find It**.

**What it tidies:** on films and TV, "Disc" becomes Physical, and a service on its own, like Stan, becomes Streaming with that service. A plain "Streaming" stays as it is.

## Showing On Now (suggested services)
About 2 minutes, once, after merging. Uses the TMDB key you already have.
1. Open [index.ts](https://github.com/jcm-book-library/entertainment-hub/blob/main/supabase/functions/lookup/index.ts) and click **Copy raw file**.
2. In [Supabase](https://supabase.com/dashboard): **jcm-apps**, **Edge Functions**, **lookup**, **Code** tab. Select all the code, delete it, paste, and click **Deploy**. Your keys stay as they are.
3. On the **Details** (or Settings) tab, check **Verify JWT with legacy secret** is still **off**.
4. Open a film you haven't seen that isn't on Plex: **Showing On Now** is under **How To Watch**. Nothing shows if no service has it.
