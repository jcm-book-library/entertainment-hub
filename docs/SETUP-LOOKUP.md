# Switching on search (the `lookup` function)

About 15 minutes, once. **Books and music work after part 1.** Films and TV need part 2, games part 3.

**Before you start**
- Keys go only into Supabase's Secrets page. Never into a chat, this repo or the app.
- The function's name must be exactly `lookup` when you create it. Renaming it later doesn't change its address.
- You never need the `service_role` key or the database password. If a page shows them, ignore them.

## 1. Put the function in Supabase
1. Open [index.ts](https://github.com/jcm-book-library/entertainment-hub/blob/main/supabase/functions/lookup/index.ts) and click the **Copy raw file** icon (two squares, top right of the code).
2. Open the [Supabase dashboard](https://supabase.com/dashboard) and choose **jcm-apps**.
3. In the left menu, click **Edge Functions**.
4. Click **Deploy a new function**, then **Via Editor**.
5. Change the function name to `lookup`.
6. Click in the code, select all of it, delete it, and paste.
7. Click **Deploy function** and wait for the success message.
8. Open **lookup** in the list and go to its **Details** (or Settings) tab. Turn **Verify JWT with legacy secret** **off** and save. The function checks who you are itself: it asks the hub's database whether you own the data, and refuses anyone else.

**Check:** in the hub, open Books, tap **Add a book**, and search for a book.

## 2. Films and TV: one key from TMDB (free)
1. Sign in or join at [themoviedb.org](https://www.themoviedb.org/signup).
2. Open [Settings, API](https://www.themoviedb.org/settings/api). If you have no key yet, request one: personal use, not commercial.
3. Copy the **API Read Access Token** (the long one).
4. In Supabase: **Edge Functions**, then **Secrets**.
5. Key: `TMDB_TOKEN`. Value: paste. Click **Save**.

**Check:** Films, **Add a film**, search.

## 3. Games: two keys from Twitch (free; Twitch owns IGDB)
1. Sign in at [dev.twitch.tv/console](https://dev.twitch.tv/console). Twitch asks for two-factor sign-in on the account first.
2. Open **Applications** and click **Register Your Application**.
3. Name: anything not already taken. OAuth Redirect URL: `http://localhost`. Category: Application Integration. Client Type: **Confidential**. Click **Create**.
4. Click **Manage** next to it. Copy the **Client ID**, then click **New Secret** and copy that too.
5. In Supabase's **Secrets**, save both:
   - `TWITCH_CLIENT_ID`
   - `TWITCH_CLIENT_SECRET`

**Check:** Games, **Add a game**, search.

## Optional
- `GOOGLE_BOOKS_KEY`: adds Google Books when Open Library finds little.
- `LOOKUP_CONTACT`: a web address or email MusicBrainz can use if the hub ever asks too much. It is sent to them, so leave it out unless you want that.

## If something's wrong
| The app says | Do this |
|---|---|
| Search isn't switched on yet | Part 1: the function isn't there, or its name isn't exactly `lookup`. |
| Couldn't reach the search | Check your connection, then part 1. |
| ... needs its key: add ... | Save the key it names. The spelling has to match exactly. |
| ... refused the key | Copy the key again, with no spaces, and save it over the old one. |
| You've been signed out, over and over | Part 1, step 8: **Verify JWT** is still on. |

**When the file changes:** open `lookup` in Supabase, replace the code with the new file, and deploy. The secrets stay.
