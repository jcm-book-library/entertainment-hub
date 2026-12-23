# Entertainment Hub: notes for Claude

**Read first:** [HOUSE-RULES.md](https://github.com/jcm-book-library/control-room/blob/main/HOUSE-RULES.md) and [STANDARDS.md](https://github.com/jcm-book-library/control-room/blob/main/STANDARDS.md) in `control-room`, then `HANDOVER.md` here. Where the notes below are more specific, they win. The charter is `project.json`.

## This repo
- **The plan is `docs/SPEC.md`.** Build to it; change it (by pull request) when a decision changes.
- **No Google Sheet backend.** House rules section 1 (Sheet safety) does not apply here. Data is Supabase only (`jcm-apps`, schema `hub`); the copy is the app's Download (a spreadsheet to the device, SPEC section 8), never in this public repo.
- Our Library (`my-book-library`) stays live until the switch-over in SPEC section 9. Never change its tables; the migration only reads `books.*`.
- SQL changes go in numbered files in `supabase/` that the owner pastes into the SQL Editor; safe to re-run. Never ask for the `service_role` key or the database password.
- Look: SPEC section 6 ("Snug"). Every page is mocked up on the claude.ai canvas "Entertainment Hub sketches"; decisions are in the claude.ai doc "Entertainment Hub: design decisions".
